#!/usr/bin/env bash
# extras/ scripts with stubbed nft/sshd/systemctl.
# shellcheck source=tests/helpers.sh
source "$(dirname -- "${BASH_SOURCE[0]}")/helpers.sh"

lan_ssh_env() {
  export NFTABLES_CONF="$SANDBOX/etc/nftables.conf" SSHD_DROPIN="$SANDBOX/etc/ssh/sshd_config.d/10-lan-ssh.conf"
}

test_lan_ssh_requires_an_action() {
  capture bash "$REPO_DIR/extras/lan-ssh.sh"
  assert_eq 1 "$RC"
  assert_contains "$OUT" "Specify enable or disable"
}

test_lan_ssh_rejects_bad_subnet() {
  lan_ssh_env
  LAN_SUBNET="192.168.20" capture bash "$REPO_DIR/extras/lan-ssh.sh" enable
  assert_eq 1 "$RC"
  assert_contains "$OUT" "LAN_SUBNET must be an IPv4 CIDR"
}

test_lan_ssh_enable_restricts_to_subnet() {
  lan_ssh_env
  export LAN_SUBNET="10.0.0.0/24" SSH_USER="alice" LAN_TCP_PORTS="4000 8080"
  mkdir -p "$SANDBOX/etc"; echo "old rules" >"$NFTABLES_CONF"
  capture bash "$REPO_DIR/extras/lan-ssh.sh" enable
  assert_eq 0 "$RC" "$OUT"
  assert_contains "$(cat "$NFTABLES_CONF")" 'ip saddr 10.0.0.0/24 tcp dport 22 accept'
  assert_contains "$(cat "$NFTABLES_CONF")" 'ip saddr 10.0.0.0/24 udp dport 5353 accept'
  assert_contains "$(cat "$NFTABLES_CONF")" 'ip saddr 10.0.0.0/24 tcp dport 8080 accept'
  assert_not_contains "$(cat "$NFTABLES_CONF")" 'flush ruleset'
  assert_eq "old rules" "$(cat "$NFTABLES_CONF.pre-lan-ssh")"
  assert_contains "$(cat "$SSHD_DROPIN")" 'AllowUsers alice@10.0.0.0/24'
  assert_contains "$(cat "$SSHD_DROPIN")" 'PasswordAuthentication no'
  local log; log=$(cat "$STUB_LOG")
  assert_contains "$log" "sudo systemctl enable --now nftables.service"
  assert_contains "$log" "sudo sshd -t"
  assert_contains "$log" "sudo systemctl enable --now sshd.service"
  # The firewall must be up before sshd starts.
  assert_eq 1 "$(( $(grep -n 'nftables.service' "$STUB_LOG" | head -1 | cut -d: -f1) < $(grep -n 'sshd.service' "$STUB_LOG" | head -1 | cut -d: -f1) ))"
  : >"$STUB_LOG"; export STUB_ENABLED="nftables.service sshd.service"
  capture bash "$REPO_DIR/extras/lan-ssh.sh" enable
  assert_eq 0 "$RC" "$OUT"
  assert_not_contains "$(cat "$STUB_LOG")" "install"
  assert_not_contains "$(cat "$STUB_LOG")" "restart"
}

test_lan_ssh_accepts_the_tailnet_on_its_interface() {
  lan_ssh_env
  export SSH_USER="alice" LAN_SUBNET="10.0.0.0/24"
  capture bash "$REPO_DIR/extras/lan-ssh.sh" enable
  assert_eq 0 "$RC" "$OUT"
  local rules; rules=$(cat "$NFTABLES_CONF")
  assert_contains "$rules" 'iifname "tailscale0" tcp dport 22 accept'
  assert_contains "$rules" 'iifname "tailscale0" udp dport 60000-61000 accept'
  assert_contains "$rules" 'iifname "tailscale0" tcp dport { 53, 80, 443 } accept'
  assert_contains "$rules" 'iifname "tailscale0" udp dport { 53 } accept'
  assert_contains "$(cat "$SSHD_DROPIN")" 'AllowUsers alice@10.0.0.0/24 alice@100.64.0.0/10 alice@fd7a:115c:a1e0::/48'
}

test_lan_ssh_can_leave_the_tailnet_out() {
  lan_ssh_env
  export SSH_USER="alice" LAN_SUBNET="10.0.0.0/24" TAILNET_IFACE=""
  capture bash "$REPO_DIR/extras/lan-ssh.sh" enable
  assert_eq 0 "$RC" "$OUT"
  assert_not_contains "$(cat "$NFTABLES_CONF")" 'iifname'
  assert_contains "$(cat "$SSHD_DROPIN")" 'AllowUsers alice@10.0.0.0/24'
  assert_not_contains "$(cat "$SSHD_DROPIN")" '100.64.0.0/10'
}

test_lan_ssh_rejects_bad_tailnet_ports() {
  lan_ssh_env
  TAILNET_TCP_PORTS="80,443" capture bash "$REPO_DIR/extras/lan-ssh.sh" enable
  assert_eq 1 "$RC"
  assert_contains "$OUT" "TAILNET_TCP_PORTS must be space-separated numbers"
}

test_lan_ssh_removes_dropin_when_sshd_rejects_it() {
  lan_ssh_env
  export STUB_SSHD_RC=1
  capture bash "$REPO_DIR/extras/lan-ssh.sh" enable
  assert_eq 1 "$RC"
  assert_no_file "$SSHD_DROPIN"
  assert_not_contains "$(cat "$STUB_LOG")" "sshd.service"
}

test_lan_ssh_disable_stops_sshd_and_keeps_firewall() {
  lan_ssh_env
  mkdir -p "$(dirname "$SSHD_DROPIN")"; : >"$SSHD_DROPIN"; echo rules >"$SANDBOX/etc/nftables.conf"
  export STUB_ENABLED="sshd.service"
  capture bash "$REPO_DIR/extras/lan-ssh.sh" disable
  assert_eq 0 "$RC" "$OUT"
  assert_contains "$(cat "$STUB_LOG")" "sudo systemctl disable --now sshd.service"
  assert_no_file "$SSHD_DROPIN"
  assert_file "$NFTABLES_CONF"
}

test_lan_ssh_dry_run_changes_nothing() {
  lan_ssh_env
  capture bash "$REPO_DIR/extras/lan-ssh.sh" enable --dry-run
  assert_eq 0 "$RC" "$OUT"
  assert_no_file "$NFTABLES_CONF"
  assert_no_file "$SSHD_DROPIN"
}

test_lan_ssh_limits_docker_ports_in_forward_chain() {
  lan_ssh_env
  export LAN_SUBNET="10.0.0.0/24" LAN_DOCKER_PORTS="20128 3000"
  capture bash "$REPO_DIR/extras/lan-ssh.sh" enable
  assert_eq 0 "$RC" "$OUT"
  assert_contains "$(cat "$NFTABLES_CONF")" 'ct original proto-dst { 20128, 3000 } ip saddr != 10.0.0.0/24 drop'
  assert_contains "$(cat "$NFTABLES_CONF")" 'policy accept'
}

omniroute_env() {
  export OMNIROUTE_ENV_FILE="$HOME/.config/omniroute/omniroute.env"
  export STUB_NFT_OUTPUT='ct state new ct status dnat meta l4proto tcp ct original proto-dst { 20128 } ip saddr != 10.0.0.0/24 drop comment "Docker services from the LAN only"'
}

test_omniroute_refuses_without_lan_firewall() {
  omniroute_env
  export STUB_NFT_OUTPUT=''
  capture bash "$REPO_DIR/extras/omniroute.sh" up
  assert_eq 1 "$RC"
  assert_contains "$OUT" "extras/lan-ssh.sh enable"
  assert_not_contains "$(cat "$STUB_LOG")" "docker run"
}

test_omniroute_up_generates_private_env_and_requires_api_key() {
  omniroute_env
  capture bash "$REPO_DIR/extras/omniroute.sh" up
  assert_eq 0 "$RC" "$OUT"
  assert_eq 600 "$(stat -c %a "$OMNIROUTE_ENV_FILE" 2>/dev/null || stat -f %Lp "$OMNIROUTE_ENV_FILE")"
  assert_contains "$(cat "$OMNIROUTE_ENV_FILE")" "REQUIRE_API_KEY=true"
  assert_contains "$(cat "$OMNIROUTE_ENV_FILE")" "JWT_SECRET="
  assert_contains "$(cat "$STUB_LOG")" "docker run -d --name omniroute"
  assert_contains "$(cat "$STUB_LOG")" "-p 20128:20128"
  local env_before; env_before=$(cat "$OMNIROUTE_ENV_FILE")
  : >"$STUB_LOG"; export STUB_DOCKER_CONTAINER=1
  capture bash "$REPO_DIR/extras/omniroute.sh" up
  assert_eq 0 "$RC" "$OUT"
  assert_eq "$env_before" "$(cat "$OMNIROUTE_ENV_FILE")" "env file kept"
  assert_contains "$(cat "$STUB_LOG")" "docker rm -f omniroute"
}

test_omniroute_down_keeps_volume() {
  omniroute_env
  export STUB_DOCKER_CONTAINER=1
  capture bash "$REPO_DIR/extras/omniroute.sh" down
  assert_eq 0 "$RC" "$OUT"
  assert_contains "$(cat "$STUB_LOG")" "docker rm -f omniroute"
  assert_not_contains "$(cat "$STUB_LOG")" "volume"
}

run_tests
report
