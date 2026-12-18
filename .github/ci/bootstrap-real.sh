#!/usr/bin/env bash
# bootstrap-real.sh — the bootstrap as a new user would run it: a normal user
# with sudo, real apt packages, a release verified against its signer
# (ADR 0037). Run as root in a throwaway container (CI, make ci-local); never
# on a workstation.
set -euo pipefail
[[ $EUID == 0 && -f /.dockerenv || -n ${GITHUB_ACTIONS:-} ]] || {
  echo "bootstrap-real: only in a throwaway container (it creates a user and installs packages)" >&2
  exit 1
}
src=$(cd "$(dirname -- "$0")/../.." && pwd)
apt-get install -y -qq --no-install-recommends sudo >/dev/null
id newuser >/dev/null 2>&1 || useradd --create-home --shell /bin/bash newuser
echo 'newuser ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/newuser

# The engine as published: this tree, a release tag signed by a throwaway key
# that the test declares as the release signer.
rel=/srv/engine
rm -rf "$rel" && mkdir -p "$rel"
git -C "$src" ls-files -z --cached --others --exclude-standard | (cd "$src" && xargs -0 cp --parents -a -t "$rel")
ssh-keygen -q -t ed25519 -N '' -C t -f /srv/release-key
echo "rel@test.invalid namespaces=\"git\" $(cut -d' ' -f1,2 /srv/release-key.pub)" >/srv/signers
g() { git -C "$rel" -c user.name=R -c user.email=rel@test.invalid -c gpg.format=ssh -c user.signingkey=/srv/release-key.pub "$@"; }
g init -q -b main && g add -A && g -c commit.gpgsign=true commit -q -m release && g -c tag.gpgsign=true tag -a v9.9.9 -m v9.9.9
chmod -R a+rX /srv

# shellcheck disable=SC2016  # the script runs as newuser: its $ and ~ are expanded there
su newuser -c 'set -e
  export BOOTSTRAP_REPO=/srv/engine BOOTSTRAP_ALLOWED_SIGNERS=/srv/signers NO_SYSTEMD=1
  mkdir -p ~/.ssh && chmod 700 ~/.ssh
  # Keys as the policy wants them: with a passphrase, unlocked in an agent.
  eval "$(ssh-agent -s)" >/dev/null
  trap "kill \$SSH_AGENT_PID 2>/dev/null" EXIT
  printf "#!/bin/sh\necho test-pass\n" >~/.askpass && chmod +x ~/.askpass
  for k in personal globex; do
    ssh-keygen -q -t ed25519 -a 16 -N test-pass -C t -f ~/.ssh/id_ed25519_$k
    SSH_ASKPASS=~/.askpass SSH_ASKPASS_REQUIRE=force DISPLAY=:0 ssh-add -q ~/.ssh/id_ed25519_$k </dev/null
  done
  mkdir -p ~/.config/dotfiles && (umask 077 && printf "EMAIL_PERSONAL=p@test.invalid\nEMAIL_GLOBEX=g@test.invalid\n" >~/.config/dotfiles/local.env)
  bash <(cat /srv/engine/bootstrap) --yes --profile example --dir ~/engine # as documented: bash <(curl …)
  test "$(git -C ~/engine describe --tags)" = v9.9.9
  command -v zsh starship fzf >/dev/null
  test -f ~/.ssh/config
  ~/engine/doctor || { echo "bootstrap-real: the doctor failed after the bootstrap"; exit 1; }
  echo "bootstrap-real: ok — packages installed with sudo, release verified, doctor clean"'
