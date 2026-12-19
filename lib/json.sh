# shellcheck shell=bash
# JSON output helpers (doctor --json, ADR 0028). Pure bash: no jq dependency.

# rfc3339_now — the local time as RFC 3339, 2026-12-18T10:00:00+07:00: date's
# %z (+0700, the same on GNU and BSD) with the colon RFC 3339 requires.
rfc3339_now() {
  local t
  t=$(date +%Y-%m-%dT%H:%M:%S%z)
  printf '%s:%s\n' "${t%??}" "${t: -2}"
}

# json_str <text> — <text> as a JSON string literal (quotes included).
json_str() {
  local s=$1 out='' c i
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\t'/\\t}
  s=${s//$'\r'/\\r}
  # Any other control character: \u00XX. (ANSI colour codes never reach here.)
  if [[ $s == *[[:cntrl:]]* ]]; then
    for ((i = 0; i < ${#s}; i++)); do
      c=${s:i:1}
      if [[ $c == [[:cntrl:]] ]]; then printf -v c '\\u%04x' "'$c"; fi
      out+=$c
    done
    s=$out
  fi
  printf '"%s"' "$s"
}
