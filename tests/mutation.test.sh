#!/usr/bin/env bash
# Mutation testing: inject one known-bad change at a time into a COPY of the
# repo (with the multi-account fixture, so nesting bugs can surface); install +
# doctor must then fail. A surviving mutant is a blind spot in the doctor.
# Every mutant must actually change its file.
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"

# One mutant per line: name | file (relative to repo) | expected reason | sed expression.
# The expected reason is a plain substring (no '|') that must appear in one of
# the failure lines: install's error, the drift line, or a doctor FAIL.
# A name starting with "[cmd] " needs cmd installed (the doctor can only check
# that invariant with it); without it the mutant is reported as skipped.
# "[linux] " / "[darwin] ": code that runs on that system only — each runs
# where its code does: Linux in the mutation jobs, macOS on the macOS runner.
mutants=$(
  cat <<'EOF'
drop Host * defaults|ssh/config.tmpl|IdentitiesOnly=no|/^Host \*$/,$d
ForwardAgent yes|ssh/config.tmpl|ForwardAgent=yes|s/ForwardAgent no/ForwardAgent yes/
default keys offered when unrouted|ssh/config.tmpl|Host * needs IdentityFile none|/^    IdentityFile none$/d
forges not pinned-only|identity/module.sh|StrictHostKeyChecking=yes, only the pinned file|/UserKnownHostsFile %s/d
GitLab ED25519 pin missing|ssh/known_hosts.pinned|gitlab.com ED25519 = GitLab's published fingerprint|/^gitlab.com ssh-ed25519/d
ssh config mode 664|ssh/module.sh|~/.ssh/config is a regular file, 600|s|"$HOME/.ssh/config" 600|"$HOME/.ssh/config" 664|
global user.email|git/config|no global user.email|s/useConfigOnly = true/email = leak@test.invalid/
includeIf without slash|identity/module.sh|has no trailing /|s|"%s:%s/"\]|"%s:%s"]|
includeIf in file-name order|identity/module.sh|another identity overrides this directory|s|sort -t$'\\t' -k1,1n -k2,2 "$out/includes.tsv"|cat "$out/includes.tsv"|
identity sshCommand not set|identity/module.sh|must set core.sshCommand|/git config -f "$g" core.sshCommand "ssh -P $tag"$/d
primary included after the directories|identity/module.sh|another identity overrides this directory|s|cat "$out/head.part" "$out/primary.part" "$out/guards.part" "$out/dirs.part"|cat "$out/head.part" "$out/guards.part" "$out/dirs.part" "$out/primary.part"|
primary in every directory, not only repositories|identity/module.sh|outside any repository git gives no e-mail|s|\[includeIf "%s:/"\]|[include]|
primary's rewrites everywhere|identity/module.sh|primary.gitconfig sets only the identity: it also sets url.|s|^  git config -f "$g" dotfiles.scope primary$|  git config -f "$g" dotfiles.scope primary; git config -f "$g" url.https://x.invalid/.insteadOf https://github.com/x/|
guard not generated|identity/module.sh|is not blocked|/_identity_guard "$id" "$out"; done$/d
guard in one case only|identity/module.sh|is not blocked|s|h=$(_ci "$forge") o=$(_ci "$owner")|h=$forge o=$owner|
guard keeps the credential helper|identity/module.sh|the guard of 'globex' does not reset credential.helper|/^  git config -f "$g" credential.helper ""$/d
guards after the directories|identity/module.sh|inside its own directory is blocked|s|"$out/primary.part" "$out/guards.part" "$out/dirs.part"|"$out/primary.part" "$out/dirs.part" "$out/guards.part"|
guard scope not set|identity/module.sh|is not blocked|/dotfiles.scope blocked$/d
guard misses a leading slash|identity/module.sh|is not blocked|s| "\*$h:/$o/\*\*" "$id"||
primary in one place only|identity/module.sh|outside the identity directories, is the primary too|s|"%s:/"\]|"%s:/nonexistent/"]|
guard lends the primary's name|identity/module.sh|is not blocked|/user.name "blocked: a repository of identity $id"$/d
plain route on every identity|identity/module.sh|', expected 'id_ed25519_personal'|s|^    if \[\[ $id == "$ROUTE" \]\]; then$|    if true; then|
gh: no primary outside the directories|identity/module.sh|expected the primary's account|\,|| printf '/\\t%s,d
gh: guard ignored|bin/gh-identity|gh in a repository of 'globex' outside its directories|s/--get dotfiles.blocked 2>/--get dotfiles.nosuchkey 2>/
sshCommand without tag|identity/module.sh|must set core.sshCommand|s|core.sshCommand "ssh -P $tag"|core.sshCommand "ssh -o X=$tag"|
default route without originalhost|identity/module.sh|doctor-new-alias → 'id_ed25519_personal', expected '∅'|s| originalhost %s !tagged| !tagged|
credential helper kept|identity/module.sh|does not reset credential.helper|/credential.helper ""$/d
signer with wrong email|identity/module.sh|allowed_signers: |s|"$email" "$(cut -d' ' -f1,2 "$pub")"|"x@y" "$(cut -d' ' -f1,2 "$pub")"|
no HTTPS push rewrite|identity/module.sh|HTTPS push → SSH|/pushInsteadOf" "https/d
[linux] zsh: compinit twice|zsh/config/env.zsh|compinit runs 2 times|/^skip_global_compinit=1$/d
zsh: PATH not unique|zsh/config/env.zsh|duplicate PATH entries|s/^typeset -U path PATH$/typeset +U path PATH/
zsh: ~/.local/bin appended|zsh/config/env.zsh|~/.local/bin does not precede /usr/bin|s|^  path=("$HOME/.local/bin" $path)$|  path+=("$HOME/.local/bin")|
zsh: history group-readable|zsh/config/rc.d/20-history.zsh|~/.zsh_history is 644|s/umask 077/umask 022/
zsh: startup error|zsh/config/rc.d/50-aliases.zsh|startup prints:|$a no-such-command-xyz
zsh: managed block dropped|lib/fs.sh|does not start with the managed block|s|  cat "$block" >"$tmp"|  : >"$tmp"|
identity not recorded for the prompt|identity/module.sh|(shown by the prompt)|/dotfiles.identity "$id"$/d
zsh: STARSHIP_CONFIG override|zsh/config/rc.d/70-tools.zsh|zsh sets STARSHIP_CONFIG|$a export STARSHIP_CONFIG=/nonexistent.toml
tmux: slow Esc|tmux/tmux.conf|escape-time 500 ms|s/^set -sg escape-time 10 /set -sg escape-time 500 /
tmux: no truecolor|tmux/tmux.conf|no RGB terminal feature|/"xterm\*:RGB"/d
tmux: split loses directory|tmux/tmux.conf|prefix - does not open in the current directory|s,^\(bind -N "[^"]*" - split-window -v\) -c "#{pane_current_path}",\1,
tmux: prefix changed|tmux/tmux.conf|prefix is 'C-a'|s/^set -g prefix C-Space$/set -g prefix C-a/
tmux: config error|tmux/tmux.conf|do not load cleanly|$a set -g no-such-option 1
tmux: no F12 nesting|tmux/tmux.conf|no F12 nesting toggle|/^bind -N "[^"]*" -T off F12/d
identity: gh account not recorded|identity/module.sh|dotfiles.github here is|/dotfiles.github "$github"$/d
identity: empty gh account not declared|identity/module.sh|an account inherited from another identity|s,^  git config -f "$g" dotfiles.github "$github"$,  [[ -z $github ]] || git config -f "$g" dotfiles.github "$github",
gh: wrapper ignores the directory|bin/gh-identity|gh in a repo here:|s/--get dotfiles.github 2>/--get dotfiles.nosuchkey 2>/
gh: no identity outside a repo|bin/gh-identity|gh outside a repo here:|s/^    row=$(lookup)$/    row=/
gh: wrapper redirects gh auth|bin/gh-identity|gh auth is redirected|s/^    auth | help | version/    help | version/
[delta] git: add -p filter changes lines|git/delta.gitconfig|git add -p would refuse it|s/diffFilter = delta --color-only/diffFilter = delta/
[linux] healthcheck: service runs a missing program|healthcheck/dotfiles-healthcheck.service.tmpl|is not an executable|s|bin/dotfiles-healthcheck|bin/no-such-runner|
[darwin] healthcheck: LaunchAgent runs a missing program|healthcheck/dotfiles-healthcheck.plist.tmpl|is not an executable|s|bin/dotfiles-healthcheck|bin/no-such-runner|
[linux] healthcheck: timer never enabled|healthcheck/module.sh|timer not active|s|systemctl --user enable --now "$HC_UNIT.timer"|true|
[darwin] healthcheck: LaunchAgent never loaded|healthcheck/module.sh|LaunchAgent not loaded|s|launchctl bootstrap "$domain" "$HC_PLIST"|true|
[darwin] healthcheck: LaunchAgent without Homebrew|healthcheck/dotfiles-healthcheck.plist.tmpl|lacks /opt/homebrew/bin|s|:/opt/homebrew/bin:/opt/homebrew/sbin:|:|
[darwin] ssh: keys not added to the agent|ssh/module.sh|ssh does not use the Keychain|s|^    AddKeysToAgent yes'$|    AddKeysToAgent no'|
[darwin] healthcheck: LaunchAgent not a property list|healthcheck/dotfiles-healthcheck.plist.tmpl|is not a valid property list|s|</dict>|</dct>|
[darwin] ssh: passphrases not in the Keychain|ssh/module.sh|ssh does not use the Keychain|s|^    UseKeychain yes$|    UseKeychain no|
[darwin] identity: case-sensitive includeIf on macOS|identity/module.sh|is case-sensitive on a disk that is not|s|cond=gitdir/i$|cond=gitdir|
[darwin] tmux: no clipboard on macOS|tmux/tmux.conf|pbcopy present but copy-command is|s|set -s copy-command pbcopy|set -s copy-command cat|
[systemd-analyze] healthcheck: invalid timer|healthcheck/dotfiles-healthcheck.timer|Failed to parse calendar specification|s/^OnCalendar=.*/OnCalendar=nonsense/
secrets: helpers not deployed|secrets/module.sh|dotfiles-secrets.sh missing|/link "$DOTFILES\/secrets\/direnv-lib.sh"/d
[age] secrets: .env values executed|secrets/direnv-lib.sh|use_age_env round trip|s|eval "$parsed"|eval "$out"|
agents: private keys not denied|agents/claude-settings.json|does not deny Read(~/.ssh/id_*)|/"Read(~\/.ssh\/id_\*)",/d
agents: rules not deployed to Claude Code|agents/module.sh|does not start with the managed rules|/put_block "$tmp\/block" "$tmp\/seed" "$HOME\/.claude\/CLAUDE.md" 644/d
starship: invalid config|starship/starship.toml|starship: [ERROR]|s/^add_newline = true/add_newline = maybe/
EOF
)

# run_mutant <name> <file> <expr> — one line: "killed …", "SURVIVED …" or "BROKEN …".
# Each mutant has its own repo copy and $HOME, so mutants run in parallel.
run_mutant() {
  local name=$1 file=$2 expect=$3 expr=$4 work how out line
  work=$(t_tmpdir)
  cp -a "$REPO"/. "$work"
  # Append a line: GNU sed's one-line `$a text` is not BSD's.
  # shellcheck disable=SC2016  # the literal sed command $a
  if [[ $expr == '$a '* ]]; then
    printf '%s\n' "${expr#'$a '}" >>"$work/$file"
  else
    t_sed_i "$expr" "$work/$file"
  fi
  if cmp -s "$REPO/$file" "$work/$file"; then
    echo "BROKEN   $name: sed changed nothing in $file — fix the mutant"
    return
  fi
  # Every failure line (install refusal, drift, each doctor FAIL), so the kill
  # can be checked against the REASON the mutant was written for: a mutant
  # killed only by some unrelated check does not prove its own check works.
  how=$(
    t_home
    t_multi_account "$work"
    # The service managers too (fakes): a timer or LaunchAgent the install
    # leaves off must be caught, which --no-systemd would skip.
    t_fake_managers "$(t_tmpdir)"
    if ! out=$("$work/install" 2>&1); then
      grep -E 'error:' <<<"$out"
    elif ! out=$("$work/doctor" 2>&1); then
      grep -E '^ *FAIL |drift: ' <<<"$out"
    fi
  )
  rm -rf "$work"
  how=$(sed -e 's/\x1b\[[0-9;]*m//g' -e 's/^ *//' <<<"$how")
  if [[ -z $how ]]; then
    echo "SURVIVED $name"
  elif [[ -n $expect && $how == *"$expect"* ]]; then
    echo "killed   $name — $(grep -m1 -F -- "$expect" <<<"$how" | cut -c1-110)"
  else
    echo "WRONG    $name: killed, but not by '$expect'. Failures were:"
    while IFS= read -r line; do echo "           $line"; done <<<"$how"
  fi
}

jobs_max=${MUTATION_JOBS:-$(getconf _NPROCESSORS_ONLN)}
# MUTATION_SHARD=k/n: only every n-th mutant, starting at the k-th (CI runs the
# n shards side by side; together they are the whole list, each mutant once).
shard=${MUTATION_SHARD:-1/1}
[[ $shard =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]] || fail "MUTATION_SHARD must be k/n, not '$shard'"
shard_k=${BASH_REMATCH[1]} shard_n=${BASH_REMATCH[2]}
((shard_k <= shard_n)) || fail "MUTATION_SHARD: k must not exceed n ('$shard')"
results=$(t_tmpdir)
total=0 skipped=0 i=0 idx=0
while IFS='|' read -r name file expect expr; do
  [[ -n $name ]] || continue
  idx=$((idx + 1))
  (((idx - 1) % shard_n == shard_k - 1)) || continue
  # [linux] / [darwin]: that system's code only; [tool]: needs the tool.
  if [[ $name =~ ^\[(linux|darwin)\]\  ]]; then
    if [[ ${BASH_REMATCH[1]} != "$_PLATFORM_OS" ]]; then
      echo "skipped  $name (${BASH_REMATCH[1]} only)"
      skipped=$((skipped + 1))
      continue
    fi
  elif [[ $name =~ ^\[([a-z0-9-]+)\]\  ]] && ! command -v "${BASH_REMATCH[1]}" >/dev/null; then
    echo "skipped  $name (${BASH_REMATCH[1]} not installed)"
    skipped=$((skipped + 1))
    continue
  fi
  total=$((total + 1)) i=$((i + 1))
  while (($(jobs -rp | wc -l) >= jobs_max)); do wait -n || true; done
  run_mutant "$name" "$file" "$expect" "$expr" >"$results/$(printf '%03d' "$i")" 2>&1 &
done <<<"$mutants"
wait
cat "$results"/*
survivors=$(cat "$results"/* | grep -cE '^(SURVIVED|BROKEN|WRONG) ' || true)
((survivors == 0)) || fail "$survivors of $total mutant(s) survived"
label=$( ((shard_n == 1)) || echo " (shard $shard of $idx)")
if ((skipped)); then echo "mutation: $total/$total killed, $skipped skipped$label"; else echo "mutation: $total/$total killed$label"; fi
