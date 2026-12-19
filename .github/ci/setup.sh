#!/usr/bin/env bash
# setup.sh — install what CI needs into a fresh ubuntu:26.04 (as root). The one
# list of packages for every CI job and for `make ci-local` (ADR 0034).
#   the modules' packages        from ./install --deps (never repeated here)
#   the tools the gates use      below
set -euo pipefail
cd "$(dirname -- "$0")/../.."
TOOLS=(bash ca-certificates curl git gnupg jq make openssh-client
  shellcheck shfmt ruby-mdl codespell kcov gitleaks)
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# shellcheck disable=SC2046  # one package per word
apt-get install -y -qq --no-install-recommends "${TOOLS[@]}" $(./install --deps) >/dev/null
git config --system --add safe.directory '*' # the checkout belongs to another uid
echo "setup: $(wc -w <<<"${TOOLS[*]} $(./install --deps)") packages installed"
