---
name: new-adr
description: Create the next Architecture Decision Record from the template and add it to the ADR index. Use when a change involves a decision that is not obvious from the code.
argument-hint: <title in the imperative>
disable-model-invocation: true
---
Create an ADR titled `$ARGUMENTS`:

1. Find the highest number in `docs/adr/` and use the next one, four digits: `docs/adr/NNNN-kebab-title.md`.
2. Copy the structure of `docs/adr/0000-template.md`: Status (Accepted, or Proposed while under discussion; add "amends NNNN" / "supersedes NNNN" when it changes an earlier decision), Date (today), Context, Decision, Consequences, Evidence.
3. Decision must be checkable against the code. Evidence names the tests or measurements that support it, with how to reproduce them — no claim without one.
4. Accepted ADRs are never rewritten. If this one changes an earlier decision, update only the earlier ADR's Status line to point here.
5. Add a row to the table in `docs/adr/README.md`.
6. Run `tests/run docs` (links and anchors) and `make lint-docs` if available.
