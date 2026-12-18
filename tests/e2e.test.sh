#!/usr/bin/env bash
# End-to-end: install every module into a fresh HOME, then the full doctor
# (drift + invariants + signed commits) must pass.
#
# Locally HOME is a temp dir and ssh is pointed at it with -F. That bypasses
# OpenSSH's permission check on ~/.ssh/config, so CI ALSO runs this test as a
# real user in a container (E2E_REAL_HOME=1, no -F) — see .github/workflows/ci.yml.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
t_install
out=$("$REPO/doctor" --no-systemd --sign 2>&1) || {
  printf '%s\n' "$out"
  fail "doctor failed"
}
# A clean install must not warn either: a false warning trains people to ignore
# warnings. Every module doctor prints its own result line; all must be clean.
results=$(grep -c 'Result:' <<<"$out")
clean=$(grep -c 'Result: 0 FAIL, 0 WARN' <<<"$out")
((results >= 3)) || fail "expected a result line per module doctor, got $results"
((clean == results)) || {
  printf '%s\n' "$out"
  fail "a module doctor reported FAIL or WARN on a clean install"
}

# With the real default config path, ssh itself must accept the file.
if [[ -n ${E2E_REAL_HOME:-} ]]; then
  ssh -G github.com >/dev/null || fail "ssh rejected ~/.ssh/config"
fi
