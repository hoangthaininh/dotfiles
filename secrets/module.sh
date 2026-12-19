# shellcheck shell=bash
# shellcheck disable=SC2016  # the probe text and the bash -c script are literal on purpose
# Module: secrets — per-directory secrets without plaintext on disk.
# See docs/secrets.md and docs/adr/0027.
#
#   ~/.config/direnv/lib/dotfiles-secrets.sh → symlink to secrets/direnv-lib.sh
#                                              (use_age_env, use_sops_env, use_op_env)
#   `dotfiles secrets init|edit|recipients` runs secrets/age-env (ADR 0047)
#   ~/.config/age/                             700; keys.txt (your identity) must be 600

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="Secrets: age-encrypted .env files loaded by direnv, never written in plaintext"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(direnv age)
# shellcheck disable=SC2034  # read by ./install --deps on macOS
MODULE_DEPS_BREW=(direnv age)

SECRETS_AGE_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/age

module_install() {
  link "$DOTFILES/secrets/direnv-lib.sh" "$HOME/.config/direnv/lib/dotfiles-secrets.sh"
  # Retired command (ADR 0047): `dotfiles secrets` does what it did.
  retire_link "$HOME/.local/bin/age-env" "$DOTFILES/bin/age-env"
  ensure_dir "$SECRETS_AGE_DIR" 700
}

module_doctor() {
  # shellcheck source=../lib/check.sh
  source "$DOTFILES/lib/check.sh"
  local lib=$HOME/.config/direnv/lib/dotfiles-secrets.sh id=$SECRETS_AGE_DIR/keys.txt t out
  sec "secrets"
  if [[ -L $lib && -r $lib ]]; then pass "direnv loads the secrets helpers ($(tildify "$lib"))"; else fail "$(tildify "$lib") missing — ./install secrets"; fi
  if [[ -f $id ]]; then
    if [[ $(file_mode "$id") == 600 ]]; then pass "age identity is 600"; else fail "$(tildify "$id") is $(file_mode "$id") — chmod 600 $(tildify "$id")"; fi
  else
    info "no age identity yet — dotfiles secrets init (only needed to use encrypted .env files)"
  fi
  if ! command -v age >/dev/null || ! command -v direnv >/dev/null; then
    if [[ -z ${DOCTOR_SKIP_DEPS:-} ]]; then warn "age or direnv not installed — $(pkg_hint age direnv)"; else info "age/direnv not installed — round trip skipped"; fi
    check_result
    return
  fi
  # Round trip, the way direnv runs it: an encrypted dotenv file becomes
  # variables, with values kept literal (never executed), and no plaintext file.
  t=$(mktemp -d)
  age-keygen -o "$t/key" 2>/dev/null
  printf 'DOTFILES_PROBE=ok\nDOTFILES_PROBE_LIT="$(touch %s/executed)"\n' "$t" \
    | age --encrypt -R <(age-keygen -y "$t/key") -o "$t/.env.age"
  out=$(cd "$t" && AGE_ENV_IDENTITY=$t/key bash -c '
    direnv=$(command -v direnv)
    log_error() { echo "ERR: $*" >&2; }
    watch_file() { :; }
    has() { command -v "$1" >/dev/null; }
    source "$1"
    use_age_env && printf "%s|%s" "${DOTFILES_PROBE:-}" "${DOTFILES_PROBE_LIT:-}"' _ "$lib" 2>&1)
  if [[ $out == "ok|\$(touch $t/executed)" && ! -e $t/executed ]]; then
    pass "use_age_env loads an encrypted .env, values literal"
  else
    fail "use_age_env round trip: '${out//$'\n'/ | }'"
  fi
  if [[ -z $(find "$t" -newer "$t/.env.age" -type f ! -name key) ]]; then pass "no plaintext written while loading"; else fail "plaintext file written while loading: $(find "$t" -newer "$t/.env.age" -type f | sed 's|.*/||' | paste -sd' ' -)"; fi
  rm -rf "$t"
  check_result
}
