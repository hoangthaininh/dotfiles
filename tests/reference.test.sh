#!/usr/bin/env bash
# docs/reference.md is generated (tools/gen-reference): it must match the
# sources, so a changed option, module or target cannot leave the docs behind.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

got=$(t_tmpdir)/reference.md
"$REPO/tools/gen-reference" >"$got" || fail "tools/gen-reference failed"
diff -u "$REPO/docs/reference.md" "$got" >"$got.diff" \
  || fail "docs/reference.md is out of date — run make reference: $(head -20 "$got.diff")"
for m in ssh git identity healthcheck; do grep -q "^| \`$m\` |" "$got" || fail "module $m missing"; done
# shellcheck disable=SC2016  # literal backquotes
grep -qF '### `bootstrap`' "$got" || fail "bootstrap's usage missing"
# Every zsh key binding is documented (a "# key:" comment), so the page cannot
# miss one; every tmux binding has a note (tests/tmux.test.sh).
undocumented=$(grep -hE '^[[:space:]]*bindkey .*(\^|\[)' "$REPO"/zsh/config/rc.d/*.zsh | grep -v '# key: ' | grep -v 'for k in' || true)
assert_eq "$undocumented" "" "every bindkey has a '# key:' comment"
# shellcheck disable=SC2016  # literal backquotes
grep -q '^| `prefix -` | Split top and bottom' "$got" || fail "the tmux key table is wrong (the - key)"
echo "reference: ok"
