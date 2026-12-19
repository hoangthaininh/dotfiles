#!/usr/bin/env bash
# ./restore puts back what an install replaced (and can itself be undone);
# old backup runs are pruned; two writers never run at once.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
t_install >/dev/null 2>&1
B=$HOME/.local/state/dotfiles/backup

# A hand edit, replaced by install, comes back with ./restore.
echo "# my hand edit" >>"$HOME/.ssh/config"
edited=$(cat "$HOME/.ssh/config")
out=$(t_install 2>&1)
run=$(sed -n 's/.*undo: \.\/restore \([0-9-]*\)).*/\1/p' <<<"$out" | sed 's/\x1b\[[0-9;]*m//g')
[[ -n $run && -f $B/$run/.ssh/config ]] || fail "install did not name its backup run (got '$run')"
grep -qx '    ~/\.ssh/config' < <("$REPO/restore" --list) || fail "--list does not show the backed-up file as ~/.ssh/config: $("$REPO/restore" --list)"

"$REPO/restore" --dry-run "$run" >/dev/null 2>&1
[[ $(cat "$HOME/.ssh/config") != "$edited" ]] || fail "restore --dry-run changed a file"
"$REPO/restore" "$run" >/dev/null 2>&1 || fail "restore failed"
assert_eq "$(cat "$HOME/.ssh/config")" "$edited" "restore brings back the replaced file"
assert_eq "$(t_mode "$HOME/.ssh/config")" 600 "restore keeps the mode"
"$REPO/install" --no-systemd --check >/dev/null 2>&1 && fail "a restored hand edit must show as drift"
# A second restore of the same run changes nothing.
out=$("$REPO/restore" "$run" 2>&1)
assert_contains "$out" "restored: 0 changed" "restore is idempotent"

# Bad run names are refused (no path tricks).
"$REPO/restore" "../../.ssh" >/dev/null 2>&1 && fail "restore accepted a path as a run name"
"$REPO/restore" 20000101-000000 >/dev/null 2>&1 && fail "restore accepted a missing run"

# Pruning: only the newest DOTFILES_BACKUP_KEEP runs are kept.
for i in $(seq -w 1 30); do mkdir -p "$B/20000101-0000$i-1"; done
echo "# edit" >>"$HOME/.ssh/config"
DOTFILES_BACKUP_KEEP=5 t_install >/dev/null 2>&1
assert_eq "$(($(find "$B" -mindepth 1 -maxdepth 1 -type d | wc -l)))" 5 "old backup runs pruned"
[[ ! -d $B/20000101-000001-1 ]] || fail "the oldest run was kept"

# Lock: while another writer holds it, install gives up with a clear message.
lock=$HOME/.local/state/dotfiles/lock
# The holder IS the sleeping process (exec), so killing it frees the lock and
# leaves nothing behind (a locking tool's own child would outlive it).
(
  exec 9>>"$lock"
  lock_fd exclusive 9 5
  exec sleep 5
) &
holder=$!
sleep 0.3
out=$(DOTFILES_LOCK_WAIT=1 t_install 2>&1) && fail "install ran while another writer held the lock"
assert_contains "$out" "another ./install or ./restore is running" "lock message"
kill "$holder" 2>/dev/null || true
wait "$holder" 2>/dev/null || true
echo "restore: ok"
