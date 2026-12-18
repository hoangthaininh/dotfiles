#!/usr/bin/env bash
# lib/validate.sh: every predicate against accepted values and a corpus of
# hostile ones (newlines, escapes, quotes, path tricks, look-alikes).
# shellcheck disable=SC2088,SC2016  # "~/…" and "$HOME" are test data, not expansions
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"
# shellcheck source=../lib/validate.sh
source "$REPO/lib/validate.sh"

NL=$'\n' TAB=$'\t' ESC=$'\e' CR=$'\r' NUL_LIKE=$'\x01'
n=0
# yes <predicate> <value...> / no <predicate> <value...>
yes() {
  local p=$1 v
  shift
  for v; do
    n=$((n + 1))
    "$p" "$v" || fail "$p should accept '${v//$NL/\\n}'"
  done
}
no() {
  local p=$1 v
  shift
  for v; do
    n=$((n + 1))
    ! "$p" "$v" || fail "$p should refuse '${v//$NL/\\n}'"
  done
}

yes valid_slug personal acme globex a 0day acme-corp oss2
no valid_slug "" -acme Acme "ac me" acme_corp "acme${NL}x" "acme/x" "../x" "ácme" "acme;rm"

yes valid_github_login alice a A1 alice-globex "$(printf 'a%.0s' {1..39})"
no valid_github_login "" -bad bad- "bad_login!" "a b" "$(printf 'a%.0s' {1..40})" "x${NL}y"

yes valid_hostname github.com gitlab.com git.acme.test a 10.0.0.1
no valid_hostname "" GitHub.com -github.com github.com. "git hub" "github.com${NL}Host *" "a_b.c" "host:22"

yes valid_email a@b me@example.com "a.b+tag@users.noreply.github.com"
no valid_email "" a ab@ @b "a b@c" "a@b@c" "a@b${NL}[core]" "a@b${TAB}" "a@b${CR}" "a${ESC}[31m@b"

yes valid_env_name EMAIL_GLOBEX A A1_B PROFILE_PATH
no valid_env_name "" email_globex 1A _A "A-B" "A B" "A${NL}B"

yes no_control_chars "" plain "Hoàng Thái Ninh" 'quotes "and" \backslash' "emoji ✓"
no no_control_chars "a${NL}b" "a${TAB}b" "a${CR}" "a${ESC}[2J" "a${NUL_LIKE}"

yes no_dot_components ~/a /a/b "a.b" "~/.config" "/a/..b" "/a/b.."
no no_dot_components "." ".." "/a/../b" "/a/./b" "a/.." "~/." "/a/b/."

yes safe_path_chars "/a/b c" "~/Workspace/clients/acme" "/a-b_c.d"
no safe_path_chars '/a"b' '/a\b' "/a${NL}b" "/a${TAB}b" "/a${ESC}b"

yes valid_home_path "~/Workspace" "/srv/code" "~/a b/c"
no valid_home_path "" Workspace "./x" "~user/x" "~/../x" "/a/./b" '/a"b' "/a${NL}b" '$HOME/x'

yes valid_key_name id_ed25519_globex id_ed25519-acme key.v2 A1
no valid_key_name "" ../x ../../tmp/evil /etc/x .hidden "a/b" "a b" "k${NL}x" "-k" "kéy"

yes valid_org Globex-Corp acme acme.inc group/sub group/sub/deep a_b
no valid_org "" "x y" "/x" "x/" "x//y" "-x" "x/../y" "x${NL}[core]" "x\"y" "ác"

yes valid_identity_id personal globex acme-corp a1 oss2 "$(printf 'a%.0s' {1..32})"
no valid_identity_id "" a 1acme -acme acme- Acme acme_corp "ác" default none all root profile engine "$(printf 'a%.0s' {1..33})" "a${NL}b"

yes valid_passphrase_policy required optional
no valid_passphrase_policy "" yes no Required "required "

echo "validate: $n cases ok"
