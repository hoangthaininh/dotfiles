#!/usr/bin/env bash
# tmux module: config loads (twice: reload is idempotent), local.conf wins and
# survives installs, splits keep the directory, tmux-project names sessions.
# Every server here uses its own socket under $T_ROOT (never the user's).
# shellcheck disable=SC2016  # tmux formats in single quotes are expanded by tmux
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"
command -v tmux >/dev/null || fail "tmux is not installed"

t_home
"$REPO/install" --no-systemd tmux >/dev/null 2>&1 || fail "install tmux failed"
S=$(_t_sockdir)/probe.tmux # a short path: macOS (helpers.sh)
tm() { tmux -S "$S" "$@" </dev/null; }
tm -f /dev/null new-session -d -s probe -c "$HOME" 'sleep 300'

# --- config ------------------------------------------------------------------------
for i in 1 2; do
  out=$(tm source-file "$HOME/.config/tmux/tmux.conf" 2>&1) || fail "config load #$i: $out"
done
assert_eq "$(tm show -s terminal-features | grep -c RGB)" "1" "reload must not duplicate array entries"
# prefix ? (tmux's list-keys -N) explains every binding the config adds.
notes=$(tm list-keys -N)
for want in "Split side by side, in this directory" "Open or switch to a project (tmux-project)" "Suspend this tmux"; do
  assert_contains "$notes" "$want" "prefix ? explains: $want"
done
unnoted=$(grep -E '^[[:space:]]*bind(-key)? ' "$REPO/tmux/tmux.conf" | grep -v -- '^bind -N "' || true)
assert_eq "$unnoted" "" "every binding in tmux.conf is 'bind -N \"note\" …' (prefix ? and the reference list it)"
assert_eq "$(tm show -g update-environment | grep -c WAYLAND_DISPLAY)" "1" "reload must not duplicate update-environment"
assert_eq "$(tm show -gv prefix) $(tm show -gv prefix2)" "C-Space C-b" "prefix"
assert_eq "$(tm show -gwv mode-keys)" "vi" "copy mode keys"
for k in c '|' - % '"'; do
  grep -q 'pane_current_path' < <(tm list-keys -T prefix "$k") || fail "prefix $k does not keep the directory"
done

# A split really opens in the pane's directory.
mkdir -p "$HOME/proj/deep"
# pane_path <target> — the pane's directory, once its process has started (≤ 2 s).
pane_path() {
  local i p
  for i in {1..20}; do
    p=$(tm display -p -t "$1" '#{pane_current_path}')
    [[ $p == "$HOME"/* ]] && break
    sleep 0.1
  done
  printf '%s' "$p"
}
tm new-window -t probe -c "$HOME/proj/deep" 'sleep 300'
[[ $(pane_path probe) == "$HOME/proj/deep" ]] || fail "new-window -c did not start in the directory"
tm split-window -t probe -c '#{pane_current_path}' 'sleep 300'
assert_eq "$(pane_path probe)" "$HOME/proj/deep" "split keeps the directory"

# --- local.conf: sourced last, created once, never overwritten ---------------------------
echo 'set -g history-limit 1234' >>"$HOME/.config/tmux/local.conf"
tm source-file "$HOME/.config/tmux/tmux.conf"
assert_eq "$(tm show -gv history-limit)" "1234" "local.conf must override the shared config"
assert_contains "$("$REPO/install" --no-systemd tmux 2>&1)" "done: 0 changed" "re-install must be a no-op"
grep -qx 'set -g history-limit 1234' "$HOME/.config/tmux/local.conf" || fail "install overwrote local.conf"
echo 'set -g no-such-option 1' >>"$HOME/.config/tmux/local.conf"
out=$("$REPO/doctor" --no-systemd tmux 2>&1) && fail "doctor accepted a broken local.conf"
assert_contains "$out" "no-such-option" "doctor must name the bad option"
t_sed_i '/no-such-option/d' "$HOME/.config/tmux/local.conf"

# --- ~/.tmux.conf shadows the managed config ------------------------------------------
touch "$HOME/.tmux.conf"
assert_contains "$("$REPO/install" --no-systemd tmux 2>&1)" "tmux.conf exists" "install must flag ~/.tmux.conf"
assert_contains "$("$REPO/doctor" --no-systemd tmux 2>&1)" "WARN" "doctor must flag ~/.tmux.conf"
rm -f "$HOME/.tmux.conf"

# --- tmux-project ---------------------------------------------------------------------------
# It talks to the default server of $TMUX_TMPDIR (isolated by t_home).
tp() { "$HOME/.local/bin/tmux-project" "$@" </dev/null; }
mkdir -p "$HOME/a/web" "$HOME/b/web" "$HOME/my.app"
assert_eq "$(tp -d "$HOME/a/web")" "web" "session named after the directory"
assert_eq "$(tp -d "$HOME/a/web")" "web" "same directory → same session"
assert_eq "$(tp -d "$HOME/b/web")" "b-web" "name clash → parent prefixed"
assert_eq "$(tp -d "$HOME/my.app")" "my_app" "tmux-forbidden characters replaced"
assert_eq "$(tmux list-sessions -F '#S' | sort | tr '\n' ' ')" "b-web my_app web " "exactly one session per directory"
assert_eq "$(tmux display -p -t '=b-web:' '#{session_path}')" "$HOME/b/web" "session starts in its directory"
ln -s "$HOME/a" "$HOME/a-link"
assert_eq "$(tp -d "$HOME/a-link/web")" "web" "a symlinked path reuses the directory's session"
out=$(tp -d "$HOME/nope" 2>&1) && fail "a missing directory was accepted"
assert_contains "$out" "not a directory: $HOME/nope" "missing directory message names it"
# Both names taken by other directories: refused, with what to do instead.
mkdir -p "$HOME/c/b/web"
tmux new-session -d -s c-web -c "$HOME" 'sleep 300' # someone else's session named like the fallback
mkdir -p "$HOME/c/web"
out=$(tp -d "$HOME/c/web" 2>&1) && fail "a clash on both names was accepted"
assert_contains "$out" "session 'c-web' belongs to $HOME — use: tmux new -s <name> -c $HOME/c/web" "a double clash names the owner and the way out"
out=$(tp a b 2>&1) && fail "two directories were accepted"
assert_contains "$out" "usage: tmux-project [-d] [dir]" "usage on a wrong call"
# No directory and no fzf: the current directory (a terminal without the picker).
mkdir -p "$HOME/here/proj"
nofzf=$(t_tmpdir)
for c in bash tmux basename dirname tr ls; do ln -s "$(command -v "$c")" "$nofzf/$c"; done
assert_eq "$(cd "$HOME/here/proj" && PATH=$nofzf "$HOME/.local/bin/tmux-project" -d </dev/null)" "proj" "without fzf: the current directory"
# Inside tmux it switches the client instead of nesting an attach.
fk=$(t_tmpdir)
real_tmux=$(command -v tmux)
printf '#!/bin/sh\nif [ "$1" = switch-client ]; then echo "switch $*"; exit 0; fi\nexec %s "$@"\n' "$real_tmux" >"$fk/tmux"
chmod +x "$fk/tmux"
# $TMUX as tmux sets it (socket,pid,session): the client must reach the test's server.
inside="$(tmux display -p '#{socket_path}'),0,0"
out=$(TMUX=$inside PATH="$fk:$PATH" "$HOME/.local/bin/tmux-project" "$HOME/a/web" </dev/null 2>&1) || fail "switch inside tmux failed: $out"
assert_eq "$out" "switch switch-client -t =web" "inside tmux: switch the client to the session"
tmux kill-server

# --- doctor with a long TMPDIR: its probe socket must not depend on it ------------------
long=$T_ROOT/$(printf 'very-long-directory-name-%02d/' {1..6})
mkdir -p "$long"
out=$(TMPDIR=$long "$REPO/doctor" --no-systemd tmux 2>&1) || fail "tmux doctor failed under a long TMPDIR (${#long} bytes): $out"

# --- doctor (clean) --------------------------------------------------------------------
"$REPO/doctor" --no-systemd tmux >"$T_ROOT/doctor.out" 2>&1 || {
  cat "$T_ROOT/doctor.out"
  fail "tmux doctor failed on a clean install"
}
echo "tmux: ok"
