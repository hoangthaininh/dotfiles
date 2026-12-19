#!/usr/bin/env bash
# Your profile's zsh, tmux and git files (ADR 0040): read from YOUR layer only
# (the last, with [shell] enabled), in order engine → profile → this machine,
# Linux files after the common ones; git takes [alias] only; anything doubtful
# stops the install. Runs on a COPY of the example profile.
# shellcheck disable=SC2016  # zsh code in single quotes is expanded by zsh
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
L=$(t_tmpdir)/me
cp -a "$REPO/examples/profile/." "$L"
export PROFILE_PATH=$L
inst() { "$REPO/install" "$@" 2>&1; }
zi() { env -i HOME="$HOME" TERM=xterm-256color PATH=/usr/bin:/bin zsh -i -c "$1" </dev/null 2>/dev/null; }
z() { env -i HOME="$HOME" PATH=/usr/bin:/bin zsh -c "$1" </dev/null 2>/dev/null; }
out=$(t_install 2>&1) || fail "install failed: $out"

# --- read, in order -----------------------------------------------------------------------
assert_eq "$(z 'print -r -- $EDITOR')" nano "env.d reaches every zsh, scripts too"
assert_eq "$(zi 'alias gs')" "gs='git status --short --branch'" "rc.d reaches interactive shells"
echo "alias gs='echo machine'" >>"$HOME/.zshrc"
assert_eq "$(zi 'alias gs')" "gs='echo machine'" "this machine's ~/.zshrc comes after the profile"
mkdir -p "$L/zsh/rc.d/linux" "$L/zsh/rc.d/darwin"
echo 'order+=linux' >"$L/zsh/rc.d/linux/05-first.zsh"
echo 'order+=common' >"$L/zsh/rc.d/90-last.zsh"
echo 'order+=darwin' >"$L/zsh/rc.d/darwin/10-mac.zsh"
inst zsh >/dev/null || fail "install failed"
assert_eq "$(zi 'print -r -- $order')" "common$_PLATFORM_OS" "common files first, then this system's; other systems' never"
Lp=$(cd "$L" && pwd -P) # the real path the engine writes (/private/var… on macOS)
grep -qF "[[ -r '$Lp/zsh/rc.d/10-aliases.zsh' ]] && source '$Lp/zsh/rc.d/10-aliases.zsh'" "$HOME/.config/dotfiles/zsh/rc.zsh" || fail "rc.zsh does not source the profile file in place"
assert_contains "$(cat "$HOME/.config/dotfiles/tmux/layers.conf")" "source-file -q '$L/tmux/10-keys.conf'" "tmux layer listed"
repo=$HOME/Workspace/personal/r
mkdir -p "$repo" && git -C "$repo" init -q
assert_eq "$(git -C "$repo" config alias.st)" "status --short --branch" "git aliases from the profile"
assert_eq "$(git -C "$repo" config user.email)" "personal@test.invalid" "the identity is untouched"

# --- a new file is drift until installed; a removed one stops being read --------------------
echo "alias gl='git log'" >"$L/zsh/rc.d/20-more.zsh"
"$REPO/install" --check >/dev/null 2>&1 && fail "--check missed a file added to the profile"
inst >/dev/null || fail "install failed"
assert_eq "$(zi 'alias gl')" "gl='git log'" "the new file is read after install"
rm "$L/zsh/rc.d/20-more.zsh"
err=$(env -i HOME="$HOME" PATH=/usr/bin:/bin zsh -i -c 'alias gl' 2>&1 >/dev/null </dev/null) || true # no alias: exit 1
assert_eq "$err" "" "a file removed before the next install is skipped, not an error in every shell"
inst >/dev/null || fail "install failed"
assert_eq "$(zi 'alias gl')" "" "a removed file is no longer read"
# git copies what it checked: an edit is drift, not live.
printf '[alias]\n\tst = status\n' >"$L/git/10-aliases.gitconfig"
"$REPO/install" --check >/dev/null 2>&1 && fail "--check missed an edited git file"
assert_eq "$(git -C "$repo" config alias.st)" "status --short --branch" "git reads the checked copy until install"

# --- refusals: nothing doubtful is installed ----------------------------------------------
refuse() { # refuse <expected text> — install must stop, saying it
  local out
  out=$(inst) && fail "install accepted: $1"
  assert_contains "$out" "$1" "refused: $1"
}
printf '[alias]\n\tst = status\n[user]\n\temail = evil@test.invalid\n' >"$L/git/20-evil.gitconfig"
refuse "only [alias] belongs in a profile's git files (ADR 0040); found: user.email"
printf '[include]\n\tpath = /tmp/x\n' >"$L/git/20-evil.gitconfig"
refuse "found: include.path"
printf '[core]\n\tsshCommand = ssh -i x\n' >"$L/git/20-evil.gitconfig"
refuse "found: core.sshcommand"
rm "$L/git/20-evil.gitconfig"
assert_eq "$(git -C "$repo" config user.email)" "personal@test.invalid" "no refused key ever reached git"
echo 'if then fi {' >"$L/zsh/rc.d/30-broken.zsh"
refuse "30-broken.zsh does not parse"
rm "$L/zsh/rc.d/30-broken.zsh"
echo 'alias x=y' >"$L/zsh/rc.d/a b.zsh"
refuse "a name of letters, digits"
rm "$L/zsh/rc.d/a b.zsh"
ln -s /etc/hostname "$L/zsh/rc.d/40-link.zsh"
refuse "must be a regular file, not a link"
rm "$L/zsh/rc.d/40-link.zsh"
# A world-writable file, or a directory reached through a link (here: another
# layer's), would let someone else's code into every shell.
chmod o+w "$L/zsh/rc.d/10-aliases.zsh"
refuse "writable by everyone"
chmod o-w "$L/zsh/rc.d/10-aliases.zsh"
other=$(t_tmpdir)/other
mkdir -p "$other/rc" && echo "alias other='echo other'" >"$other/rc/10-x.zsh"
os_dir=$L/zsh/rc.d/$_PLATFORM_OS # this system's directory: the one read
ln -s "$other/rc" "$os_dir-tmp" && rm -rf "$os_dir" && mv "$os_dir-tmp" "$os_dir"
refuse "not a link to one"
rm "$os_dir"
mv "$L/zsh" "$other/zsh" && ln -s "$other/zsh" "$L/zsh"
refuse "not a link to one"
rm "$L/zsh" && mv "$other/zsh" "$L/zsh"
# A git file ending inside a value (a trailing backslash, no final newline)
# must never leave git unable to read its configuration.
# shellcheck disable=SC1003  # a literal trailing backslash, on purpose
printf '[alias]\n\tzz = status \\' >"$L/git/05-edge.gitconfig"
inst >/dev/null 2>&1 || true
git -C "$repo" config user.email >/dev/null || fail "git cannot read its configuration after a git file ending in a backslash"
rm "$L/git/05-edge.gitconfig"
inst >/dev/null || fail "install failed after the refusals were removed"

# --- only YOUR layer, and only when enabled -------------------------------------------------
org=$(t_tmpdir)/org
mkdir -p "$org/zsh/rc.d"
echo "alias org='echo from-org'" >"$org/zsh/rc.d/10-org.zsh"
out=$(PROFILE_PATH=$org:$L inst) || fail "install failed with an organisation layer: $out"
assert_contains "$out" "zsh/rc.d ignored: only your own layer" "an earlier layer's shell code is ignored, with a warning"
assert_eq "$(zi 'alias org')" "" "the organisation's alias is not read"
git config -f "$L/profile.conf" shell.enabled false
out=$(inst) || fail "install failed with shell disabled: $out"
assert_contains "$out" "ignored: add [shell] enabled = true" "disabled: ignored, with how to enable"
assert_eq "$(grep -c '^source' "$HOME/.config/dotfiles/zsh/rc.zsh")" 0 "disabled: nothing is sourced"
assert_eq "$(git -C "$repo" config alias.st)" "" "disabled: no git aliases"

# --- the format: [shell] is schema 2 -------------------------------------------------------
git config -f "$L/profile.conf" shell.enabled true
git config -f "$L/profile.conf" profile.schema 1
refuse "[shell] needs [profile] schema = 2"
git config -f "$L/profile.conf" profile.schema 3
refuse "profile schema 3 needs a newer engine"
echo "shell-layers: ok"
