# 0044. A release number is never reused

- Status: Accepted (amends 0032)
- Date: 2026-12-19

## Context

`make release` signs a release commit and a tag locally. The acceptance test then runs before anything is published (ADR 0032, `tools/acceptance`). Until now, a candidate that failed was deleted by hand, and the fixed engine was released under the same number. Nobody outside had seen the first candidate, so this was safe. But one number could stand for two different builds, and nothing recorded that the first one had existed.

Claude Code's own releases show the other convention: a build takes its number when it is cut, and a build that is not shipped leaves a gap. Of `2.1.306`–`2.1.353`, six numbers were never published and two exist on npm without a release.

## Decision

- **A number given to a candidate is never given again.**
- `tools/release --abandon "<reason>"` drops the candidate at HEAD. Its tag and its release commit go, and the number goes into `.github/release-skipped`, with the date and the reason. That record is committed and signed.
- `make release` and `make publish` abandon the candidate themselves when the acceptance test fails.
- **The next release skips every recorded number.** `--to` refuses one.
- **A published release is never abandoned:** `--abandon` refuses a tag that origin has, or a release commit already on `origin/main`. A published release is fixed by the next one, as before.

## Consequences

- The published tags may have gaps. `.github/release-skipped` says why each one is there.
- A version number always means one build, including on the maintainer's machine.
- The record commit has to reach `main` (with the fix) before the next release, like any other commit.

## Evidence

`tests/release.test.sh` checks the following:

- a candidate abandoned with a reason: its tag goes, the record commit is signed, the number is recorded, and the changelog is back to Unreleased;
- the next release takes the following number and says it skipped one;
- abandoning needs a reason and a candidate at HEAD;
- `--to` refuses an abandoned number.
