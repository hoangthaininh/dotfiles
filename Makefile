# Quality gates. `make check` must pass before every commit (CI runs the same).
SHELL := bash
.SHELLFLAGS := -euo pipefail -c
.DEFAULT_GOAL := help

SHFMT_FLAGS := -i 2 -ci -bn

.PHONY: help check check-fast lint lint-docs lint-workflows fmt test test-fast coverage hooks refresh-hostkeys release publish ci-local ci-lint ci-test ci-mutation ci-e2e ci-secrets

help: ## Show targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-18s %s\n", $$1, $$2}'

check: lint lint-docs test ## Lint (code, docs) + all tests (the merge gate)

check-fast: lint lint-docs test-fast ## Lint + every test but the slow ones (the pre-push loop)

# Bash: shellcheck + shfmt. Zsh (*.zsh): neither supports it; `zsh -n` parses them.
BASH_FILES = shfmt -f . | grep -v -e '^\.git/' -e '^profile/' -e '\.zsh$$' | sort # profile/: your profile, its own repository
ZSH_FILES = find . \( -name '*.zsh' -o -path './zsh/config/completions/_*' \) -not -path './.git/*' -not -path './profile/*' | sort

lint: ## shellcheck + shfmt (bash), zsh -n (zsh); fails if a tool is missing
	@command -v shellcheck >/dev/null || { echo "shellcheck missing: sudo apt install -y shellcheck"; exit 1; }
	@command -v shfmt >/dev/null || { echo "shfmt missing: sudo apt install -y shfmt"; exit 1; }
	@command -v zsh >/dev/null || { echo "zsh missing: sudo apt install -y zsh"; exit 1; }
	@files=$$($(BASH_FILES)); zfiles=$$($(ZSH_FILES)); \
	  shellcheck $$files && shfmt -d $(SHFMT_FLAGS) $$files \
	  && for f in $$zfiles; do zsh -n "$$f" || exit 1; done \
	  && { ! git grep -nE '(^|[^|])\|[[:space:]]*(command[[:space:]]+)?grep([[:space:]]+-[a-zA-Z]+)*[[:space:]]+(-[a-zA-Z]*q|--quiet|--silent)' -- $$files ':!tests/interactive.test.sh' \
	    || { echo "lint: a pipe into grep -q: under pipefail its result is random (SC2337) — use grep -q … < <(cmd)"; exit 1; }; } \
	  && echo "lint: ok ($$(wc -w <<<"$$files") bash, $$(wc -w <<<"$$zfiles") zsh files)"
	@# Executables under set -e (not tests): a function called in if/||/&& runs with
	@# set -e off — every such call must be deliberate and commented. (Sourced
	@# module files cannot be checked this way: shellcheck cannot see that install
	@# runs them under set -e; install's inherit_errexit covers $$( ) for them.)
	@shellcheck -o check-set-e-suppressed install restore $$(git ls-files 'bin/*' 'tmux/bin/*' identity/doctor secrets/age-env | while read -r f; do grep -lq 'set -e' "$$f" && echo "$$f"; done)
	@# A script without the executable bit in git is silently skipped (hooks) or fails on a fresh clone.
	@# git records the working tree's bit on `git add`; CI checks out the committed one.
	@bad=$$(git ls-files --cached --others --exclude-standard 2>/dev/null \
	  | while read -r f; do if [[ -f $$f && ! -x $$f && $$(head -c2 "$$f") == '#!' ]]; then echo "$$f"; fi; done); \
	  [[ -z $$bad ]] || { echo "lint: scripts without the executable bit (chmod +x):"; echo "$$bad"; exit 1; }
	@# A tracked symlink must be relative and stay inside the repo: an absolute one
	@# is machine state (a test once committed a link into /tmp).
	@bad=$$(git ls-files -s 2>/dev/null | awk '$$1 == 120000 {print $$4}' \
	  | while read -r f; do t=$$(readlink "$$f"); r=$$(realpath -m "$$(dirname "$$f")/$$t"); \
	    if [[ $$t == /* || $$r != "$$PWD"/* ]]; then echo "$$f -> $$t"; fi; done); \
	  [[ -z $$bad ]] || { echo "lint: symlinks must be relative and point inside the repo:"; echo "$$bad"; exit 1; }

# Docs: markdownlint (style in .mdl-style.rb) and codespell. Required in CI;
# .claude/ holds agent definitions (YAML frontmatter), checked by tests/agents.test.sh.
# skipped with a note locally while the tools are not installed.
lint-docs: ## markdownlint + codespell over the docs (required in CI)
	@missing=; for t in mdl codespell; do command -v $$t >/dev/null || missing+=" $$t"; done; \
	  if [[ -n $$missing ]]; then \
	    if [[ -n $${CI:-} ]]; then echo "lint-docs:$$missing missing"; exit 1; fi; \
	    echo "lint-docs: skipped,$$missing not installed (sudo apt install -y ruby-mdl codespell)"; exit 0; \
	  fi; \
	  git ls-files '*.md' ':!:.claude/**' | xargs mdl && git ls-files | xargs codespell \
	  && echo "lint-docs: ok ($$(git ls-files '*.md' ':!:.claude/**' | wc -l) markdown files)"

# GitHub Actions workflows: actionlint (with shellcheck on every run: block) and
# zizmor (security: injection, permissions, credentials). Pinned by digest;
# they run in docker, so CI requires them and a machine without docker skips.
ACTIONLINT := rhysd/actionlint@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667
ZIZMOR := ghcr.io/zizmorcore/zizmor@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516
lint-workflows: ## actionlint + zizmor over .github/workflows (docker; required in CI)
	@if ! command -v docker >/dev/null; then \
	  if [[ -n $${CI:-} ]]; then echo "lint-workflows: docker missing"; exit 1; fi; \
	  echo "lint-workflows: skipped, docker not installed"; exit 0; \
	fi; \
	docker run --rm -v "$$PWD":/repo:ro -w /repo $(ACTIONLINT) -no-color \
	  && docker run --rm -v "$$PWD":/repo:ro -w /repo $(ZIZMOR) --offline --persona=regular .github/workflows \
	  && echo "lint-workflows: ok"

fmt: ## Rewrite bash files with shfmt
	@shfmt -w $(SHFMT_FLAGS) $$($(BASH_FILES))

test: ## Run every test, in parallel (tests/run; TEST_JOBS=1 for one at a time)
	@tests/run

test-fast: ## Run every test but the slow ones (tests/run --fast)
	@tests/run --fast

reference: ## Regenerate docs/reference.md from the sources (tests/reference.test.sh checks it)
	@tools/gen-reference >docs/reference.md && echo "reference: docs/reference.md"

coverage: ## Line coverage of the engine (kcov), with a floor that only goes up
	@tests/coverage

acceptance: ## Set the current commit up as the README says (piped bootstrap, embedded keys), before releasing it
	@tools/acceptance --head

release: ## Prepare a release locally (signed commit + tag), then set it up as the README says; a failed candidate is abandoned
	@tools/release
	@tools/acceptance || { tools/release --abandon "acceptance failed"; exit 1; }

publish: ## Re-run the acceptance test on the release tag, then push it; a failed candidate is abandoned
	@tools/acceptance || { tools/release --abandon "acceptance failed before publishing"; exit 1; }
	@tools/release --publish

# --- CI ----------------------------------------------------------------------------------
# Each CI job runs one of these targets (.github/workflows/ci.yml); make ci-local
# runs them all in the same ubuntu:26.04 container. One definition, two places.
ci-macos: ## Every test on macOS (experimental, ADR 0043): ci-macos-test + ci-macos-mutation in one run
	@DOTFILES_EXPERIMENTAL_MACOS=1 tests/run

ci-macos-test: ## CI job on macOS: every test but mutation (lint runs on Linux, pinned)
	@DOTFILES_EXPERIMENTAL_MACOS=1 tests/run --fast

ci-macos-mutation: ## CI job on macOS: the mutation test (MUTATION_SHARD=k/n: one shard)
	@DOTFILES_EXPERIMENTAL_MACOS=1 tests/run mutation

ci-lint: ## CI job: shell + docs lint
	@$(MAKE) -s lint && CI=true $(MAKE) -s lint-docs

ci-test: ## CI job: every test but mutation, under kcov (tests and coverage in one run)
	@tests/coverage --fast

ci-mutation: ## CI job: the mutation test
	@tests/run mutation

ci-e2e: ## CI job: end to end as a real user, and the bootstrap with real sudo (throwaway container only)
	@.github/ci/e2e-real-home.sh && .github/ci/bootstrap-real.sh

ci-secrets: ## CI job: gitleaks over every commit
	@gitleaks detect --source . --redact --no-banner

ci-local: ## Run the CI jobs locally in ubuntu:26.04 (docker): tools/ci-local [job...]
	@tools/ci-local

hooks: ## Enable the repo's git hooks (pre-commit: privacy, doc links, lint)
	git config core.hooksPath .githooks
	@echo "hooks: enabled (.githooks)"

refresh-hostkeys: ## Re-pin GitHub/GitLab host keys; review the diff before committing
	@for t in curl jq; do command -v $$t >/dev/null || { echo "$$t missing: sudo apt install -y curl jq"; exit 1; }; done
	ssh/refresh-hostkeys
	@git --no-pager diff --stat -- ssh/known_hosts.pinned || true
