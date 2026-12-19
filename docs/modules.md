# Writing a module

A module is a directory with a `module.sh`. `./install` runs each selected module in its own subshell, after loading `lib/` and `~/.config/dotfiles/local.env`.

## Contract

```bash
# <name>/module.sh
# shellcheck shell=bash

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="One line: what this module manages"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(apt-package ...)   # documented, never installed by ./install (no sudo)
# shellcheck disable=SC2034  # read by ./install --deps
MODULE_DEPS_DESKTOP=(...)       # optional: packages only a graphical session uses (ADR 0038);
                                # the module must still work without them
# shellcheck disable=SC2034  # read by ./install --deps on macOS
MODULE_DEPS_BREW=(...)          # Homebrew's names for macOS (ADR 0043); () when macOS has them

module_install() {              # required
  ...
}

module_doctor() {               # optional: invariant checks; exit != 0 on failure
  ...
}
```

A `module_doctor` sources `lib/check.sh` for `pass`/`fail`/`warn` and ends with `check_result`.

Then add the module to `DEFAULT_MODULES` in `lib/modules.sh` (order matters when one module writes into a directory another owns) and to the module table in `README.md`.

## Rules

1. **Touch `$HOME` only through `lib/fs.sh`.** `ensure_dir`, `link`, `put_file`, `put_file_if_missing`, `put_block` (a managed block in a file the user and installers also write, ADR 0014), `remove_file` honour `--dry-run`/`--check`, record changes, back up what they replace and refuse paths outside `$HOME`. A direct `cp`/`ln`/`rm` on `$HOME` breaks drift detection and idempotency.
2. **Symlink static files; render anything that needs local data or a strict mode.** `link` for files you edit in the repo; `render_to` (templates with `{{ NAME }}`) or `put_file` for generated files. Never symlink a file whose consumer checks permissions (ADR 0006).
3. **Machine-local values come from `local.env`.** Reference them as `{{ NAME }}` in a template or call `require_var NAME`. Document every new name in `local.env.example` (the engine's, or the profile layer's for data such as hosts), with a one-line comment above it (used as the prompt).
4. **Machine-specific features are opt-in.** Gate them on a `local.env` list (like `SSH_HOSTS`): unknown names fail, disabled items need no variables, and disabling removes what was generated (ADR 0012).
5. **Fail closed.** Validate inputs before writing anything; `die` with an actionable message instead of guessing.
6. **Never use `sudo`.** System packages go in `MODULE_DEPS` and the docs.
7. **Respect `NO_SYSTEMD`.** Anything that changes `systemd --user` state must be skipped when `NO_SYSTEMD=1` (tests, CI, containers) and must print how to undo it.
8. **Never call module functions in a conditional context** (`if`, `||`, `&&`): bash disables `errexit` there, and failures would pass silently.

## Tests a module must add

| Test | Where |
|---|---|
| Install + doctor in a fresh `$HOME` | extend `tests/e2e.test.sh` |
| Second run changes nothing | covered by `tests/idempotency.test.sh` once the module is in `DEFAULT_MODULES` |
| One mutant per invariant the doctor claims to check, with the failure text that must kill it | add a line `name\|file\|expected reason\|sed expression` to `tests/mutation.test.sh` |
| New `local.env` names in the test `local.env` | `t_home` in `tests/helpers.sh` |

A module is done when `make check` passes and the docs, `local.env.example` and an ADR (for any non-obvious decision) are in the same commit.
