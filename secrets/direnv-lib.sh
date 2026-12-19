# shellcheck shell=bash
# ~/.config/direnv/lib/dotfiles-secrets.sh — secrets module (docs/secrets.md,
# ADR 0027). direnv sources every file in ~/.config/direnv/lib before an .envrc,
# so an allowed .envrc can say:
#
#   use_age_env              # decrypt .env.age (a dotenv file) into the environment
#   use_age_env secrets/dev.env.age
#   use_sops_env .env.sops   # same, for sops-encrypted dotenv (if sops is installed)
#   use_op_env API_TOKEN op://Dev/api/token   # 1Password CLI (if op is installed)
#
# Plaintext never touches the disk: it goes from the decrypting process to
# direnv's own dotenv parser (values are data, never executed), and the
# variables live only in the shell of that directory. Edit with `dotfiles secrets edit`.

# _dotfiles_secrets_load <description> <command...> — parse the command's
# dotenv output into the environment; fail closed on any error.
_dotfiles_secrets_load() {
  local what=$1 out
  shift
  local parsed
  if ! out=$("$@"); then
    log_error "$what: could not decrypt — nothing loaded"
    return 1
  fi
  # direnv's dotenv parser: values stay data. A line it rejects (an unquoted
  # $( ), a stray quote) loads nothing at all, and says so.
  if ! parsed=$("${direnv:-direnv}" dotenv bash <(printf '%s\n' "$out") 2>/dev/null); then
    log_error "$what: the decrypted file is not valid dotenv (NAME=value; quote values with \$ or spaces) — nothing loaded"
    return 1
  fi
  eval "$parsed"
}

use_age_env() {
  local f=${1:-.env.age} id=${AGE_ENV_IDENTITY:-${XDG_CONFIG_HOME:-$HOME/.config}/age/keys.txt}
  [[ -f $f ]] || {
    log_error "use_age_env: $f not found"
    return 1
  }
  watch_file "$f"
  has age || {
    log_error "use_age_env: age is not installed (sudo apt install age)"
    return 1
  }
  _dotfiles_secrets_load "use_age_env $f" age --decrypt --identity "$id" "$f"
}

use_sops_env() {
  local f=${1:-.env.sops}
  [[ -f $f ]] || {
    log_error "use_sops_env: $f not found"
    return 1
  }
  watch_file "$f"
  has sops || {
    log_error "use_sops_env: sops is not installed"
    return 1
  }
  _dotfiles_secrets_load "use_sops_env $f" sops --decrypt --output-type dotenv "$f"
}

# use_op_env NAME op://vault/item/field — one variable from 1Password.
use_op_env() {
  local name=$1 ref=$2 val
  [[ $name =~ ^[A-Za-z_][A-Za-z0-9_]*$ && $ref == op://* ]] || {
    log_error "use_op_env: usage: use_op_env NAME op://vault/item/field"
    return 1
  }
  has op || {
    log_error "use_op_env: the 1Password CLI (op) is not installed"
    return 1
  }
  val=$(op read --no-newline "$ref") || {
    log_error "use_op_env: could not read $ref — $name not set"
    return 1
  }
  export "$name=$val"
}
