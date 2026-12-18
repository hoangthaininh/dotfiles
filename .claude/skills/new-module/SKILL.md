---
name: new-module
description: Scaffold a new dotfiles module (module.sh, tests, mutants, docs) the way this repository requires. Use when adding configuration for a new tool.
argument-hint: <module-name> <one-line description>
disable-model-invocation: true
---
Add a module named `$ARGUMENTS` following `docs/modules.md` exactly. Steps:

1. Check the name with the slug rule in `lib/validate.sh` and that `<name>/` does not exist.
2. Create `<name>/module.sh` with the contract: `# shellcheck shell=bash`, `MODULE_DESC`, `MODULE_DEPS` (apt packages; a package only a graphical session uses goes in `MODULE_DEPS_DESKTOP`; never installed by the script), `module_install` writing to `$HOME` only through `lib/fs.sh`, and `module_doctor` (source `lib/check.sh`, `sec`, checks, `check_result`) if the module has invariants.
3. Static files are linked; anything with machine data or a strict mode is rendered (`render_to`). Machine values come from `local.env` (`require_var`) and are documented in `local.env.example` with a comment line above each.
4. Add the module to `DEFAULT_MODULES` in `lib/modules.sh` (order matters when a module writes into a directory another owns) and to the module table in `README.md`.
5. Tests: extend `tests/e2e.test.sh` (install + clean doctor in a fresh `$HOME`), add a `tests/<name>.test.sh` for behaviour, and one mutant per doctor invariant in `tests/mutation.test.sh` (`name|file|expected reason|sed expression`).
6. Docs: a guide in `docs/` if the module has user-facing behaviour, an ADR for every non-obvious decision (`/new-adr`), a line under *Unreleased* in `CHANGELOG.md`.
7. Run `make check`. Show the user the result; do not run `./install` on their machine.
