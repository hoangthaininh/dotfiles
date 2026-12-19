# shellcheck shell=bash
# The one place that knows which operating system this is (ADR 0039, 0042, 0043).
#
# Code elsewhere calls these functions instead of a tool whose flags differ
# between GNU (Linux) and BSD (macOS): stat, date, getent, flock, sha256sum,
# cp/mv -T. tests/portability.test.sh rejects those tools outside this file.
#
# Linux is supported. macOS (15 or later, Apple silicon) is EXPERIMENTAL
# (ADR 0043): its branches are tested on a macOS CI runner, and it runs only
# with DOTFILES_EXPERIMENTAL_MACOS=1 — and, until the modules are ported
# (P4.2), only to READ: dry runs, checks, the doctor. Any other system is
# refused with a clear message.

# platform_os — linux, darwin, or other.
platform_os() {
  case $(uname -s) in
    Linux) echo linux ;;
    Darwin) echo darwin ;;
    *) echo other ;;
  esac
}
# Asked once: every function below branches on it.
_PLATFORM_OS=$(platform_os)

# platform_require <read|write> — die unless this system may do this (fail
# closed: a half-working install on an untested system is worse than none).
# read: a dry run, a check, the doctor; write: anything that changes $HOME or
# the profile.
platform_require() {
  case $_PLATFORM_OS in
    linux) return 0 ;;
    darwin) # darwin-only {
      [[ ${DOTFILES_EXPERIMENTAL_MACOS:-} == 1 ]] \
        || die "macOS support is experimental (docs/adr/0043-macos.md): to try it, set DOTFILES_EXPERIMENTAL_MACOS=1"
      # The modules are not ported yet: an identity directory on a disk that
      # ignores case could commit as the wrong identity (ADR 0043).
      [[ ${1:-write} == read ]] \
        || die "on macOS the experiment only reads for now (--dry-run, --check, ./doctor): the modules are not ported yet (docs/adr/0043-macos.md)"
      ;; # darwin-only }
    *) die "unsupported system: $(uname -s) (supported: Linux; macOS experimental — docs/adr/0043-macos.md)" ;;
  esac
}

# file_mode <path> — permission bits in octal, e.g. 600; empty if missing.
file_mode() {
  case $_PLATFORM_OS in
    darwin) _darwin_mode -f "$1" ;; # darwin-only
    *) stat -c %a -- "$1" 2>/dev/null ;;
  esac
}

# _darwin_mode <-f|-Lf> <path> — like GNU %a: the special bits (setuid,
# setgid, sticky; BSD %Mp) and the permissions (%Lp), no leading 0: 640, 2750.
# darwin-only {
_darwin_mode() {
  local m
  m=$(stat "$1" '%Mp%Lp' -- "$2" 2>/dev/null) || return 1
  m=${m#0}
  printf '%s\n' "${m:-0}"
}
# darwin-only }

# file_owner <path> — numeric uid of the owner; empty if missing.
file_owner() {
  case $_PLATFORM_OS in
    darwin) stat -f %u -- "$1" 2>/dev/null ;; # darwin-only
    *) stat -c %u -- "$1" 2>/dev/null ;;
  esac
}

# file_owner_mode <path> — "<uid> <mode>" of what a link at <path> leads to
# (stat -L), e.g. "1000 600"; empty if missing.
file_owner_mode() {
  case $_PLATFORM_OS in
    darwin) # darwin-only {
      local u
      u=$(stat -L -f %u -- "$1" 2>/dev/null) || return 1
      printf '%s %s\n' "$u" "$(_darwin_mode -Lf "$1")"
      ;; # darwin-only }
    *) stat -L -c '%u %a' -- "$1" 2>/dev/null ;;
  esac
}

# login_shell [user] — the user's login shell, from the account database.
login_shell() {
  case $_PLATFORM_OS in
    # Directory services (local and network accounts), one "shell: …" line,
    # spaces and all.
    darwin) dscacheutil -q user -a name "${1:-$(id -un)}" 2>/dev/null | sed -n 's/^shell: //p' | head -n 1 ;; # darwin-only
    *) getent passwd "${1:-$(id -un)}" | cut -d: -f7 ;;
  esac
}

# sha256_stdin — the SHA-256 of standard input, hex only.
sha256_stdin() {
  case $_PLATFORM_OS in
    darwin) shasum -a 256 | cut -d' ' -f1 ;; # darwin-only
    *) sha256sum | cut -d' ' -f1 ;;
  esac
}

# epoch_format <epoch> <strftime format> — e.g. epoch_format 0 '%Y-%m-%d'.
epoch_format() {
  case $_PLATFORM_OS in
    darwin) date -r "$1" "+$2" ;; # darwin-only
    *) date -d "@$1" "+$2" ;;
  esac
}

# lock_fd <exclusive|shared> <fd> <seconds> — lock an open file descriptor,
# waiting up to <seconds>. Returns 2 when this system has no way to lock
# (the caller decides); 1 when the wait timed out; anything else is an error.
lock_fd() {
  local flag=-x
  [[ $1 == shared ]] && flag=-s
  case $_PLATFORM_OS in
    darwin) # darwin-only {
      # No flock(1) on macOS; perl (part of macOS) takes the same lock,
      # flock(2), on the same open file: it stays held while this shell keeps
      # the descriptor open, after perl exits.
      command -v perl >/dev/null || return 2
      # Busy (EWOULDBLOCK): wait and retry; any other error (a file system
      # without locks): 4 at once, not a misleading timeout.
      perl -MFcntl=:flock -MErrno -e '
        my ($fd, $mode, $wait) = @ARGV;
        open(my $fh, ">&=", $fd) or exit 3;
        my $op = ($mode eq "-s" ? LOCK_SH : LOCK_EX) | LOCK_NB;
        for (my $t = 0; $t <= $wait * 10; $t++) {
          exit 0 if flock($fh, $op);
          exit 4 unless $!{EWOULDBLOCK};
          select(undef, undef, undef, 0.1);
        }
        exit 1;' "$2" "$flag" "$3"
      ;; # darwin-only }
    *)
      command -v flock >/dev/null || return 2
      flock "$flag" -w "$3" "$2"
      ;;
  esac
}

# copy_exact <src> <dst> — copy a file, or a link as a link, with its mode
# and times, to exactly <dst>: never into a directory <dst> names.
copy_exact() {
  case $_PLATFORM_OS in
    darwin) # darwin-only {
      # BSD cp has no -T: refuse a directory rather than copy into it. (A
      # dangling link at <dst> would be written through: callers pass a path
      # that does not exist yet.)
      if [[ -d $2 ]]; then
        echo "copy_exact: $2 is a directory; not copying into it" >&2
        return 1
      fi
      cp -P -p -- "$1" "$2"
      ;; # darwin-only }
    *) cp -P -p -T -- "$1" "$2" ;;
  esac
}

# move_into_place <tmp> <dst> — rename <tmp> to <dst> atomically, replacing
# it; never into a directory that a link at <dst> points to.
move_into_place() {
  case $_PLATFORM_OS in
    darwin)                           # darwin-only {
      if [[ -d $2 && ! -L $2 ]]; then # a real directory: never move into it
        echo "move_into_place: $2 is a directory; not moving $1 into it" >&2
        return 1
      fi
      mv -f -h -- "$1" "$2" # -h: a link at <dst> is replaced, not followed
      ;;                    # darwin-only }
    *) mv -f -T -- "$1" "$2" ;;
  esac
}

# pkg_hint <package...> — the command that installs these packages here.
pkg_hint() {
  case $_PLATFORM_OS in
    darwin) printf 'brew install %s' "$*" ;; # darwin-only
    *) printf 'sudo apt install -y %s' "$*" ;;
  esac
}
