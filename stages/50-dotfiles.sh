#!/usr/bin/env bash
# Stage: dotfiles
# Symlink configuration groups into $HOME with GNU Stow.
#
#   stages/50-dotfiles.sh            stow everything in packages/stow.txt
#   stages/50-dotfiles.sh hypr nvim  stow only the named groups
#
# Existing files are never overwritten. Untouched /etc/skel defaults are moved
# aside automatically; anything else is reported and left in place unless
# BACKUP_CONFLICTS=1 (install.sh --backup-conflicts).
# shellcheck source=lib/stow.sh
source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/stow.sh"
install_traps

have stow || [[ "$DRY_RUN" == 1 ]] || die "stow is not installed. Run: $DOTFILES_DIR/install.sh --stage system"

if (( $# )); then
  packages=("$@")
else
  mapfile -t packages < <(read_package_list "$PACKAGES_DIR/stow.txt")
fi
(( ${#packages[@]} )) || die "No stow packages selected."

# Pre-create ~/.config so Stow links individual app directories into it
# instead of turning ~/.config itself into a symlink into this repo.
run mkdir -p -- "$STOW_TARGET/.config"

failed=()
for pkg in "${packages[@]}"; do
  stow_package "$pkg" || failed+=("$pkg")
done

# Private, git-ignored secrets files sourced by bash/.bashrc (aliases) and
# bash/.bash_profile (exports). Created empty with mode 600; never overwritten.
for secrets in "$STOW_TARGET/.bashrc.secrets" "$STOW_TARGET/.bash_profile.secrets"; do
  if [[ -e "$secrets" ]]; then
    info "$secrets exists; leaving it alone."
  else
    run install -m600 /dev/null "$secrets"
  fi
done

# Global git identity, written to ~/.gitconfig (not stowed, so tools that run
# `git config --global` don't write into this repo). Only set when missing.
GIT_USER_NAME="${GIT_USER_NAME:-Corey McMahon}"
GIT_USER_EMAIL="${GIT_USER_EMAIL:-corey@coreymcmahon.com}"
if have git; then
  for kv in "user.name=$GIT_USER_NAME" "user.email=$GIT_USER_EMAIL"; do
    key="${kv%%=*}"
    if current=$(git config --global --get "$key"); then
      info "git $key already set ($current); leaving it alone."
    else
      run git config --global "$key" "${kv#*=}"
    fi
  done
fi

# Create ~/Documents, ~/Pictures (hyprshot's default save dir) etc. if missing.
if have xdg-user-dirs-update; then
  run xdg-user-dirs-update
fi

if (( ${#failed[@]} )); then
  error "Conflicts prevented stowing: ${failed[*]}"
  info "Resolve the files listed above, then rerun: $DOTFILES_DIR/install.sh --stage dotfiles ${failed[*]}"
  exit 1
fi

ok "Dotfiles stage complete."
