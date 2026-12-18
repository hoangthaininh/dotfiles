# 0028. A machine-readable doctor report

- Status: Accepted (amends 0022)
- Date: 2026-12-18

## Context

The doctor's report is written for a person. A team or a company that wants to know whether *its machines* are healthy has to scrape coloured text, whose wording changes with every improvement. The monthly health check already totalled `Result:` lines by pattern matching for the same reason.

## Decision

- `./doctor --json` prints exactly one JSON document on stdout; the human report moves to stderr. The exit status is unchanged and documented: 0 nothing failed (warnings allowed), 1 a check failed or something drifted.
- Every `pass`/`fail`/`warn`/`info` of every module doctor (through `lib/check.sh`) becomes a check `{module, section, status, message}`, without colour codes; `./install --check` itemises drift as `{kind, item}`. The report adds the time, host, repository commit and dirtiness, a summary and the verdict.
- Schema 1: fields may be added; none is removed or changes meaning without a new `schema` number.
- Pure bash (`lib/json.sh`): no new dependency.
- The health check keeps the last report as `last.json`. dotfiles never sends it anywhere: collecting it is the fleet tool's job, under its own trust and transport.

## Consequences

- Fleet tools read one file with a stable shape instead of parsing prose.
- `lib/check.sh` writes a line per result while `DOCTOR_JSONL` is set; doctors must keep reporting through its functions (they already do).

## Evidence

`tests/doctor-json.test.sh` (with `jq`, as in CI): a clean install gives `ok: true`, exit 0, a check from every module doctor, well-formed checks without colour codes and a summary that matches them; a hand edit plus a broken mode gives `ok: false`, exit 1, the drifted file and the failed check itemised. `tests/healthcheck.test.sh`: the report is kept as `last.json` and the human report still reaches the log.
