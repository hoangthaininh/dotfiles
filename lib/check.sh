# shellcheck shell=bash
# Output helpers for doctors: PASS / FAIL / WARN lines and a final result.
# A doctor sources this, runs its checks, then calls `check_result`, whose
# exit status is 0 when nothing FAILed (warnings do not fail).
#
# Machine-readable output (doctor --json, ADR 0028): with DOCTOR_JSONL set,
# every result is also appended to that file as one JSON object per line,
# tagged with DOCTOR_MODULE and the current section.

# shellcheck source=json.sh
source "${BASH_SOURCE[0]%/*}/json.sh"
_check_sec=''
_check_json() {
  [[ -n ${DOCTOR_JSONL:-} ]] || return 0
  local m=$2
  while [[ $m =~ $'\e'\[[0-9\;]*m ]]; do m=${m/"${BASH_REMATCH[0]}"/}; done
  printf '{"module":%s,"section":%s,"status":%s,"message":%s}\n' "$(json_str "${DOCTOR_MODULE:-}")" \
    "$(json_str "$_check_sec")" "$(json_str "$1")" "$(json_str "$m")" >>"$DOCTOR_JSONL"
}

if [[ -t 1 ]]; then
  G=$'\e[32m' R=$'\e[31m' Y=$'\e[33m' D=$'\e[2m' B=$'\e[1m' N=$'\e[0m'
else G='' R='' Y='' D='' B='' N=''; fi
nf=0 nw=0
pass() {
  printf '  %sPASS%s %s\n' "$G" "$N" "$*"
  _check_json pass "$*"
}
fail() {
  printf '  %sFAIL%s %s\n' "$R" "$N" "$*"
  nf=$((nf + 1))
  _check_json fail "$*"
}
warn() {
  printf '  %sWARN%s %s\n' "$Y" "$N" "$*"
  nw=$((nw + 1))
  _check_json warn "$*"
}
info() {
  printf '  %s····%s %s\n' "$D" "$N" "$*"
  _check_json info "$*"
}
sec() {
  printf '\n%s── %s%s\n' "$B" "$*" "$N"
  _check_sec=$*
  while [[ $_check_sec =~ $'\e'\[[0-9\;]*m ]]; do _check_sec=${_check_sec/"${BASH_REMATCH[0]}"/}; done
}
# ok <message> <command...> — PASS if the command succeeds, FAIL otherwise.
ok() {
  local m=$1
  shift
  if "$@" >/dev/null 2>&1; then pass "$m"; else fail "$m"; fi
}
check_result() {
  printf '\n%s── Result: %d FAIL, %d WARN%s\n' "$B" "$nf" "$nw" "$N"
  ((nf == 0))
}
