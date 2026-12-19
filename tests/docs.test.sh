#!/usr/bin/env bash
# Documentation integrity: every relative Markdown link points at a file that
# exists, and every #anchor at a heading that exists (GitHub's slug rules).
# Renaming a heading or moving a file must not leave dead links behind.
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo"

# slugs <file> — GitHub anchors of the file's headings (outside code blocks).
# Repeated headings get -1, -2… like on GitHub. (ASCII headings only: GitHub
# also keeps non-ASCII letters; this repo's docs are English.)
slugs() {
  awk '/^```/ { code = !code; next } !code && /^#+ / {
    h = tolower($0); sub(/^#+ +/, "", h)
    gsub(/[^a-z0-9 _-]/, "", h); gsub(/ /, "-", h)
    if (h in seen) { seen[h]++; print h "-" seen[h] } else { seen[h] = 0; print h } }' "$1"
}

bad=0
while IFS= read -r md; do
  dir=$(dirname "$md")
  # links outside code blocks and inline code: ](target)
  while IFS= read -r target; do
    case $target in http://* | https://* | mailto:* | file://*) continue ;; *) ;; esac
    path=${target%%#*} anchor=
    [[ $target == *#* ]] && anchor=${target#*#}
    if [[ -z $path ]]; then file=$md; else file=$dir/$path; fi
    if [[ ! -e $file ]]; then
      echo "docs: $md: missing file: $target" >&2
      bad=1
    elif [[ -n $anchor && -f $file ]] && ! grep -qx -- "$anchor" < <(slugs "$file"); then
      echo "docs: $md: no heading for #$anchor in ${path:-$md}" >&2
      bad=1
    fi
  done < <(awk '/^```/ { code = !code; next } !code { gsub(/`[^`]*`/, ""); print }' "$md" \
    | grep -oE '\]\([^) ]+\)' | sed -E 's/^\]\((.*)\)$/\1/')
done < <(git ls-files --cached --others --exclude-standard '*.md' 2>/dev/null || find . -name '*.md' -not -path './.git/*')

((bad == 0)) || exit 1
echo "docs: links and anchors ok"
