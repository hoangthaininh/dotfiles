# shellcheck shell=bash
# shellcheck disable=SC2016  # jq programs in single quotes are expanded by jq, not here
# Module: agents — machine-wide rules for AI coding agents. See docs/adr/0030.
#
#   ~/.claude/CLAUDE.md      managed block: agents/base.md + every layer's agents/instructions.md
#   ~/.codex/AGENTS.md       the same block, for Codex
#   ~/.claude/settings.json  merged: agents/claude-settings.json + every layer's
#                            agents/claude-settings.json, over the user's own settings
#
# Only agents present on the machine (their command, or their directory) are
# managed. Everything outside the managed block, and every settings key the
# repository does not set, stays the user's: the agents write these files too.

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="AI agents (Claude Code, Codex): machine-wide rules, secrets denied, settings merged"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(jq)
# shellcheck disable=SC2034  # read by ./install --deps on macOS
MODULE_DEPS_BREW=(jq)

AGENTS_BLOCK_BEGIN='<!-- >>> dotfiles: managed block, edit the dotfiles repo instead (./install agents) >>> -->'
AGENTS_BLOCK_END='<!-- <<< dotfiles <<< -->'

# What the doctor holds ~/.claude/settings.json to — written out here, not read
# from agents/claude-settings.json, so that a change to that file cannot also
# change what is checked.
AGENTS_REQUIRED_DENY=(
  'Read(~/.ssh/id_*)'
  'Read(~/.config/age/**)'
  'Read(~/.config/dotfiles/local.env)'
)

_agents_claude() { command -v claude >/dev/null || [[ -d $HOME/.claude ]]; }
_agents_codex() { command -v codex >/dev/null || [[ -d $HOME/.codex ]]; }

# _agents_block <file> — the managed block: base rules, then each layer's.
_agents_block() {
  local f
  local -a layers
  profile_list layers 'agents/instructions.md'
  {
    printf '%s\n' "$AGENTS_BLOCK_BEGIN"
    cat "$DOTFILES/agents/base.md"
    for f in "${layers[@]}"; do
      printf '\n'
      cat "$f"
    done
    printf '%s\n' "$AGENTS_BLOCK_END"
  } >"$1"
}

# The settings fragments, merged in order: engine first, then each layer.
# Objects merge key by key, arrays are united (order kept, no duplicates), and
# any other value from a later fragment wins.
_AGENTS_JQ_MERGE='
  def merge($a; $b):
    if ($a | type) == "object" and ($b | type) == "object" then
      reduce ($b | keys_unsorted[]) as $k ($a; .[$k] = merge($a[$k]; $b[$k]))
    elif ($a | type) == "array" and ($b | type) == "array" then
      reduce $b[] as $x ($a; if any(.[]; . == $x) then . else . + [$x] end)
    elif $b == null then $a
    else $b end;
  reduce .[] as $f ({}; merge(.; $f))'

_agents_settings() {
  local dst=$HOME/.claude/settings.json tmp f
  local -a frags inputs=()
  profile_list frags 'agents/claude-settings.json'
  for f in "$DOTFILES/agents/claude-settings.json" "${frags[@]}"; do
    jq -e 'type == "object"' "$f" >/dev/null 2>&1 || die "$(profile_rel "$f"): not a JSON object"
  done
  if [[ -e $dst ]]; then
    jq -e 'type == "object"' "$dst" >/dev/null 2>&1 \
      || die "$(tildify "$dst") is not valid JSON — fix it by hand (it is the user's file), then re-run"
  fi
  tmp=$(mktemp)
  # The user's settings first, then the managed fragments over them.
  [[ ! -e $dst ]] || inputs+=("$dst")
  inputs+=("$DOTFILES/agents/claude-settings.json" "${frags[@]}")
  jq -s "$_AGENTS_JQ_MERGE" "${inputs[@]}" >"$tmp"
  # Compare meaning, not formatting: Claude Code rewrites the file its own way.
  if [[ -e $dst ]] && [[ $(jq -S . "$dst") == "$(jq -S . "$tmp")" ]] \
    && [[ $(file_mode "$dst") == 600 ]]; then
    _record unchanged file "$dst"
  else
    put_file "$tmp" "$dst" 600
  fi
  rm -f "$tmp"
}

module_install() {
  local tmp
  tmp=$(mktemp -d)
  printf '%s\n' '# Notes for AI agents on THIS machine (not tracked by dotfiles; agents may add here too).' >"$tmp/seed"
  _agents_block "$tmp/block"
  if _agents_claude; then
    put_block "$tmp/block" "$tmp/seed" "$HOME/.claude/CLAUDE.md" 644
    _agents_settings
  else
    log_info "claude: not installed — skipped"
  fi
  if _agents_codex; then
    put_block "$tmp/block" "$tmp/seed" "$HOME/.codex/AGENTS.md" 644
  else
    log_info "codex: not installed — skipped"
  fi
  rm -rf "$tmp"
}

module_doctor() {
  # shellcheck source=../lib/check.sh
  source "$DOTFILES/lib/check.sh"
  local f s r mode
  local -a files=()
  sec "agents"
  if ! _agents_claude && ! _agents_codex; then
    info "no AI agent installed (claude, codex) — nothing to check"
    check_result
    return
  fi
  _agents_claude && files+=("$HOME/.claude/CLAUDE.md")
  _agents_codex && files+=("$HOME/.codex/AGENTS.md")
  for f in "${files[@]}"; do
    if [[ $(head -n1 "$f" 2>/dev/null) == "$AGENTS_BLOCK_BEGIN" ]]; then
      pass "$(tildify "$f") starts with the machine-wide rules"
    else
      fail "$(tildify "$f") does not start with the managed rules — run ./install agents"
    fi
  done
  if _agents_claude; then
    s=$HOME/.claude/settings.json
    if ! jq -e 'type == "object"' "$s" >/dev/null 2>&1; then
      fail "$(tildify "$s") is missing or not valid JSON — Claude Code ignores it; fix it, then ./install agents"
    else
      for r in "${AGENTS_REQUIRED_DENY[@]}"; do
        if jq -e --arg r "$r" 'any(.permissions.deny[]?; . == $r)' "$s" >/dev/null; then
          pass "Claude Code denies $r"
        else
          fail "Claude Code does not deny $r — ./install agents"
        fi
      done
      mode=$(file_mode "$s")
      if [[ -L $s ]]; then
        fail "$(tildify "$s") is a link: its permissions are those of what it points to — ./install agents"
      elif ((8#$mode & 8#002)); then fail "$(tildify "$s") is world-writable (mode $mode): anyone could grant permissions"; else pass "$(tildify "$s") is not world-writable"; fi
    fi
  fi
  check_result
}
