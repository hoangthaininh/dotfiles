#!/usr/bin/env bash
# doctor --json (ADR 0028): stdout is exactly one JSON report whose verdict
# matches the exit status; checks carry their module; drift is itemised.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"
command -v jq >/dev/null || {
  echo "doctor-json: jq not installed — JSON validation skipped"
  exit 0
}
# q <file> <jq filter> — evaluate against the report (jq fails on invalid JSON).
q() { jq -cr "$2" "$1"; }

t_home
t_install >/dev/null 2>&1 || fail "install failed"
j=$T_ROOT/report.json
"$REPO/doctor" --no-systemd --json >"$j" 2>"$T_ROOT/human" || {
  cat "$T_ROOT/human"
  fail "doctor --json failed on a clean install"
}
assert_eq "$(q "$j" '[.schema, .ok, .exit, .summary.fail, .summary.drift]')" '[1,true,0,0,0]' "clean report"
assert_eq "$(q "$j" '.time | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{2}:[0-9]{2}$")')" true "the time is RFC 3339 (docs/healthcheck.md)"
assert_eq "$(q "$j" '.version | test("^(v[0-9]+[.][0-9]+[.][0-9]+.*|unknown)$")')" true "the report names the engine version"
assert_eq "$(q "$j" '[.checks[].module] | unique == (["git","identity","zsh","starship","tmux","secrets","agents","healthcheck"] | sort)')" true "every module doctor reports"
assert_eq "$(q "$j" 'all(.checks[]; (.status | IN("pass","fail","warn","info")) and .section != "" and (.message | contains("\u001b") | not))')" true "checks are well-formed, without colour codes"
assert_eq "$(q "$j" '.summary.pass == ([.checks[] | select(.status == "pass")] | length)')" true "summary counts the checks"
grep -q 'PASS' "$T_ROOT/human" || fail "the human report did not go to stderr"

# A hand edit and a failing invariant: ok false, exit 1, both itemised.
echo "# hand edit" >>"$HOME/.ssh/config"
chmod 644 "$HOME/.ssh/config"
"$REPO/doctor" --no-systemd --json >"$j" 2>/dev/null && fail "doctor --json passed with drift and a FAIL"
assert_eq "$(q "$j" '[.ok, .exit]')" '[false,1]' "failing verdict"
assert_eq "$(q "$j" 'any(.drift[]; .item | endswith("/.ssh/config"))')" true "the drifted file is itemised"
assert_eq "$(q "$j" 'any(.checks[]; .status == "fail" and .module == "identity" and (.message | contains("ssh/config")))')" true "the failed check is itemised"
echo "doctor-json: ok"
