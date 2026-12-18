# 0015. Node version per directory, without loading nvm

- Status: Accepted
- Date: 2026-12-17

## Context

Sourcing `nvm.sh` took 140 ms of a 200 ms startup. A common fix, lazy-loading nvm *and* node behind wrapper functions, breaks everything that runs `node` without the shell: git hooks (husky), `#!/usr/bin/env node` scripts, IDEs. Projects for different clients pin different versions in `.nvmrc`, and switching by hand is easy to forget.

## Decision

- The active Node is a function of the current directory: the nearest `.nvmrc` or `.node-version` upward, else nvm's `default` alias.
- It is resolved in zsh, without nvm code:
  - aliases are followed through `$NVM_DIR/alias/*` files, at most 5 hops, never through `..`;
  - a full version matches exactly;
  - `N` or `N.M` matches the highest installed `vN.*` or `vN.M.*`, compared numerically;
  - `node` and `stable` match the highest installed version.
- The resolved `bin` directory replaces any nvm `bin` directory on `PATH`, at startup and in a `chpwd` hook. An inherited `PATH` (tmux, IDE) is therefore corrected too.
- A version that is not installed is reported once per file and falls back to the default.
- The `nvm` function loads `nvm.sh --no-use` on first call.
- Rejected:
  - lazy wrappers for `node`/`npm`/`npx` — invisible to non-shell callers;
  - fnm or mise — not packaged by Ubuntu. A future `node` module may still adopt one.

## Consequences

- `node` is on `PATH` in every interactive shell, from the first prompt, at no measurable cost.
- A manual `nvm use` lasts until the next `cd`.
- Version files with ranges (`>=20`) are not understood; they fall back to the default with a message.

## Evidence

`tests/zsh.test.sh`, with a fake `$NVM_DIR` (5 versions, an `lts/*` chain, a `22` spec next to `v22.9.3` and `v22.12.0`, a commented `.node-version`, a missing version):

- every directory resolves as specified;
- `PATH` holds exactly one nvm entry;
- `nvm.sh` is not sourced until `nvm` is called;
- an inherited Node is replaced.
