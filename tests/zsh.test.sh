#!/usr/bin/env bash
# zsh module: the machine-local layer survives installs, Node follows the
# directory without loading nvm, secrets stay out of the history file, and
# ZLE plugins load after the whole ~/.zshrc.
# shellcheck disable=SC2016  # zsh code in single quotes is expanded by zsh, not here
# shellcheck source=helpers.sh
source "$(dirname -- "$0")/helpers.sh"
command -v zsh >/dev/null || fail "zsh is not installed"

t_home
# zi <command> — an interactive zsh as a fresh terminal would start it.
zi() { env -i HOME="$HOME" TERM=xterm-256color PATH=/usr/bin:/bin zsh -i -c "$1" 2>&1; }
inst() { "$REPO/install" --no-systemd zsh 2>&1; }

# --- local layer -------------------------------------------------------------
printf 'alias pre_existing=1\n' >"$HOME/.zshrc"
out=$(inst)
assert_contains "$out" "predates dotfiles" "an existing ~/.zshrc must be flagged for review"
grep -qx 'alias pre_existing=1' "$HOME/.zshrc" || fail "existing ~/.zshrc content was not kept"
ls "$HOME"/.local/state/dotfiles/backup/*/.zshrc >/dev/null 2>&1 || fail "no backup of the original ~/.zshrc"
grep -q '^# >>> dotfiles' < <(head -n1 "$HOME/.zshrc") || fail "block is not at the top of ~/.zshrc"

echo 'export APPENDED_BY_INSTALLER=1' >>"$HOME/.zshrc"
"$REPO/install" --no-systemd --check zsh >/dev/null 2>&1 || fail "a line appended below the block counts as drift"
assert_contains "$(inst)" "done: 0 changed" "re-install must keep local lines untouched"
assert_eq "$(zi 'print -r -- $APPENDED_BY_INSTALLER')" "1" "local lines must run"

# Something PREPENDED above the block → drift; install moves the block back on top.
{ echo 'export PREPENDED=1' && cat "$HOME/.zshrc"; } >"$HOME/.zshrc.new" && mv "$HOME/.zshrc.new" "$HOME/.zshrc"
if "$REPO/install" --no-systemd --check zsh >/dev/null 2>&1; then fail "block not on top was not reported as drift"; fi
inst >/dev/null
grep -q '^# >>> dotfiles' < <(head -n1 "$HOME/.zshrc") || fail "block was not moved back to the top"
grep -qx 'export PREPENDED=1' "$HOME/.zshrc" || fail "the prepended line was lost"

# A deleted end marker must stop the install, not swallow the local lines.
t_sed_i '/^# <<< dotfiles <<<$/d' "$HOME/.zshrc"
out=$(inst) && fail "install accepted an unbalanced block"
assert_contains "$out" "unbalanced dotfiles block markers" "unbalanced marker message"
grep -qx 'export APPENDED_BY_INSTALLER=1' "$HOME/.zshrc" || fail "local lines lost on an unbalanced block"
rm -f "$HOME/.zshrc"
inst >/dev/null

# --- Node per directory, nvm never sourced at startup --------------------------
N=$HOME/.nvm
for v in 20.11.1 22.1.0 22.9.3 22.12.0 26.14.0; do
  mkdir -p "$N/versions/node/v$v/bin"
  printf '#!/bin/sh\necho v%s\n' "$v" >"$N/versions/node/v$v/bin/node"
  chmod +x "$N/versions/node/v$v/bin/node"
done
mkdir -p "$N/alias/lts"
echo 'lts/*' >"$N/alias/default"
echo 'lts/lithium' >"$N/alias/lts/*"
echo v26.14.0 >"$N/alias/lts/lithium"
echo v20.11.1 >"$N/alias/lts/iron"
printf 'nvm() { print -r -- "nvm $*"; }\n: >>"$NVM_DIR/sourced"\n' >"$N/nvm.sh"
P=$HOME/proj
mkdir -p "$P/iron/deep/er" "$P/n22" "$P/c" "$P/missing"
echo lts/iron >"$P/iron/.nvmrc"
echo 22 >"$P/n22/.nvmrc"
printf '# pinned for CI\n\n  22.1  \n' >"$P/c/.node-version"
echo 18 >"$P/missing/.nvmrc"
out=$(zi 'node; cd ~/proj/iron/deep/er && node; cd ~/proj/n22 && node; cd ~/proj/c && node
  cd ~/proj/missing && node; cd ~/proj/missing/. && cd ~ && node
  print -l -- $path | grep -c /.nvm/; [[ -e $NVM_DIR/sourced ]] && echo sourced || echo lazy')
assert_eq "$out" "v26.14.0
v20.11.1
v22.12.0
v22.1.0
node: '18' from ~/proj/missing/.nvmrc is not installed — run: nvm install
v26.14.0
v26.14.0
1
lazy" "node version per directory"
assert_eq "$(zi 'nvm ls; [[ -e $NVM_DIR/sourced ]] && echo sourced')" "nvm ls
sourced" "nvm loads on first use"
# A shell inheriting another project's Node (tmux, IDE) still follows its own directory.
out=$(env -i HOME="$HOME" TERM=xterm-256color PATH="$N/versions/node/v20.11.1/bin:/usr/bin:/bin" zsh -i -c 'node')
assert_eq "$out" "v26.14.0" "inherited Node must be replaced by the directory's version"

# --- history -------------------------------------------------------------------
out=$(zi 'for l in "export GITHUB_TOKEN=x" "curl -H \"Authorization: Bearer x\"" "mysql --password=x" \
  "aws_secret_access_key = x" "password = x" "curl --token x u" "curl -u me:pw u" "mysql -ppw db" \
  "git clone https://me:tok@host/x" \
  "git checkout feat/token-refresh" "kubectl get secret app" "git commit -m \"fix password reset\"" \
  "mysql -p db" "docker run -p 8080:80 x" "ssh -P globex github.com"; do
  _dotfiles_history_filter "$l"; print -n $?; done')
assert_eq "$out" "222222222000000" "history filter: secrets kept out, ordinary lines kept"

# --- plugins load at the first prompt, after local lines -----------------------
if [[ -r /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]]; then
  assert_eq "$(zi 'print ${+functions[_zsh_highlight]}')" "0" "plugins must not load during ~/.zshrc"
  out=$(printf '%s\n' 'print -r -- "hl=${+functions[_zsh_highlight]}"' \
    | env -i HOME="$HOME" TERM=dumb PATH=/usr/bin:/bin zsh -i 2>&1)
  assert_contains "$out" "hl=1" "plugins must be loaded at the first prompt"
fi
# --- doctor on a real machine ------------------------------------------------------
# A local line that prepends its own directory (an installer's shims) is valid.
echo 'path=("$HOME/.vendor/shims" $path)' >>"$HOME/.zshenv"
# Package check enabled: must not crash whether or not everything is installed.
out=$(DOCTOR_SKIP_DEPS='' "$REPO/doctor" --no-systemd zsh 2>&1) || {
  printf '%s\n' "$out"
  fail "zsh doctor failed with a prepended local PATH entry / package check enabled"
}
assert_contains "$out" "packages" "the package check must report"
# Run as a JOB of an interactive shell on a terminal, like `./doctor` typed by
# hand: interactive zsh children must not steal the terminal (SIGTTIN stop).
if command -v script >/dev/null; then
  "$REPO/install" --no-systemd starship >/dev/null 2>&1 # its doctor starts zsh -i too
  job="set -m; \"$REPO/doctor\" --no-systemd zsh starship >\"$T_ROOT/pty.out\" 2>&1; echo RC=\$?"
  if [[ $_PLATFORM_OS == darwin ]]; then # BSD script: the command after the file
    out=$(t_timeout 120 script -q /dev/null bash -i -c "$job" 2>&1 </dev/null)
  else
    out=$(t_timeout 120 script -qec "bash -i -c '$job'" /dev/null 2>&1)
  fi
  [[ $out == *RC=0* ]] || {
    head -20 "$T_ROOT/pty.out"
    fail "doctor run as a job from a terminal must finish cleanly (got: ${out//$'\r'/})"
  }
fi
# --- completions: the engine's commands complete (dotfiles, tmux-project / tp, age-env) ---
out=$(env -i HOME="$HOME" TERM=xterm-256color PATH="$HOME/.local/bin:/usr/bin:/bin" zsh -i -c 'print -r -- $_comps[dotfiles] $_comps[tmux-project] $_comps[tp] $_comps[age-env]' 2>&1)
assert_eq "$out" "_dotfiles _tmux-project _tmux-project _age-env" "completions registered"
echo "zsh: ok"
