#!/usr/bin/env bash
# git module: delta becomes the pager only while it is installed, git really
# pages through it, and uninstalling it restores plain less on the next install.
# A fake delta marks what it pages; the real one (CI) is checked by the doctor.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
fake=$(t_tmpdir)
cat >"$fake/delta" <<'EOF'
#!/bin/sh
# fake delta: --color-only passes lines through; as a pager, marks its output
[ "$1" = --color-only ] && exec cat
sed 's/^/DELTA| /'
EOF
chmod +x "$fake/delta"
base_path=$PATH
export PATH="$fake:$base_path"

t_install >/dev/null 2>&1 || fail "install failed"
[[ $(readlink "$HOME/.config/git/delta.gitconfig") == "$REPO/git/delta.gitconfig" ]] || fail "delta config not linked although delta is installed"
mkdir -p "$HOME/Workspace/personal/r"
r=$HOME/Workspace/personal/r
git -C "$r" init -q
assert_eq "$(git -C "$r" config --get core.pager)" "delta" "core.pager"
assert_eq "$(git -C "$r" config --get interactive.diffFilter)" "delta --color-only" "git add -p filter"

# git pages through delta when stdout is a terminal.
if command -v script >/dev/null; then
  printf 'x\n' >"$r/f"
  git -C "$r" add f
  printf 'y\n' >"$r/f"
  if [[ $_PLATFORM_OS == darwin ]]; then # BSD script: the command after the file
    out=$(script -q /dev/null git -C "$r" diff 2>&1 </dev/null)
  else
    out=$(script -qec "git -C '$r' diff" /dev/null 2>&1)
  fi
  assert_contains "$out" "DELTA| " "git diff on a terminal must go through delta"
fi

# Uninstalled → the next install unlinks it and git falls back to less.
# (Only where no system delta would still be found.)
if ! PATH=$base_path command -v delta >/dev/null; then
  export PATH=$base_path
  out=$("$REPO/install" --no-systemd --check git 2>&1) && fail "a removed delta was not reported as drift"
  t_install >/dev/null 2>&1 || fail "install failed without delta"
  [[ ! -e $HOME/.config/git/delta.gitconfig ]] || fail "delta config still linked after delta was removed"
  assert_eq "$(git -C "$r" config --get core.pager || echo unset)" "unset" "no pager override without delta"
fi
# With no identity deployed, the doctor checks github.com, never an empty forge name.
t_home
t_install >/dev/null 2>&1 || fail "install failed"
rm -f "$HOME/.config/git/identities.gitconfig"
out=$("$REPO/identity/doctor" 2>&1) && fail "the identity doctor passed without any identity"
[[ $out != *"FAIL : "* ]] || fail "the identity doctor checked an empty forge name"
assert_contains "$out" "github.com: " "falls back to checking github.com"
echo "git: ok"
