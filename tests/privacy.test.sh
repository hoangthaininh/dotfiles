#!/usr/bin/env bash
# No personal data or secrets in files the repo would commit (ADR 0005).
# Machine-local values belong in ~/.config/dotfiles/local.env.
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo"

if git rev-parse --git-dir >/dev/null 2>&1; then
  mapfile -t files < <(git ls-files --cached --others --exclude-standard)
else
  mapfile -t files < <(find . -type f -not -path './.git/*' | sed 's|^\./||')
fi

bad=0
report() {
  printf 'privacy: %s\n' "$*" >&2
  bad=1
}

for f in "${files[@]}"; do
  case $f in local.env | */local.env | *.local) report "$f: machine-local file must not be committed" ;; *) ;; esac
done

# E-mail addresses: only reserved/placeholder domains; "git@host" only as an SSH URL.
email_re='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
allow_re='^([^@]+@([a-z0-9.-]+\.)?(example|invalid|test)$|[^@]+@example\.(com|org|net)$|[^@]+@users\.noreply\.github\.com$)'
while IFS= read -r hit; do
  addr=${hit#*:*:}
  grep -qiE "$allow_re" <<<"$addr" || report "e-mail address in ${hit%%:*}: $addr"
done < <(grep -anoE "$email_re" "${files[@]}" 2>/dev/null | sed -E 's/^([^:]+):([0-9]+):/\1:\2:/' \
  | grep -vE ':git@[A-Za-z0-9.-]+$' || true)
# "git@host" is an SSH login, not an address — as git@host:org/repo, or after `ssh`.
while IFS=: read -r file ln addr; do
  line=$(sed -n "${ln}p" "$file")
  # git@host:path (SCP-style URL) or an ssh destination on an ssh command line
  [[ $line =~ ${addr//./\\.}[A-Za-z0-9.-]*: || $line =~ (^|[^a-z])ssh[[:space:]] ]] || grep -qiE "$allow_re" <<<"$addr" \
    || report "e-mail address in $file:$ln: $addr"
done < <(grep -anoE 'git@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "${files[@]}" 2>/dev/null || true)

# Tailnet names (Tailscale MagicDNS) — only the placeholder is allowed.
while IFS= read -r hit; do
  [[ $hit == *tailnet-name.ts.net* ]] || report "tailnet hostname: $hit"
done < <(grep -anoE '[A-Za-z0-9-]+\.ts\.net' "${files[@]}" 2>/dev/null)

# Private key material.
if grep -lE -- '-----BEGIN [A-Z ]*PRIVATE KEY-----' "${files[@]}" 2>/dev/null; then
  report "private key material committed"
fi

# Nothing from the user's own profile layer may appear in the engine (ADR 0031):
# its GitHub logins, organisations, names, and the distinctive parts of its
# directories. Runs where a profile is cloned into profile/ (not in CI).
if [[ -d $repo/profile/identity ]]; then
  common=' workspace personal clients client work code src shared projects home users '
  # The engine's own GitHub owner is public by definition (it is in the
  # repository URL, the licence and the bootstrap URL): allowed.
  owner=$(git -C "$repo" config --get remote.origin.url 2>/dev/null | sed -E 's#^(git@github\.com:|https://github\.com/)([^/]+)/.*#\2#')
  mapfile -t needles < <(
    for f in "$repo"/profile/identity/*.conf; do
      git config -f "$f" --get-all identity.github
      git config -f "$f" --get-all identity.org
      git config -f "$f" --get-all identity.name
      git config -f "$f" --get-all identity.dir | tr '/' '\n'
    done 2>/dev/null | sed 's/^~$//' | awk 'length($0) >= 4' | sort -u
  )
  for n in "${needles[@]}"; do
    [[ $common == *" ${n,,} "* || $n == "${owner:-}" ]] && continue
    hits=$(grep -ilF -- "$n" "${files[@]}" 2>/dev/null || true)
    [[ -z $hits ]] || report "profile data '$n' appears in the engine: $(tr '\n' ' ' <<<"$hits")"
  done
  echo "privacy: none of ${#needles[@]} profile values appears in the engine"
fi

((bad == 0)) || exit 1
echo "privacy: ${#files[@]} files clean"
