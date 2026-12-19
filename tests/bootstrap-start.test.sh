#!/usr/bin/env bash
# The bootstrap's start on macOS (_bash5, ADR 0043), the paths a CI runner
# never takes because it has Homebrew already: run here with fakes of uname,
# sw_vers, xcode-select and curl, which log every call. What it must never do:
# install anything before the options are known to be valid, loop when the
# download fails, ignore --no-sudo.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

if [[ -e /opt/homebrew/bin/brew ]]; then
  echo "bootstrap-start: skipped (Homebrew is installed here; tests/bootstrap-macos.test.sh runs instead)"
  exit 0
fi
t_home
fk=$(t_tmpdir)
log=$T_ROOT/calls
cat >"$fk/uname" <<'EOF'
#!/bin/sh
case "$1" in -m) echo "${FAKE_ARCH:-arm64}" ;; *) echo Darwin ;; esac
EOF
cat >"$fk/sw_vers" <<'EOF'
#!/bin/sh
echo "${FAKE_MACOS:-15.2}"
EOF
cat >"$fk/xcode-select" <<EOF
#!/bin/sh
echo "xcode-select \$*" >>"$log"
[ "\$1" = -p ] && [ -n "\${FAKE_NO_CLT:-}" ] && exit 2
exit 0
EOF
cat >"$fk/curl" <<EOF
#!/bin/sh
echo "curl \$*" >>"$log"
[ -n "\${FAKE_CURL_FAIL:-}" ] && exit 6
echo 'echo "fake Homebrew installer: installs nothing"'
EOF
chmod +x "$fk"/*
# The three functions, alone (they are self-contained by design).
fns=$(t_tmpdir)/fns.sh
for f in usage _macos_gate _bash5; do sed -n "/^$f() {/,/^}/p" "$REPO/bootstrap"; done >"$fns"
start() { # start <args…> — _bash5 under the fakes; output and status
  : >"$log"
  PATH="$fk:$PATH" bash -c 'source "$1"; shift; _bash5 "$@"' _ "$fns" "$@" 2>&1
}
calls() { cat "$log"; }
export DOTFILES_EXPERIMENTAL_MACOS=1

# --- nothing changes before the options are valid ---------------------------------------
out=$(start --help) || fail "--help failed: $out"
assert_contains "$out" "bash <(curl -fsSL" "--help prints the help under bash 3.2's path"
assert_eq "$(calls)" "" "--help: nothing installed, nothing called"
out=$(start --dryrun --yes) && fail "a typo was accepted"
assert_contains "$out" "unknown option: --dryrun" "a typo is refused"
assert_eq "$(calls)" "" "a typo: nothing installed"
out=$(start --profile) && fail "--profile without a value was accepted"
assert_contains "$out" "--profile needs a value" "a missing value is refused"
out=$(DOTFILES_EXPERIMENTAL_MACOS='' start --yes --profile example) && fail "ran without the opt-in"
assert_contains "$out" "macOS support is experimental" "no opt-in: refused"
assert_eq "$(calls)" "" "no opt-in: nothing called"

# --- the supported Mac only -----------------------------------------------------------------
out=$(FAKE_MACOS=14.6 start --yes --profile example) && fail "macOS 14 was accepted"
assert_contains "$out" "macOS 15 or later on Apple silicon is needed; this is macOS 14.6" "macOS 14: refused"
out=$(FAKE_ARCH=x86_64 start --yes --profile example) && fail "an Intel Mac was accepted"
assert_contains "$out" "on x86_64" "Intel: refused"
out=$(FAKE_NO_CLT=1 start --yes --profile example) && fail "went on without the command line tools"
assert_contains "$out" "install the Xcode command line tools in the window that opened" "no CLT: asked for, then stop"
assert_contains "$(calls)" "xcode-select --install" "no CLT: the installer dialog was opened"

# --- Homebrew: --dry-run, --no-sudo, a failed download, a failed install --------------------
out=$(start --dry-run --yes --profile example) || fail "dry run failed: $out"
assert_contains "$out" "would install: Homebrew" "dry run: says what it would install"
[[ $(calls) != *curl* ]] || fail "dry run downloaded Homebrew's installer"
out=$(start --no-sudo --yes --profile example) && fail "--no-sudo installed Homebrew"
assert_contains "$out" "--no-sudo: install Homebrew (https://brew.sh) and bash yourself first" "--no-sudo: refused"
[[ $(calls) != *curl* ]] || fail "--no-sudo downloaded Homebrew's installer"
out=$(FAKE_CURL_FAIL=1 start --yes --profile example) && fail "a failed download went on"
assert_contains "$out" "could not download Homebrew's installer" "a failed download stops (no loop)"
out=$(start --yes --profile example) && fail "went on although Homebrew did not install"
assert_contains "$out" "Homebrew did not install (/opt/homebrew/bin/brew is missing)" "an installer that installs nothing stops"

# --- a restarted copy that is still not bash 5 never loops ----------------------------------
out=$(BOOTSTRAP_RESTARTED=/tmp/x start --yes --profile example) && fail "a restart under the old bash went on"
assert_contains "$out" "restarted, still under bash" "the restart guard"
assert_eq "$(calls)" "" "the restart guard: nothing called"
echo "bootstrap-start: ok"
