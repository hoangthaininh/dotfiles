#!/usr/bin/env bash
# secrets module: direnv helpers deployed; with age installed, an encrypted
# .env loads into an allowed directory's environment (values literal), and
# dotfiles secrets edit round-trips without leaving plaintext behind.
# shellcheck disable=SC2016  # editor and direnv scripts are literal on purpose
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
t_install >/dev/null 2>&1 || fail "install failed"
[[ -L $HOME/.config/direnv/lib/dotfiles-secrets.sh ]] || fail "direnv helpers not linked"
[[ ! -e $HOME/.local/bin/age-env ]] || fail "age-env installed: it is dotfiles secrets now (ADR 0047)"
assert_eq "$(t_mode "$HOME/.config/age")" 700 "age directory mode"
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

# dotfiles secrets: init, then edit with a scripted editor; the plaintext is gone after.
export XDG_RUNTIME_DIR
XDG_RUNTIME_DIR=$(t_tmpdir)
chmod 700 "$XDG_RUNTIME_DIR"
"$HOME/.local/bin/dotfiles" secrets init >/dev/null
assert_eq "$(t_mode "$HOME/.config/age/keys.txt")" 600 "identity mode"
p=$HOME/proj
mkdir -p "$p"
printf '#!/bin/sh\nprintf "API_TOKEN=s3cr3t\\nQUOTED=\\"a b\\"\\n" >"$1"\n' >"$T_ROOT/editor"
chmod +x "$T_ROOT/editor"
(cd "$p" && EDITOR=$T_ROOT/editor "$HOME/.local/bin/dotfiles" secrets edit) >/dev/null || fail "dotfiles secrets edit failed"
grep -q '^-----BEGIN AGE ENCRYPTED FILE-----' "$p/.env.age" || fail ".env.age is not age-encrypted (armored)"
grep -q s3cr3t "$p/.env.age" && fail "plaintext in .env.age"
[[ -z $(ls -A "$XDG_RUNTIME_DIR") ]] || fail "dotfiles secrets edit left plaintext in XDG_RUNTIME_DIR"
# Without XDG_RUNTIME_DIR, edit refuses rather than writing plaintext to disk.
(cd "$p" && env -u XDG_RUNTIME_DIR EDITOR=true "$HOME/.local/bin/dotfiles" secrets edit) >/dev/null 2>&1 \
  && fail "dotfiles secrets edit ran without XDG_RUNTIME_DIR"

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
# --- sops and 1Password: the same contract, through fakes of their CLIs -----------
fk=$(t_tmpdir)
cat >"$fk/sops" <<EOF
#!/bin/sh
[ "\$1 \$2 \$3" = "--decrypt --output-type dotenv" ] || exit 9
case "\$4" in *bad*) exit 1 ;; esac
cat <<'DOTENV'
SOPS_TOKEN=from-sops
LIT="\$(touch $fk/ran)"
DOTENV
EOF
cat >"$fk/op" <<'EOF'
#!/bin/sh
[ "$1 $2" = "read --no-newline" ] || exit 9
case "$3" in op://Dev/api/token) printf s3cr3t-op ;; *) exit 1 ;; esac
EOF
chmod +x "$fk/sops" "$fk/op"
q=$HOME/proj2
mkdir -p "$q" && : >"$q/.env.sops" && : >"$q/bad.sops"
printf 'use_sops_env\nuse_op_env OP_TOKEN op://Dev/api/token\n' >"$q/.envrc"
(cd "$q" && PATH="$fk:$PATH" direnv allow . 2>/dev/null)
got=$(cd "$q" && PATH="$fk:$PATH" direnv exec . bash -c 'printf "%s|%s|%s" "$SOPS_TOKEN" "$OP_TOKEN" "$LIT"' 2>"$T_ROOT/direnv.err") || true
[[ $got == from-sops* ]] || fail "use_sops_env loaded nothing: $(cat "$T_ROOT/direnv.err"); fake: $(cat "$fk/sops")"
assert_eq "$got" "from-sops|s3cr3t-op|\$(touch $fk/ran)" "sops and op values loaded, kept literal"
[[ ! -e $fk/ran ]] || fail "a sops value was executed"
# Failures load nothing and say why.
printf 'GOOD=1\nBAD=two words\n' >"$q/plain.env" # an unquoted space: not dotenv
mkdir -p "$fk/plain"
cat >"$fk/plain/sops" <<EOF
#!/bin/sh
cat "$q/plain.env"
EOF
chmod +x "$fk/plain/sops"
printf 'use_sops_env\n' >"$q/.envrc"
(cd "$q" && direnv allow . 2>/dev/null)
out=$(cd "$q" && PATH="$fk/plain:$PATH" direnv exec . bash -c 'printf "%s" "${GOOD:-unset}"' 2>&1) || true
assert_contains "$out" "not valid dotenv" "an invalid dotenv line is named"
[[ $out == *unset ]] || fail "the valid part of an invalid dotenv file was loaded (all or nothing)"
printf 'use_sops_env bad.sops\n' >"$q/.envrc"
(cd "$q" && PATH="$fk:$PATH" direnv allow . 2>/dev/null)
out=$(cd "$q" && PATH="$fk:$PATH" direnv exec . bash -c 'printf "%s" "${SOPS_TOKEN:-unset}"' 2>&1) || true
assert_contains "$out" "could not decrypt" "a failing sops says so"
printf 'use_op_env OP_TOKEN op://Dev/api/missing\n' >"$q/.envrc"
(cd "$q" && PATH="$fk:$PATH" direnv allow . 2>/dev/null)
out=$(cd "$q" && PATH="$fk:$PATH" direnv exec . bash -c 'printf "%s" "${OP_TOKEN:-unset}"' 2>&1) || true
assert_contains "$out" "could not read op://Dev/api/missing" "a failing op read says so"
printf 'use_op_env 1BAD op://x/y/z\n' >"$q/.envrc"
(cd "$q" && PATH="$fk:$PATH" direnv allow . 2>/dev/null)
out=$(cd "$q" && PATH="$fk:$PATH" direnv exec . true 2>&1) || true
assert_contains "$out" "usage: use_op_env NAME" "a bad variable name is refused"
printf 'use_sops_env\n' >"$q/.envrc"
(cd "$q" && direnv allow . 2>/dev/null)
out=$(cd "$q" && PATH=$(dirname "$(command -v direnv)"):/usr/bin:/bin direnv exec . true 2>&1) || true
assert_contains "$out" "sops is not installed" "a missing sops is named"
# --- retired commands (ADR 0047): an old engine's links go, a user's own file stays ---
t_home
mkdir -p "$HOME/.local/bin"
ln -s "$REPO/bin/git-ssh-doctor" "$HOME/.local/bin/git-ssh-doctor"                                 # as 0.2.x installed it
printf '#!/bin/sh\necho mine\n' >"$HOME/.local/bin/age-env" && chmod +x "$HOME/.local/bin/age-env" # the user's own
t_install >/dev/null 2>&1 || fail "install failed over the retired links"
[[ ! -e $HOME/.local/bin/git-ssh-doctor && ! -L $HOME/.local/bin/git-ssh-doctor ]] || fail "the old git-ssh-doctor link was left behind"
assert_eq "$("$HOME/.local/bin/age-env")" mine "a file of the user's own named age-env is left alone"
out=$("$REPO/install" --check --no-systemd 2>&1) || fail "drift after retiring the links: $out"
echo "secrets: ok"
