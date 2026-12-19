# shellcheck shell=bash
# Module: ssh — OpenSSH client config, pinned forge host keys, hosts, agent.
# See docs/ssh-git.md and docs/adr/0003, 0006, 0007, 0008.

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="OpenSSH client: safe defaults, pinned forge host keys, hosts, gcr agent"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(openssh-client)
# shellcheck disable=SC2034  # read by ./install --deps on macOS
MODULE_DEPS_BREW=() # macOS's own OpenSSH (ADR 0043)

# Tag / Match tagged (identity routing, ADR 0003) need OpenSSH >= 9.4.
_ssh_require_features() {
  local probe
  probe=$(mktemp)
  printf 'Match tagged x\n' >"$probe"
  if ! ssh -F "$probe" -G localhost >/dev/null 2>&1; then
    rm -f "$probe"
    die "$(ssh -V 2>&1 | cut -d, -f1) lacks Tag / Match tagged (need OpenSSH >= 9.4)."
  fi
  rm -f "$probe"
}

# Ubuntu enables several agents that race to set SSH_AUTH_SOCK; keep gcr only.
_ssh_agent() {
  local state
  if ((NO_SYSTEMD)) || ! command -v systemctl >/dev/null; then
    log_info "agent: skipped (--no-systemd)"
    return 0
  fi
  if ! systemctl --user cat gcr-ssh-agent.socket >/dev/null 2>&1; then
    log_info "agent: gcr-ssh-agent not present (headless?) — leaving agents alone"
    return 0
  fi
  local sock=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/gcr/ssh
  state=$(systemctl --user is-enabled ssh-agent.socket 2>/dev/null || true)
  case $state in
    masked | "" | not-found)
      _record unchanged systemd "systemd --user: ssh-agent.socket ($state)"
      ;;
    *)
      _record changed systemd "systemd --user: mask ssh-agent.socket (undo: systemctl --user unmask ssh-agent.socket)"
      if _applying; then
        systemctl --user disable --now ssh-agent.socket ssh-agent.service >/dev/null 2>&1 || true
        systemctl --user mask ssh-agent.socket >/dev/null
        log_info "agent: log out and back in so every session picks up the gcr socket"
      fi
      ;;
  esac
  # Services and new sessions take SSH_AUTH_SOCK from the user manager.
  if grep -qxF "SSH_AUTH_SOCK=$sock" < <(systemctl --user show-environment 2>/dev/null); then
    _record unchanged systemd "systemd --user: SSH_AUTH_SOCK=gcr"
  else
    _record changed systemd "systemd --user: set SSH_AUTH_SOCK=$sock"
    _applying && systemctl --user set-environment SSH_AUTH_SOCK="$sock"
  fi
  return 0
}

module_install() {
  local t name
  _ssh_require_features
  ensure_dir "$HOME/.ssh" 700
  ensure_dir "$HOME/.ssh/config.d" 700
  # Rendered (never symlinked): ssh rejects a config reachable through a
  # group-writable file, and a umask-002 checkout is exactly that. ADR 0006.
  render_to "$DOTFILES/ssh/config.tmpl" "$HOME/.ssh/config" 600
  # The engine's forge keys + any profile layer's self-hosted forges (ADR 0026).
  local pinned
  pinned=$(mktemp)
  profile_pinned >"$pinned"
  put_file "$pinned" "$HOME/.ssh/known_hosts.pinned" 644
  rm -f "$pinned"
  _ssh_hosts
  _ssh_agent
}

# _ssh_host_lint <template> — refuse a host template that would weaken the
# safe defaults (with first-match-wins, a host file is read BEFORE `Host *`)
# or put a real hostname in the repo. ADR 0021.
_ssh_host_lint() {
  local t=$1 name err rel
  name=$(basename "$t" .conf.tmpl)
  rel=$(profile_rel "$t")
  valid_slug "$name" || die "$rel: name must match [a-z0-9-]"
  err=$(awk '
    { line = $0; sub(/#.*/, "", line); sub(/^[ \t]+/, "", line); if (line == "") next
      n = split(line, f, /[ \t=]+/); k = tolower(f[1]); v = tolower(f[2]) }
    k == "match" || k == "include" { print NR ": " f[1] " is not allowed in a host template (only Host <name> blocks)" }
    k == "host" { for (i = 2; i <= n; i++) { h = f[i]; gsub(/"/, "", h); if (h ~ /[*?!]/) print NR ": host pattern \"" f[i] "\" — templates name hosts literally (no * ? !)" } }
    k == "hostname" && f[2] !~ /^\{\{/   { print NR ": HostName must be a {{ VARIABLE }} from local.env, not a real name" }
    k == "forwardagent" && v !~ /^"?no"?$/ { print NR ": ForwardAgent — use ProxyJump instead" }
    k == "forwardx11" && v == "yes"        { print NR ": ForwardX11" }
    k == "forwardx11trusted" && v == "yes" { print NR ": ForwardX11Trusted" }
    k == "identitiesonly" && v !~ /^"?yes"?$/ { print NR ": IdentitiesOnly must stay yes" }
    k == "stricthostkeychecking" && (v ~ /^"?(no|off|false)"?$/) { print NR ": StrictHostKeyChecking " f[2] }
    k == "userknownhostsfile" && v ~ /^"?\/dev\/null/ { print NR ": UserKnownHostsFile /dev/null" }
  ' "$t")
  [[ -z $err ]] || die "$rel is unsafe:"$'\n'"$err"
}

# Host entries are opt-in per machine (ADR 0012): SSH_HOSTS in local.env lists
# the ssh/hosts/<name>.conf.tmpl (of any profile layer, ADR 0026) to enable. Disabled hosts are not rendered and
# need none of their variables. config.d/40-* belongs to this module: a file
# there whose host is not enabled (disabled, or its template left the repo) is
# removed. 50-* to 89-* are the machine's own hand-written hosts, never touched.
_ssh_hosts() {
  local t f name available=() enabled=()
  local -a templates
  local -A tmpl=()
  profile_list templates 'ssh/hosts/*.conf.tmpl'
  for t in "${templates[@]}"; do
    _ssh_host_lint "$t"
    name=$(basename "$t" .conf.tmpl)
    available+=("$name")
    tmpl[$name]=$t
  done
  read -r -a enabled <<<"${SSH_HOSTS:-}"
  for name in "${enabled[@]}"; do
    [[ " ${available[*]} " == *" $name "* ]] \
      || die "SSH_HOSTS: unknown host '$name' (available: ${available[*]:-none})"
  done
  for name in "${enabled[@]}"; do
    render_to "${tmpl[$name]}" "$HOME/.ssh/config.d/40-$name.conf" 600
  done
  for f in "$HOME"/.ssh/config.d/40-*.conf; do
    [[ -e $f ]] || continue
    name=$(basename "$f" .conf)
    name=${name#40-}
    [[ " ${enabled[*]} " == *" $name "* ]] || remove_file "$f"
  done
  ((${#enabled[@]})) \
    || log_info "hosts: none enabled (available: ${available[*]:-none}; set SSH_HOSTS in local.env)"
}
