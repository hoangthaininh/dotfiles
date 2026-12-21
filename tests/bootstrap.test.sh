#!/usr/bin/env bash
# bootstrap (ADR 0037): safe to download (one function, called on the last
# line), carries the release signers of .github/allowed_signers, runs only a
# release whose tag a known key signed, and sets up a machine end to end —
# resumably. Runs on a local copy of the engine, in a throwaway $HOME, without
# sudo or systemd.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"
B=$REPO/bootstrap

# --- the file itself ---------------------------------------------------------------------
assert_eq "$(tail -n1 "$B")" 'main "$@"' "the last line runs everything (a partial download runs nothing)"
assert_eq "$(grep -c '^main "\$@"$' "$B")" 1 "main is called once"
diff <(sed -n '/^# >>> allowed_signers$/,/^# <<< allowed_signers$/p' "$B" | grep -v '^#') \
  <(grep -v '^#' "$REPO/.github/allowed_signers" | grep .) >/dev/null \
  || fail "the signers embedded in bootstrap differ from .github/allowed_signers"
assert_contains "$("$B" --help)" "bash <(curl -fsSL" "help shows the one command"
# --help prints text kept in the script (once restarted under bash 5 on macOS
# the file is a copy without its header): it must be the header itself.
assert_eq "$("$B" --help)" "$(awk 'NR > 1 && !/^#/ { exit } NR > 1 && !/^# shellcheck / { sub(/^# ?/, ""); print }' "$B")" "--help is the header"

# --- an engine to install: this tree, with a release tag signed by a test key ----------
# The tree is copied BEFORE t_home: t_home ignores the system git config,
# where CI containers trust the checkout (safe.directory).
src=$(t_tmpdir)
t_copy_tree "$src"
[[ -x $src/bootstrap && -x $src/install ]] || fail "the engine copy is incomplete"
t_home
export NO_SYSTEMD=1 # never the real user's systemd
key=$(t_tmpdir)/release
ssh-keygen -q -t ed25519 -N '' -C t -f "$key"
signers=$(t_tmpdir)/signers
echo "rel@test.invalid namespaces=\"git\" $(cut -d' ' -f1,2 "$key.pub")" >"$signers"
g() { git -C "$src" -c user.name=R -c user.email=rel@test.invalid -c gpg.format=ssh -c user.signingkey="$key.pub" "$@"; }
g init -q -b main
g add -A
g -c commit.gpgsign=true commit -q -m "release"
g -c tag.gpgsign=true tag -a v9.9.9 -m v9.9.9
export BOOTSTRAP_REPO=$src BOOTSTRAP_ALLOWED_SIGNERS=$signers

# --- dry run: nothing changes ---------------------------------------------------------
dir=$HOME/engine
out=$("$B" --dry-run --yes --no-sudo --profile example --dir "$dir" 2>&1) || fail "dry run failed: $out"
[[ ! -e $dir ]] || fail "--dry-run created the engine directory"

# --- the whole machine, unattended ------------------------------------------------------
out=$("$B" --yes --no-sudo --profile example --primary globex --dir "$dir" 2>&1) || fail "bootstrap failed: $out"
assert_contains "$out" "engine: v9.9.9 (signature verified)" "the release is verified"
grep -qx 'PRIMARY_IDENTITY=globex' "$DOTFILES_LOCAL_ENV" || fail "--primary did not choose the machine's primary identity"
assert_contains "$out" "WARNING: test override in the environment: BOOTSTRAP_ALLOWED_SIGNERS=$signers" "a replaced trust anchor is announced"
assert_contains "$out" "WARNING: test override in the environment: BOOTSTRAP_REPO=$src" "a replaced source is announced"
assert_eq "$(git -C "$dir" describe --tags)" v9.9.9 "the engine is at the release"
assert_eq "$(git -C "$dir" rev-parse --abbrev-ref HEAD)" main "on main, so updates can fast-forward"
grep -qx 'PROFILE_PATH=examples/profile' "$DOTFILES_LOCAL_ENV" || fail "the example profile was not selected"
[[ -L $HOME/.config/zsh && -f $HOME/.ssh/config && -L $HOME/.local/bin/dotfiles ]] || fail "install did not run"
if [[ $(login_shell) != */zsh ]]; then
  assert_contains "$out" "left for you: make zsh your login shell" "the login shell is left to the person under --yes"
else
  [[ $out != *"make zsh your login shell"* ]] || fail "asked to change a login shell that is zsh already"
fi
assert_contains "$out" "left for you: log out and back in" "the final steps are listed"

# --- resumable: a second run does nothing twice -----------------------------------------
out=$("$B" --yes --no-sudo --profile example --dir "$dir" 2>&1) || fail "second run failed: $out"
assert_contains "$out" "Install (./install): done before" "a done step is skipped"

# --- the documented form: bash <(curl …), with the EMBEDDED keys -----------------------
# The script is a pipe that bash has read to the end: nothing may be read back
# from it. Here no BOOTSTRAP_ALLOWED_SIGNERS: the keys in the code decide.
t_home
export NO_SYSTEMD=1
piped() { env -u BOOTSTRAP_ALLOWED_SIGNERS bash <(cat "$1") "${@:2}"; }
out=$(piped "$B" --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1) && fail "a release signed by a test key passed the real release keys"
assert_contains "$out" "release v9.9.9 is NOT signed by a known release key" "piped: the embedded real keys are read, and refuse a test key"
mine=$(t_tmpdir)/bootstrap
sed "/^# >>> allowed_signers\$/,/^# <<< allowed_signers\$/{/^#/!c\\
$(cat "$signers")
}" "$B" >"$mine"
grep -qF "$(cut -d' ' -f3- "$signers")" "$mine" || fail "the test copy does not embed the test key"
out=$(piped "$mine" --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1) || fail "piped bootstrap failed: $out"
assert_contains "$out" "engine: v9.9.9 (signature verified)" "piped: the embedded keys verify the release"
[[ -z $(find "${TMPDIR:-/tmp}" -maxdepth 1 -newer "$mine" -name 'tmp.*' -user "$(id -u)" 2>/dev/null) ]] || fail "the bootstrap left a temporary file"

# --- a run that stops halfway keeps what it left for the person -------------------------
t_home
export NO_SYSTEMD=1
rm -f "$HOME"/.ssh/id_ed25519_globex*
t_sed_i '/^EMAIL_GLOBEX=/d' "$DOTFILES_LOCAL_ENV"
out=$("$B" --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1) && fail "install ran without EMAIL_GLOBEX"
assert_contains "$out" "EMAIL_GLOBEX is not set" "a missing e-mail stops the install step, named"
echo "EMAIL_GLOBEX=work@test.invalid" >>"$DOTFILES_LOCAL_ENV"
out=$("$B" --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1) || fail "the resumed run failed: $out"
assert_contains "$out" "left for you: create $HOME/.ssh/id_ed25519_globex" "a key left for later is still listed after a resume"
ssh-keygen -q -t ed25519 -a 16 -N 'test-pass' -C t -f "$HOME/.ssh/id_ed25519_globex"
out=$("$B" --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1) || fail "the third run failed: $out"
[[ $out != *"create $HOME/.ssh/id_ed25519_globex"* ]] || fail "a key that exists is still listed"
assert_contains "$out" "GitHub: register the keys: done before" "the register step is done"
assert_contains "$out" "left for you: register the key of 'personal'" "a done step's reminder is listed again"
dir=$HOME/engine

# --- a machine installed from another engine: refused, nothing created -------------------
out=$("$B" --yes --no-sudo --profile example --dir "$HOME/second" 2>&1) && fail "a second engine was set up over the first"
assert_contains "$out" "already installed on this machine, from $(cd "$dir" && pwd -P)" "the existing engine is named (its real path: /private/var on macOS)"
assert_contains "$out" "cd $dir && git pull --ff-only && ./install" "the update command is given"
[[ ! -e $HOME/second ]] || fail "the second engine was created anyway"
"$B" --dry-run --yes --no-sudo --profile example --dir "$HOME/second" >/dev/null 2>&1 && fail "--dry-run hid the refusal"
assert_eq "$(readlink -f "$HOME/.local/bin/dotfiles")" "$dir/bin/dotfiles" "the links still point to the first engine"

# --- an unsigned or foreign release is refused, before anything runs --------------------
t_home
export NO_SYSTEMD=1
evil=$(t_tmpdir)/evil
ssh-keygen -q -t ed25519 -N '' -C t -f "$evil"
g -c tag.gpgsign=true -c user.signingkey="$evil.pub" tag -a v9.9.10 -m v9.9.10
out=$("$B" --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1) && fail "a release signed by an unknown key was run"
assert_contains "$out" "release v9.9.10 is NOT signed by a known release key" "foreign signature refused"
[[ ! -e $HOME/.ssh/config ]] || fail "something was installed from an unverified release"
# An OpenPGP signature is never accepted: for one, git would ask the user's
# keyring (which here holds the key) and never read the release keys.
if command -v gpg >/dev/null; then
  t_gpg
  git -C "$src" tag -d v9.9.10 >/dev/null
  git -C "$src" -c user.name=P -c user.email=pgp@test.invalid -c gpg.format=openpgp -c user.signingkey="$T_GPG_KEY" tag -s v9.9.11 -m v9.9.11
  git -C "$src" -c gpg.ssh.allowedSignersFile="$signers" verify-tag v9.9.11 >/dev/null 2>&1 \
    || fail "test setup: the OpenPGP tag should pass 0.2.7's check (the keyring holds its key)"
  out=$("$B" --yes --no-sudo --profile example --dir "$HOME/engine2" 2>&1) && fail "an OpenPGP-signed release was run"
  assert_contains "$out" "release v9.9.11 is NOT signed by a known release key" "OpenPGP refused"
  [[ ! -e $HOME/.ssh/config ]] || fail "something was installed from an OpenPGP-signed release"
  git -C "$src" tag -d v9.9.11 >/dev/null
  g -c tag.gpgsign=true -c user.signingkey="$evil.pub" tag -a v9.9.10 -m v9.9.10 # as the next case expects
fi

# --- an existing private profile, cloned with gh -----------------------------------------
t_home
export NO_SYSTEMD=1
# The default profile: <engine>/profile, cloned from the profile repository.
unset PROFILE_PATH
# Drop the foreign tag of the previous case: the latest tag is a verified one again.
git -C "$src" tag -d v9.9.10 >/dev/null
prof=$(t_tmpdir)/profile-repo
cp -a "$REPO/examples/profile" "$prof"
git -C "$prof" init -q -b main && git -C "$prof" add -A
git -C "$prof" -c user.name=P -c user.email=p@test.invalid -c commit.gpgsign=false commit -q -m profile
ghf=$(t_tmpdir)
cat >"$ghf/gh" <<EOF
#!/usr/bin/env bash
# fake gh: logged in only if \$FAKE_GH_LOGGED_IN; clones me/profile from $prof
case "\$1 \$2" in
  "auth status") [[ -n \${FAKE_GH_LOGGED_IN:-} ]] ;;
  "repo clone") [[ \$3 == me/profile ]] || exit 1; git clone -q "$prof" "\$4" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$ghf/gh"
dir=$HOME/engine
out=$(PATH="$ghf:$PATH" "$B" --yes --no-sudo --profile me/profile --dir "$dir" 2>&1) && fail "a private profile was cloned without a gh login"
assert_contains "$out" "gh is not logged in" "no login, no clone, and it says so"
out=$(FAKE_GH_LOGGED_IN=1 PATH="$ghf:$PATH" "$B" --yes --no-sudo --profile me/profile --dir "$dir" 2>&1) || fail "bootstrap with a profile repo failed: $out"
assert_contains "$out" "profile: me/profile in $dir/profile" "the profile repository is cloned"
[[ -d $dir/profile/.git && -f $dir/profile/identity/globex.conf ]] || fail "the profile was not cloned into the engine"
mkdir -p "$HOME/Workspace/clients/globex/r" && git -C "$HOME/Workspace/clients/globex/r" init -q
assert_eq "$(git -C "$HOME/Workspace/clients/globex/r" config user.email)" "work@test.invalid" "the cloned profile is the one installed"

# --- packages: through sudo + apt-get (fakes); a headless machine skips desktop ones ---
# Linux: apt and the display manager (macOS: Homebrew, tests/bootstrap-start and
# bootstrap-macos; a Mac is always a desktop).
if [[ $_PLATFORM_OS == linux ]]; then
  fk=$(t_tmpdir)
  cat >"$fk/sudo" <<'EOF'
#!/bin/sh
# fake sudo: runs the command as the same user
"$@"
EOF
  cat >"$fk/apt-get" <<'EOF'
#!/bin/sh
echo "$*" >>"$FAKE_APT_LOG"
EOF
  chmod +x "$fk/sudo" "$fk/apt-get"
  for m in headless desktop; do
    t_home
    export NO_SYSTEMD=1 FAKE_APT_LOG=$T_ROOT/apt-$m.log
    out=$(PATH="$fk:$PATH" "$B" --yes --"$m" --profile example --dir "$HOME/engine" 2>&1) || fail "bootstrap --$m failed: $out"
    assert_contains "$out" "machine: $m (--$m)" "--$m is shown"
    grep -q -- "install -y -qq git gh" "$FAKE_APT_LOG" || fail "--$m: the base packages were not installed"
    grep -q -- " tmux " "$FAKE_APT_LOG" || fail "--$m: the modules' packages were not installed"
  done
  grep -q wl-clipboard "$T_ROOT/apt-headless.log" && fail "a headless machine got desktop-only packages"
  grep -q wl-clipboard "$T_ROOT/apt-desktop.log" || fail "a desktop did not get its clipboard package"
  # Detection, without a flag: no display manager and no graphical session is headless.
  out=$(env -u DISPLAY -u WAYLAND_DISPLAY BOOTSTRAP_DISPLAY_MANAGER=/nonexistent "$B" --dry-run --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1)
  assert_contains "$out" "machine: headless (detected" "headless detected"
  out=$(env -u DISPLAY -u WAYLAND_DISPLAY BOOTSTRAP_DISPLAY_MANAGER=/dev/null "$B" --dry-run --yes --no-sudo --profile example --dir "$HOME/engine" 2>&1)
  assert_contains "$out" "machine: desktop (detected" "a display manager makes a desktop"
fi

# --- a new profile starts neutral: schema 1, no shell code until chosen (ADR 0040) ------
t_home
export NO_SYSTEMD=1
"$B" --yes --no-sudo --profile new --dir "$HOME/engine" >/dev/null 2>&1 || true # stops: new asks questions
conf=$HOME/engine/profile/profile.conf
[[ -f $conf ]] || fail "--profile new made no profile.conf"
assert_eq "$(git config -f "$conf" profile.schema)" 1 "a new profile is schema 1"
assert_eq "$(git config -f "$conf" shell.enabled || true)" "" "a new profile enables no shell code"

# --- options ------------------------------------------------------------------------
t_home # a machine without dotfiles: each refusal for its own reason
out=$("$B" --yes --no-sudo --dir "$HOME/x" 2>&1) && fail "--yes without --profile was accepted"
assert_contains "$out" "--profile is required with --yes" "--yes needs --profile"
out=$("$B" --yes --no-sudo --profile 'not a repo' 2>&1) && fail "a bad --profile was accepted"
assert_contains "$out" "--profile must be owner/repo, new or example" "a bad --profile is refused"
echo "bootstrap: ok"
