#!/usr/bin/env bash
# setup-macos.sh — packages for the macOS CI job (ADR 0043, 0046), from Homebrew.
# GNU coreutils are NOT installed: the job must run on macOS's own BSD tools,
# which is what a Mac has. bash comes from Homebrew (macOS ships 3.2), and so
# does GNU make (gmake: macOS ships make 3.81). No linters: lint is the same
# everywhere and runs on Linux, with the distribution's fixed versions.
set -euo pipefail
brew install --quiet bash make jq gnupg >/dev/null
# What a Mac gets from ./install --deps (Homebrew's names), so the tests run on
# the machine the README describes; kcov is Linux's (coverage runs there).
# shellcheck disable=SC2046  # one package name per word
DOTFILES_EXPERIMENTAL_MACOS=1 brew install --quiet $(DOTFILES_EXPERIMENTAL_MACOS=1 /opt/homebrew/bin/bash ./install --deps) >/dev/null
echo "setup-macos: $(bash --version | head -1); $(gmake --version | head -1); $(sw_vers -productName) $(sw_vers -productVersion) $(uname -m)"
