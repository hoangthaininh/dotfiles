# shellcheck shell=bash
# The one place that knows which operating system this is (ADR 0039).
#
# Code elsewhere calls these functions instead of a tool whose flags differ
# between GNU (Linux) and BSD (macOS): stat, date, getent, flock, sha256sum.
# tests/portability.test.sh rejects those tools outside this file.
#
# Only Linux is implemented. macOS is planned (Phase 4): it will be a second
# branch in each function, written with a macOS CI runner to test it, never
# before. Until then another system is refused with a clear message.

# platform_os — linux, darwin, or other.
platform_os() {
  case $(uname -s) in
    Linux) echo linux ;;
    Darwin) echo darwin ;;
    *) echo other ;;
  esac
}

# platform_require — die unless this system is supported (fail closed: a
# half-working install on an untested system is worse than none).
platform_require() {
  local os
  os=$(platform_os)
  [[ $os == linux ]] && return 0
  if [[ $os == darwin ]]; then
    die "macOS is not supported yet: it is planned, see docs/adr/0039-portability-seams.md"
  fi
  die "unsupported system: $(uname -s) (supported: Linux; see docs/adr/0010-supported-platforms.md)"
}

# file_mode <path> — permission bits in octal, e.g. 600; empty if missing.
file_mode() { stat -c %a -- "$1" 2>/dev/null; }

# file_owner <path> — numeric uid of the owner; empty if missing.
file_owner() { stat -c %u -- "$1" 2>/dev/null; }

# login_shell [user] — the user's login shell, from the account database.
login_shell() {
  getent passwd "${1:-$(id -un)}" | cut -d: -f7
}

# sha256_stdin — the SHA-256 of standard input, hex only.
sha256_stdin() { sha256sum | cut -d' ' -f1; }

# epoch_format <epoch> <strftime format> — e.g. epoch_format 0 '%Y-%m-%d'.
epoch_format() { date -d "@$1" "+$2"; }

# lock_fd <exclusive|shared> <fd> <seconds> — lock an open file descriptor,
# waiting up to <seconds>. Returns 2 when this system has no way to lock
# (the caller decides); 1 when the wait timed out.
lock_fd() {
  local flag=-x
  [[ $1 == shared ]] && flag=-s
  command -v flock >/dev/null || return 2
  flock "$flag" -w "$3" "$2"
}

# copy_exact <src> <dst> — copy a file, or a link as a link, with its mode
# and times, to exactly <dst>: never into a directory <dst> names.
copy_exact() { cp -P -p -T -- "$1" "$2"; }

# move_into_place <tmp> <dst> — rename <tmp> to <dst> atomically, replacing
# it; never into a directory that a link at <dst> points to (GNU mv -T).
move_into_place() { mv -f -T -- "$1" "$2"; }

# pkg_hint <package...> — the command that installs these packages here.
pkg_hint() { printf 'sudo apt install -y %s' "$*"; }
