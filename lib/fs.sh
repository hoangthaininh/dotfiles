# shellcheck shell=bash
# shellcheck source=platform.sh
# Needs lib/platform.sh; loaded here when the caller has not (an older
# bootstrap sources this file alone).
[[ $(type -t file_mode) == function ]] || source "${BASH_SOURCE[0]%/*}/platform.sh"
# Idempotent filesystem primitives.
#
# Every mutation of $HOME goes through these functions, so that --dry-run,
# --check and the change counter behave identically for every module.
#
# Contract (set by ./install):
#   DOTFILES_MODE        apply | dry-run | check
#   DOTFILES_RUN_LOG     file; one "<changed|unchanged>\t<kind>\t<path>" line per item
#   DOTFILES_BACKUP_DIR  where replaced files are copied before being overwritten

_applying() { [[ $DOTFILES_MODE == apply ]]; }

# _record <changed|unchanged> <kind> <path>
_record() {
  printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$DOTFILES_RUN_LOG"
  if [[ $1 == changed ]]; then
    local verb=$2
    _applying || verb="would $2"
    printf '    %s%-14s%s %s\n' "$C_YLW" "$verb" "$C_OFF" "$(tildify "$3")" >&2
  elif [[ -n ${DOTFILES_VERBOSE:-} ]]; then
    printf '    %s%-14s %s%s\n' "$C_DIM" "ok" "$(tildify "$3")" "$C_OFF" >&2
  fi
}

_assert_in_home() {
  case $1 in
    */../* | */.. | */./* | */.) die "refusing a path with . or .. components: $1" ;;
    "$HOME"/*) ;;
    *) die "refusing to touch a path outside \$HOME: $1" ;;
  esac
}

# backup <path> — copy an existing file/symlink into this run's backup dir.
# The backup dir holds copies of SYMLINKS (to directories, too): nothing may be
# written through one, or a backup lands outside it (in a repo, say). So: the
# first backup of a path in a run wins (it is the pre-run state), no parent
# below the backup dir may be a symlink, and cp never treats dest as a dir.
backup() {
  local p=$1 dest d part
  [[ -e $p || -L $p ]] || return 0
  dest=$DOTFILES_BACKUP_DIR/${p#"$HOME"/}
  [[ -e $dest || -L $dest ]] && return 0
  mkdir -p "$DOTFILES_BACKUP_DIR"
  d=$DOTFILES_BACKUP_DIR
  local -a parts
  IFS=/ read -ra parts <<<"$(dirname -- "${p#"$HOME"/}")"
  for part in "${parts[@]}"; do
    [[ -n $part && $part != . ]] || continue
    d=$d/$part
    [[ ! -L $d ]] || die "backup: $(tildify "$d") is a symlink — refusing to write through it"
    [[ -d $d ]] || mkdir "$d"
  done
  copy_exact "$p" "$dest"
  log_info "backup         $(tildify "$p") -> $(tildify "$dest")"
}

# ensure_dir <dir> [mode]
ensure_dir() {
  local d=$1 mode=${2:-}
  _assert_in_home "$d"
  # A symlink to a directory (e.g. ~/Workspace on another disk) is a directory
  # here: check, and set, the mode of what it points to.
  local om=''
  [[ ! -d $d ]] || om=$(file_owner_mode "$d") # only when it exists: stat fails on a missing path
  if [[ -d $d ]] && [[ -z $mode || ${om#* } == "$mode" ]]; then
    _record unchanged dir "$d"
    return 0
  fi
  [[ -e $d && ! -d $d ]] && die "not a directory: $d"
  _record changed dir "$d"
  _applying || return 0
  mkdir -p "$d"
  if [[ -n $mode ]]; then chmod "$mode" "$d"; fi
}

# link <src> <dst> — make <dst> a symlink to <src> (for static, tracked files).
link() {
  local src=$1 dst=$2 tmp
  _assert_in_home "$dst"
  [[ -e $src ]] || die "link: source missing: $src"
  if [[ -L $dst && $(readlink "$dst") == "$src" ]]; then
    _record unchanged link "$dst"
    return 0
  fi
  [[ -d $dst && ! -L $dst ]] && die "refusing to replace a directory with a link: $dst"
  _record changed link "$dst"
  _applying || return 0
  mkdir -p "$(dirname "$dst")"
  backup "$dst"
  # Atomic: a reader (git, zsh) sees the old link or the new one, never none.
  # -T: a dst that is a link to a directory is replaced, not written into.
  tmp=$(mktemp -u "$(dirname "$dst")/.dotfiles.XXXXXX")
  ln -s -- "$src" "$tmp"
  move_into_place "$tmp" "$dst"
}

# put_file <src> <dst> <mode> — make <dst> a REGULAR file with <src>'s content.
# Replaces a symlink at <dst> (ssh refuses group-writable configs reached
# through a symlink into a umask-002 checkout). Atomic: write temp, rename.
put_file() {
  local src=$1 dst=$2 mode=$3 tmp
  _assert_in_home "$dst"
  if [[ -f $dst && ! -L $dst ]] && cmp -s "$src" "$dst" && [[ $(file_mode "$dst") == "$mode" ]]; then
    _record unchanged file "$dst"
    return 0
  fi
  [[ -d $dst && ! -L $dst ]] && die "refusing to replace a directory with a file: $dst"
  _record changed file "$dst"
  _applying || return 0
  mkdir -p "$(dirname "$dst")"
  tmp=$(mktemp "$(dirname "$dst")/.dotfiles.XXXXXX")
  if ! { cat "$src" >"$tmp" && chmod "$mode" "$tmp"; }; then
    rm -f "$tmp"
    die "could not write $(tildify "$dst")"
  fi
  backup "$dst"
  move_into_place "$tmp" "$dst"
}

# put_file_if_missing <src> <dst> <mode> — create once, never overwrite
# (for machine-local files the user is expected to edit).
put_file_if_missing() {
  if [[ -e $2 || -L $2 ]]; then
    _assert_in_home "$2"
    _record unchanged file "$2"
    return 0
  fi
  put_file "$@"
}

# put_block <block> <seed> <dst> <mode> — make <dst> START with the managed
# <block>, whose first and last lines are its begin/end markers. Everything
# else in <dst> is machine-local and kept as is: installers that append to the
# file (rc files) never touch the repo. An outdated copy of the block is
# replaced wherever it is. A new <dst> gets <block> followed by <seed>.
put_block() {
  local block=$1 seed=$2 dst=$3 mode=$4 begin end tmp
  _assert_in_home "$dst"
  begin=$(head -n1 "$block")
  end=$(tail -n1 "$block")
  tmp=$(mktemp)
  cat "$block" >"$tmp"
  if [[ -f $dst ]]; then
    # A block whose end marker was deleted would swallow the rest of the file.
    awk -v b="$begin" -v e="$end" '$0==b{if(open)exit 1;open=1;next} $0==e{if(!open)exit 1;open=0;next} END{exit open}' "$dst" \
      || {
        rm -f "$tmp"
        die "$(tildify "$dst"): unbalanced dotfiles block markers — fix the file by hand, then re-run"
      }
    awk -v b="$begin" -v e="$end" '$0==b{skip=1;next} skip&&$0==e{skip=0;next} !skip' "$dst" >>"$tmp"
  else
    cat "$seed" >>"$tmp"
  fi
  put_file "$tmp" "$dst" "$mode"
  rm -f "$tmp"
}

# retire_link <dst> <old src> — remove the link <dst> only if it still points
# to <old src>: a command the engine no longer installs (ADR 0047). A file of
# the user's own, or a link to anything else, is left alone.
retire_link() {
  local dst=$1 old=$2
  [[ -L $dst && $(readlink -- "$dst") == "$old" ]] || return 0
  remove_file "$dst"
}

# remove_file <path> — delete a file this repo used to manage (with backup).
remove_file() {
  local p=$1
  _assert_in_home "$p"
  [[ -e $p || -L $p ]] || return 0
  _record changed remove "$p"
  _applying || return 0
  backup "$p"
  rm -f "$p"
}

# restore_item <backup-copy> <dst> — put a backed-up file or symlink back at
# <dst> (backing up what is there now). Used by ./restore.
restore_item() {
  local src=$1 dst=$2 tmp
  _assert_in_home "$dst"
  if [[ -L $src ]]; then
    if [[ -L $dst && $(readlink "$dst") == "$(readlink "$src")" ]]; then
      _record unchanged restore "$dst"
      return 0
    fi
  elif [[ -f $dst && ! -L $dst ]] && cmp -s "$src" "$dst" && [[ $(file_mode "$dst") == "$(file_mode "$src")" ]]; then
    _record unchanged restore "$dst"
    return 0
  fi
  [[ -d $dst && ! -L $dst ]] && die "refusing to replace a directory: $dst"
  _record changed restore "$dst"
  _applying || return 0
  mkdir -p "$(dirname "$dst")"
  tmp=$(mktemp -u "$(dirname "$dst")/.dotfiles.XXXXXX")
  copy_exact "$src" "$tmp"
  backup "$dst"
  move_into_place "$tmp" "$dst"
}

# dotfiles_lock <exclusive|shared> — one writer (install, restore) at a time;
# readers (--check, --dry-run, the doctor) only wait for writers. The lock is
# held until the process exits. DOTFILES_LOCK_WAIT: seconds (default 60).
dotfiles_lock() {
  local f=$HOME/.local/state/dotfiles/lock rc=0
  [[ ${DOTFILES_LOCK_WAIT:-60} =~ ^[0-9]+$ ]] || die "DOTFILES_LOCK_WAIT must be a number of seconds, not '$DOTFILES_LOCK_WAIT'"
  mkdir -p "${f%/*}"
  exec {DOTFILES_LOCK_FD}>>"$f"
  lock_fd "$1" "$DOTFILES_LOCK_FD" "${DOTFILES_LOCK_WAIT:-60}" || rc=$?
  case $rc in
    0) ;;
    1) die "another ./install or ./restore is running (lock: $(tildify "$f"))" ;;
    # No locking tool on this system (util-linux's flock missing): said, and
    # the run goes on; lib/platform.sh is where a system gets one.
    2) log_warn "no locking tool on this system: running without the lock ($(tildify "$f"))" ;;
    # Anything else (a file system without locks, a bad descriptor): no run
    # without the lock, which keeps two runs from writing $HOME at once.
    *) die "cannot lock $(tildify "$f") (lock exit $rc): is \$HOME on a file system without locks?" ;;
  esac
}

# prune_backups — keep the newest DOTFILES_BACKUP_KEEP (default 20) run dirs.
prune_backups() {
  local root=${DOTFILES_BACKUP_DIR%/*} keep=${DOTFILES_BACKUP_KEEP:-20}
  local -a runs
  [[ -d $root ]] || return 0
  mapfile -t runs < <(find "$root" -mindepth 1 -maxdepth 1 -type d | sed 's|.*/||' | sort)
  ((${#runs[@]} > keep)) || return 0
  local r
  for r in "${runs[@]:0:${#runs[@]}-keep}"; do rm -rf -- "${root:?}/$r"; done
}
