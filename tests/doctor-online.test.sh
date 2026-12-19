#!/usr/bin/env bash
# dotfiles doctor identity --online: every identity authenticates on each of its forges,
# through its own route (tagged: -P <tag>; default: no tag), and an identity
# that does not authenticate fails. Runs against a fake ssh: -G goes to the
# real ssh; -T answers like a forge, greeting every route but globex's.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

t_home
t_install >/dev/null 2>&1 || fail "install failed"
fake=$(t_tmpdir)
cat >"$fake/ssh" <<EOF
#!/usr/bin/env bash
for a; do
  if [[ \$a == -T ]]; then
    echo "\$*" >>"$T_ROOT/ssh-T.log"
    [[ " \$* " == *" -P globex "* ]] && { echo "Permission denied (publickey)." >&2; exit 255; }
    echo "Hi fake! You've successfully authenticated" >&2
    exit 1
  fi
done
exec "$(command -v ssh)" "\$@"
EOF
chmod +x "$fake/ssh"
out=$(PATH="$fake:$PATH" "$REPO/identity/doctor" --online 2>&1) && fail "the doctor passed an identity that does not authenticate"
log=$(sed 's/^-F [^ ]* //' "$T_ROOT/ssh-T.log" 2>/dev/null)
assert_contains "$out" "personal @ github.com → Hi fake" "the default identity authenticates"
grep -qx -- "-o BatchMode=yes -T github.com" <<<"$log" || fail "the default identity did not use the untagged route: $log"
assert_contains "$out" "globex @ github.com → no authentication" "a failing identity is reported"
grep -qx -- "-o BatchMode=yes -T -P globex github.com" <<<"$log" || fail "the tagged identity did not use its tag: $log"
echo "doctor-online: ok"
