#!/usr/bin/env bash
# secrets module: direnv helpers deployed; with age installed, an encrypted
# .env loads into an allowed directory's environment (values literal), and
# age-env edit round-trips without leaving plaintext behind.
# shellcheck disable=SC2016  # editor and direnv scripts are literal on purpose
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
t_install >/dev/null 2>&1 || fail "install failed"
[[ -L $HOME/.config/direnv/lib/dotfiles-secrets.sh ]] || fail "direnv helpers not linked"
[[ -L $HOME/.local/bin/age-env ]] || fail "age-env not on PATH"
assert_eq "$(stat -c %a "$HOME/.config/age")" 700 "age directory mode"
# The global ignore keeps plaintext .env out of commits, but not the encrypted files.
g=$(t_tmpdir)
git init -q "$g" && touch "$g/.env" "$g/.env.local" "$g/.env.age" "$g/.env.sops"
git -C "$g" check-ignore -q .env.age && fail ".env.age is ignored: it could never be committed"
git -C "$g" check-ignore -q .env.sops && fail ".env.sops is ignored: it could never be committed"
git -C "$g" check-ignore -q .env || fail "a plaintext .env is not ignored"
git -C "$g" check-ignore -q .env.local || fail "a plaintext .env.local is not ignored"
out=$("$REPO/doctor" --no-systemd secrets 2>&1) || {
  echo "$out"
  fail "secrets doctor failed"
}
if ! command -v age >/dev/null || ! command -v direnv >/dev/null; then
  echo "secrets: age/direnv not installed — round trips skipped"
  exit 0
fi

# age-env: init, then edit with a scripted editor; the plaintext is gone after.
export XDG_RUNTIME_DIR
XDG_RUNTIME_DIR=$(t_tmpdir)
chmod 700 "$XDG_RUNTIME_DIR"
"$HOME/.local/bin/age-env" init >/dev/null
assert_eq "$(stat -c %a "$HOME/.config/age/keys.txt")" 600 "identity mode"
p=$HOME/proj
mkdir -p "$p"
printf '#!/bin/sh\nprintf "API_TOKEN=s3cr3t\\nQUOTED=\\"a b\\"\\n" >"$1"\n' >"$T_ROOT/editor"
chmod +x "$T_ROOT/editor"
(cd "$p" && EDITOR=$T_ROOT/editor "$HOME/.local/bin/age-env" edit) >/dev/null || fail "age-env edit failed"
grep -q '^-----BEGIN AGE ENCRYPTED FILE-----' "$p/.env.age" || fail ".env.age is not age-encrypted (armored)"
grep -q s3cr3t "$p/.env.age" && fail "plaintext in .env.age"
[[ -z $(ls -A "$XDG_RUNTIME_DIR") ]] || fail "age-env edit left plaintext in XDG_RUNTIME_DIR"
# Without XDG_RUNTIME_DIR, edit refuses rather than writing plaintext to disk.
(cd "$p" && env -u XDG_RUNTIME_DIR EDITOR=true "$HOME/.local/bin/age-env" edit) >/dev/null 2>&1 \
  && fail "age-env edit ran without XDG_RUNTIME_DIR"

# direnv itself: an allowed .envrc with use_age_env exports the values.
echo 'use_age_env' >"$p/.envrc"
export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share
(cd "$p" && direnv allow . 2>/dev/null)
got=$(cd "$p" && direnv exec . bash -c 'printf "%s|%s" "$API_TOKEN" "$QUOTED"' 2>/dev/null)
assert_eq "$got" "s3cr3t|a b" "direnv loads the encrypted .env"
# A file that does not decrypt loads nothing and fails.
echo garbage >"$p/.env.age"
got=$(cd "$p" && direnv exec . bash -c 'printf "%s" "${API_TOKEN:-unset}"' 2>/dev/null) || true
[[ $got != s3cr3t ]] || fail "a broken .env.age still exported values"
echo "secrets: ok"
