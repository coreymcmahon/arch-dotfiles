###
# Interactive-shell settings. Login-shell exports live in .bash_profile.

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

###
# Secrets
# - Add sensitive aliases/functions to ~/.bashrc.secrets (git-ignored, created
#   with mode 600 by the dotfiles stage). Exports go in ~/.bash_profile.secrets.
if [ -f "$HOME/.bashrc.secrets" ]; then
    source "$HOME/.bashrc.secrets"
fi

alias ls='ls --color=auto'
alias grep='grep --color=auto'
PS1='[\u@\h \W]\$ '

###
# SSH agent provided by gnome-keyring/gcr (gcr-ssh-agent.socket, enabled by the services stage)
if [ -z "${SSH_AUTH_SOCK:-}" ] && [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/gcr/ssh" ]; then
    export SSH_AUTH_SOCK="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/gcr/ssh"
fi

###
# GPG: let pinentry find the terminal
GPG_TTY=$(tty)
export GPG_TTY

###
# mise (manages Node.js, PHP and Go; installed by the development stage)
if command -v mise >/dev/null 2>&1; then
    eval "$(mise activate bash)"
fi

###
# Aliases
# Misc.
alias q="exit"
alias ss="TERM=xterm-256color ssh"   # for hosts without the ghostty terminfo (iproute2's ss is still available as \ss)
killdns() {                           # flush the local DNS cache (systemd-resolved only; NetworkManager alone has no cache)
    if command -v resolvectl >/dev/null 2>&1; then sudo resolvectl flush-caches; else echo "no local DNS cache to flush"; fi
}
# yolo: launch claude in a tmux top pane with a shell in the bottom pane
yolo() {
    local cmd="claude --dangerously-skip-permissions"
    (( $# )) && cmd+=" $(printf '%q ' "$@")"

    # Already inside tmux: add claude above the current shell rather than nesting
    if [ -n "${TMUX:-}" ]; then
        tmux split-window -b -v -l 70% -c "$PWD" "$cmd"
        return
    fi

    local session="yolo-$(basename "$PWD" | tr '.:' '__')"
    if ! tmux has-session -t "=$session" 2>/dev/null; then
        tmux new-session -d -s "$session" -c "$PWD" "$cmd"
        tmux split-window -t "=$session:" -v -l 30% -c "$PWD"
        tmux select-pane -t "=$session:.{top}"
    fi
    tmux attach-session -t "=$session"
}
# Git
alias g=git
alias ga="git add"
alias gd="git diff"
alias gdc="git diff --cached"
alias gc="git commit"
alias gch="git checkout"
alias gs="git status"
alias gb="git branch -v"
alias gl="git log"
alias pull="git pull --no-rebase origin"
alias push="git push origin"
pullc() { git pull --no-rebase origin "$(git rev-parse --abbrev-ref HEAD)"; }
pushc() { git push origin "$(git rev-parse --abbrev-ref HEAD)"; }
alias ppc="pullc && pushc"
alias co="git checkout"
# PHP/Laravel
alias s="./vendor/bin/sail"
alias art="php artisan"
alias ci="composer install"
# lq: run the queue worker one job at a time, restarting so code changes are picked up
lq() (
    # Subshell, so the INT trap doesn't leak into the interactive shell (bash
    # traps aren't function-scoped); one Ctrl-C stops both worker and loop.
    trap 'exit 130' INT
    while true; do
        php artisan queue:work --once "$@"
        sleep 1
    done
)
# JS
alias ni="npm install"
alias nrd="npm run dev"
alias nird="npm install && npm run dev"
# Neovim
alias vi="nvim"
alias vim="nvim"
