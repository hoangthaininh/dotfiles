# 0031. A public engine, a private profile

- Status: Accepted (amends 0005, 0026); amended by 0033 (versions restart at 0.1.0)
- Date: 2026-12-18

## Context

ADR 0026 separated the engine from its data, but both still lived in one private repository: the engine could not be shared, cloning it on a new machine needed a token, and an organisation could not point its members at it. Making that repository public as it was would have published:

- its history, which still held a company host, a tailnet name and host entries removed long ago (30 matches);
- the owner's client relationships: client logins, an organisation name and directory names in the docs, the tests and the ADRs (11 engine files);
- the owner's own profile layer.

The tests also depended on that real profile: an engine test failed if the owner's data changed, and could not run anywhere the data was absent.

## Decision

- **Two repositories.** The **engine** is public, starting from a clean history at 2.0.0; the previous, private history stays with the profile. The **profile** — identities, hosts, key policy, agent preferences, `local.env.example` — is the owner's private repository, cloned into the engine's `profile/`, which the engine's `.gitignore` excludes. `PROFILE_PATH` is unchanged and still defaults to `profile`; without it, `./install` stops and says how to get one.
- **A fictional example profile** (`examples/profile/`: Alice, a personal identity and a client "Globex") is what the tests use (`PROFILE_PATH=examples/profile`) and what a new user copies to start their own. Engine tests no longer read anyone's real data.
- **Anonymised for publication:** every real client name, login, organisation and directory in the engine's docs, tests and ADRs was replaced by the fictional ones. The decisions recorded in earlier ADRs are unchanged; only their examples were.
- **Proof that nothing leaks:** where a profile is cloned, the privacy test takes its logins, organisations, names and distinctive directory names and fails if any appears in a file of the engine. The engine's own GitHub owner is allowed: it is public by definition (repository URL, licence). gitleaks scans every commit in CI.
- The engine is released under the MIT licence; vulnerabilities are reported privately ([SECURITY.md](../../SECURITY.md)).

## Consequences

- A new machine clones the engine without a token; only the private profile needs a login.
- The engine's tests run anywhere, including CI, without private data.
- Changing an identity is a commit to the profile repository, not to the engine; both are versioned separately.
- The engine's tags start at v2.0.0; 0.1.0 and 1.0.0 stay in the private history, and the changelog keeps their notes.

## Evidence

`tests/privacy.test.sh`: none of the profile's values appears in the engine; a temporary file containing one of them makes it fail. The whole suite passes with `PROFILE_PATH=examples/profile` and without a `profile/` directory (CI). Before publication: the file tree, a gitleaks scan of the new history and the privacy test were reviewed.
