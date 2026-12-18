#!/usr/bin/env bash
# e2e-real-home.sh — the end-to-end test as a REAL user, with a real $HOME,
# umask 002 and a group-writable checkout: the conditions under which a
# symlinked ~/.ssh/config would be refused (ADR 0006, 0011). Run as root in a
# throwaway container (CI, make ci-local); never on a workstation.
set -euo pipefail
[[ $EUID == 0 && -f /.dockerenv || -n ${GITHUB_ACTIONS:-} ]] || {
  echo "e2e-real-home: only in a throwaway container (it creates a user)" >&2
  exit 1
}
src=$(cd "$(dirname -- "$0")/../.." && pwd)
id tester >/dev/null 2>&1 || useradd --create-home --shell /usr/bin/zsh tester
rm -rf /home/tester/dotfiles
cp -a "$src" /home/tester/dotfiles
chown -R tester:tester /home/tester/dotfiles
chmod -R g+w /home/tester/dotfiles
su tester -c 'umask 002 && cd ~/dotfiles && CI=true E2E_REAL_HOME=1 tests/run e2e'
