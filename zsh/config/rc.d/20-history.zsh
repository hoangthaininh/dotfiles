# History: one file shared live by every open shell.
HISTFILE=$HOME/.zsh_history
HISTSIZE=100000
SAVEHIST=100000
setopt EXTENDED_HISTORY       # timestamps and durations
setopt SHARE_HISTORY          # write immediately, read other shells' lines
setopt HIST_FCNTL_LOCK        # safe concurrent writes
setopt HIST_IGNORE_ALL_DUPS HIST_REDUCE_BLANKS
setopt HIST_IGNORE_SPACE      # a leading space keeps a command out of history
setopt HIST_VERIFY            # show `!!` expansions before running them

# Ubuntu's umask 002 would create a group-readable file; it holds every
# command ever typed. Create it 600 before zsh does.
[[ -e $HISTFILE ]] || (umask 077 && : >>"$HISTFILE")

# Lines that look like they carry a secret stay usable in THIS session but
# are never written to the file (return 2 = keep in memory only). Erring on
# the side of keeping a line out: a false positive only costs a history entry.
_dotfiles_history_filter() {
  emulate -L zsh -o extended_glob
  local l=${(L)1}
  local kw='(token|secret|passw(or|)d|passphrase|api[-_]#key|access[-_]#key|private[-_]#key|credential)'
  local -a secret=(
    "*${kw}[^[:space:]=:]#[[:space:]]#[=:]*"           # NAME=v, NAME: v, name = v
    "*--${kw}[=[:space:]]*"                          # --token v, --password=v
    '*authorization:*' '*bearer[[:space:]]*'          # HTTP headers
    '*://[^/[:space:]@]##:[^/[:space:]@]##@*'         # https://user:pass@host
    '*[[:space:]]-u[[:space:]]#[^[:space:]]##:[^[:space:]]##*'  # curl -u user:pass
    '*(mysql|mariadb|mysqldump)*[[:space:]]-p[^[:space:]]##*'  # mysql -pPASS (not a bare -p)
  )
  local p
  for p in $secret; do
    [[ $l == ${~p} ]] && return 2
  done
  return 0
}
add-zsh-hook zshaddhistory _dotfiles_history_filter
