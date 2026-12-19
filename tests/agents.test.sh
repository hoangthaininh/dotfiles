#!/usr/bin/env bash
# Agent configuration of this repository (ADR 0030): one source of rules
# (AGENTS.md), Claude Code reads it through CLAUDE.md, project settings deny
# secrets, force a prompt before changing the machine, and add no attribution.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"
command -v jq >/dev/null || {
  echo "agents: jq not installed — skipped"
  exit 0
}
cd "$REPO"

# Claude Code reads AGENTS.md only where no CLAUDE.md exists: CLAUDE.md must import it.
grep -qx '@AGENTS.md' CLAUDE.md || fail "CLAUDE.md does not import @AGENTS.md"
for f in AGENTS.md CLAUDE.md; do
  (($(wc -l <"$f") <= 200)) || fail "$f is over 200 lines (keep memory files short)"
done

s=.claude/settings.json
jq -e . "$s" >/dev/null || fail "$s is not valid JSON"
has() { jq -e --arg r "$2" "any(.permissions.$1[]?; . == \$r)" "$s" >/dev/null || fail "$s: $1 lacks $2"; }
for r in 'Read(~/.ssh/id_*)' 'Read(~/.config/age/**)' 'Read(~/.config/dotfiles/local.env)' 'Read(.env)' 'Read(.env.*)'; do has deny "$r"; done
for r in 'Bash(./install)' 'Bash(./restore *)' 'Bash(git push *)' 'Bash(systemctl --user *)' 'Bash(tools/release)' 'Bash(tools/release --publish)'; do has ask "$r"; done
assert_eq "$(jq -c '.attribution' "$s")" '{"commit":"","pr":""}' "no attribution in commits or pull requests"
# Nothing that changes the machine may be pre-approved.
if jq -r '.permissions.allow[]' "$s" | grep -E '^Bash\((\./install|\./restore|make hooks|make release|make publish|tools/release|tools/release --publish|git push|git tag|systemctl)( \*)?\)$'; then
  fail "$s pre-approves a command that changes the machine"
fi

# Subagents and skills: frontmatter on line 1, with the fields Claude Code needs.
for f in .claude/agents/*.md; do
  [[ $(head -n1 "$f") == --- ]] || fail "$f: frontmatter must start on line 1"
  for k in name description; do grep -q "^$k: ." "$f" || fail "$f: no $k"; done
done
for f in .claude/skills/*/SKILL.md; do
  [[ $(head -n1 "$f") == --- ]] || fail "$f: frontmatter must start on line 1"
  grep -q '^description: .' "$f" || fail "$f: no description"
done

# --- the agents module, in a throwaway $HOME ---------------------------------------
t_home
S=$HOME/.claude/settings.json
printf '{"theme":"dark","permissions":{"deny":["Read(~/mine)"],"allow":["Bash(ls *)"]}}\n' >"$S"
printf '# my own notes\n' >"$HOME/.claude/CLAUDE.md"
t_install >/dev/null 2>&1 || fail "install failed"
assert_eq "$(jq -r .theme "$S")" dark "the user's own settings are kept"
assert_eq "$(jq -c '.permissions.allow' "$S")" '["Bash(ls *)"]' "the user's allow rules are kept"
for r in 'Read(~/mine)' 'Read(~/.ssh/id_*)' 'Read(~/.config/age/**)' 'Read(~/.config/dotfiles/local.env)'; do
  jq -e --arg r "$r" 'any(.permissions.deny[]; . == $r)' "$S" >/dev/null || fail "settings lack deny $r"
done
assert_eq "$(jq -r '.permissions.deny | length' "$S")" "$(jq -r '.permissions.deny | unique | length' "$S")" "no duplicate deny rules"
assert_eq "$(jq -c .attribution "$S")" '{"commit":"","pr":""}' "the profile's attribution setting is merged"
assert_eq "$(t_mode "$S")" 600 "settings.json is 600"
for f in "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md"; do
  grep -q 'dotfiles: managed block' < <(head -n1 "$f") || fail "$f does not start with the managed block"
  grep -q 'Machine-wide rules for AI agents' "$f" || fail "$f lacks the engine's rules"
  grep -q 'No AI attribution' "$f" || fail "$f lacks the profile layer's preferences"
done
grep -qx '# my own notes' "$HOME/.claude/CLAUDE.md" || fail "the user's notes below the block were lost"

# Idempotent, and blind to formatting: Claude Code rewrites the file its own way.
out=$(t_install 2>&1)
assert_contains "$out" "done: 0 changed" "a second install changes nothing"
jq -c . "$S" >"$S.tmp" && cat "$S.tmp" >"$S" && rm -f "$S.tmp"
assert_contains "$(t_install 2>&1)" "done: 0 changed" "reformatting settings.json is not drift"

# A hand-removed deny rule is caught by the doctor and restored by install.
jq '.permissions.deny -= ["Read(~/.ssh/id_*)"]' "$S" >"$S.tmp" && cat "$S.tmp" >"$S" && rm -f "$S.tmp"
out=$("$REPO/doctor" --no-systemd agents 2>&1) && fail "doctor missed a removed deny rule"
assert_contains "$out" "does not deny Read(~/.ssh/id_*)" "doctor names the missing rule"
t_install >/dev/null 2>&1
"$REPO/doctor" --no-systemd agents >/dev/null 2>&1 || fail "install did not restore the deny rule"

# Invalid JSON is the user's to fix: refused, never overwritten.
printf '{"theme": oops\n' >"$S"
out=$(t_install 2>&1) && fail "install accepted an invalid settings.json"
assert_contains "$out" "is not valid JSON" "invalid settings message"
assert_eq "$(cat "$S")" '{"theme": oops' "an invalid settings.json was overwritten"

# No agent on the machine: nothing is managed, and the doctor says so.
t_home
rm -rf "$HOME/.claude" "$HOME/.codex"
# A PATH with every system command except the agents (claude may live in /usr/bin).
nb=$(t_tmpdir)
# Homebrew first: bash 5 on macOS. A directory this system does not have
# leaves the pattern itself: skipped.
for c in /opt/homebrew/bin/* /usr/local/bin/* /usr/bin/* /bin/*; do
  [[ -e $c ]] || continue
  n=${c##*/}
  [[ $n == claude || $n == codex || -e $nb/$n ]] || ln -s "$c" "$nb/$n"
done
out=$(PATH=$nb t_install 2>&1) || fail "install failed without agents: $out"
[[ ! -e $HOME/.claude && ! -e $HOME/.codex ]] || fail "agent files created where no agent is installed"
echo "agents: ok"
