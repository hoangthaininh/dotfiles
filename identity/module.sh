# shellcheck shell=bash
# Module: identity — one registry entry per identity generates, consistently:
#   ~/.ssh/config.d/10-forges.conf             every forge: pinned host keys only
#   ~/.ssh/config.d/20-identity-<id>.conf      ssh route (tag -> key)
#   ~/.config/git/identity/<id>.gitconfig      email, signing key, sshCommand, URL rewrites, extras
#   ~/.config/git/identities.gitconfig         includeIf gitdir:<dir>/ -> identity file
#   ~/.config/git/allowed_signers              email <-> public key
#   ~/.config/dotfiles/identities.tsv          directory -> identity -> GitHub login (tools outside git)
#   ~/.local/bin/gh                            -> bin/gh-identity while gh is installed (ADR 0018)
# Invariant: the key that pushes == the key that signs == the key on record
# for that email. See docs/ssh-git.md and docs/adr/0002, 0003, 0004, 0013.

# shellcheck disable=SC2034  # read by ./install --list
MODULE_DESC="Per-directory identities: email, SSH key route, signing key, allowed signers"
# shellcheck disable=SC2034  # read by ./install --list
MODULE_DEPS=(git openssh-client gh) # gh: optional, see bin/gh-identity
# shellcheck disable=SC2034  # read by ./install --deps on macOS
MODULE_DEPS_BREW=(gh) # git: the Xcode command line tools; ssh: macOS's own

# id -> registry file, from every profile layer (lib/profile.sh, ADR 0026);
# filled by _identity_load. PINNED_SRC: the merged pinned host keys.
declare -A IDENTITY_FILE=()
PINNED_SRC=

_identity_load() {
  local f
  local -a files
  profile_list files 'identity/*.conf'
  for f in "${files[@]}"; do IDENTITY_FILE[$(basename "$f" .conf)]=$f; done
  PINNED_SRC=$(mktemp)
  profile_pinned >"$PINNED_SRC"
}

# Keys a registry file may NOT set outside [identity]: they carry the invariant
# (author.* and committer.* win over user.email in a commit).
IDENTITY_RESERVED_RE='^(dotfiles\..*|user\..*|author\..*|committer\..*|core\.sshcommand|credential\..*|include\..*|includeif\..*|url\..*|gpg\..*)$'

_reg() { git config -f "$1" --get "identity.$2" 2>/dev/null || true; }
_reg_all() { git config -f "$1" --get-all "identity.$2" 2>/dev/null || true; }
_email_var() { printf 'EMAIL_%s' "$(tr 'a-z-' 'A-Z_' <<<"$1")"; }
_expand() { printf '%s' "${1/#\~/$HOME}"; }

_identity_ids() {
  ((${#IDENTITY_FILE[@]})) || return 0
  printf '%s\n' "${!IDENTITY_FILE[@]}" | sort
}

# Extra git settings: every key outside [identity], as "key<TAB>value" lines.
# (A bare boolean key such as "[core] bare" is listed without "=": it means true.)
_identity_extras() {
  git config -f "$1" --list 2>/dev/null | awk '{
    i = index($0, "=")
    if (i == 0) { k = $0; v = "true" } else { k = substr($0, 1, i - 1); v = substr($0, i + 1) }
    if (k !~ /^identity\./) print k "\t" v
  }'
}

# Reject a registry that would break an invariant — before writing anything.
_identity_validate() {
  local id f k tag dir key forge tags=" " dirs=$'\n' folded=$'\n' lower extra_key
  for id; do
    f=${IDENTITY_FILE[$id]}
    valid_identity_id "$id" || die "identity '$id': the file name (the id) must be 2–32 characters of a-z 0-9 -, start with a letter, not end with -, and not be a reserved word"
    git config -f "$f" --list >/dev/null 2>&1 || die "$f: invalid git-config syntax"
    for k in dir name key forge; do
      [[ -n $(_reg "$f" "$k") ]] || die "identity '$id': identity.$k is required"
    done
    for k in name key tag github email passphrase; do
      # Count values, not lines: a value may itself contain a newline.
      (($(git config -f "$f" -z --get-all "identity.$k" 2>/dev/null | tr -cd '\0' | wc -c) <= 1)) || die "identity '$id': identity.$k may appear only once"
    done
    k=$(_reg "$f" github)
    if [[ -n $k ]]; then
      valid_github_login "$k" || die "identity '$id': github '$k' is not a valid GitHub login"
      grep -qx github.com < <(_reg_all "$f" forge) || die "identity '$id': github is set but github.com is not one of its forges"
    fi
    while IFS= read -r dir; do
      # shellcheck disable=SC2088  # matching a literal "~/" prefix on purpose
      [[ $dir == '~/'* || $dir == /* ]] || die "identity '$id': dir '$dir' must start with ~/ or /"
      no_dot_components "$dir" || die "identity '$id': dir '$dir' must not contain . or .. components"
      # It is spliced into [includeIf "gitdir:<dir>/"] and identities.tsv.
      safe_path_chars "$dir" || die "identity '$id': dir '$dir' must not contain quotes, backslashes or control characters"
      dir=$(_expand "${dir%/}")
      [[ $dirs != *$'\n'"$dir"$'\n'* ]] || die "identity '$id': dir '$dir' is already claimed by another identity"
      # Differing only in case: ONE directory on a disk that ignores case
      # (macOS), refused everywhere since a profile is shared (ADR 0045).
      # Compared expanded, so ~/x and $HOME/X meet.
      lower=$(LC_ALL=C tr '[:upper:]' '[:lower:]' <<<"$dir")
      [[ $folded != *$'\n'"$lower"$'\n'* ]] || die "identity '$id': dir '$dir' differs only in case from another identity's: on macOS they are one directory — use one spelling"
      dirs+="$dir"$'\n' folded+="$lower"$'\n'
    done < <(_reg_all "$f" dir)
    k=$(_reg "$f" passphrase)
    [[ -z $k ]] || valid_passphrase_policy "$k" || die "identity '$id': passphrase must be 'required' or 'optional' (absent means required), not '$k'"
    k=$(_reg "$f" email)
    [[ -z $k ]] || valid_email "$k" || die "identity '$id': email '$k' is not an e-mail address"
    k=$(_reg "$f" name)
    no_control_chars "$k" || die "identity '$id': name must not contain control characters (newline, tab, …)"
    key=$(_reg "$f" key)
    valid_key_name "$key" || die "identity '$id': key '$key' must be a file name in ~/.ssh (letters, digits, . _ -), not a path"
    while IFS= read -r k; do
      valid_org "$k" || die "identity '$id': org '$k' is not a valid organisation or group name"
    done < <(_reg_all "$f" org)
    case $key in
      id_rsa | id_ecdsa | id_ecdsa_sk | id_ed25519 | id_ed25519_sk)
        die "identity '$id': key '$key' is an OpenSSH default name — ssh would offer it as a fallback (ADR 0003)"
        ;;
      *) ;;
    esac
    while IFS= read -r forge; do
      valid_hostname "$forge" || die "identity '$id': invalid forge host '$forge'"
      ssh-keygen -F "$forge" -f "$PINNED_SRC" >/dev/null 2>&1 \
        || die "identity '$id': forge '$forge' has no pinned host key in ssh/known_hosts.pinned or a profile's (docs/ssh-git.md: Pin a forge)"
    done < <(_reg_all "$f" forge)
    while IFS=$'\t' read -r extra_key _; do
      [[ -z $extra_key || ! $extra_key =~ $IDENTITY_RESERVED_RE ]] \
        || die "identity '$id': '$extra_key' is managed by the registry and cannot be overridden"
    done < <(_identity_extras "$f")
    tag=$(_reg "$f" tag)
    [[ -z $tag ]] || valid_slug "$tag" || die "identity '$id': tag must match [a-z0-9-]"
    # The effective tag (its id when it names none) selects its key: unique.
    tag=$(_identity_tag "$id")
    [[ $tags != *" $tag "* ]] || die "identity '$id': tag '$tag' is already used by another identity (an identity without a tag is tagged with its id)"
    tags+="$tag "
  done
}

# _identity_tag <id> — the identity's ssh tag: its `tag` field, else its id (ADR 0048).
_identity_tag() {
  local t
  t=$(_reg "${IDENTITY_FILE[$1]}" tag)
  printf '%s' "${t:-$1}"
}

# _identity_roles <id…> — from PRIMARY_IDENTITY (local.env, ADR 0048), set
#   PRIMARY  the identity used outside every identity directory; empty: none
#   ROUTE    the identity that owns the plain route (`ssh <forge>`, no tag); empty: none
# Unset keeps the behaviour from before ADR 0048 (no fallback; the profile's one
# identity without a tag owns the plain route), with a warning.
PRIMARY='' ROUTE=''
_identity_roles() {
  local v=${PRIMARY_IDENTITY:-} id
  local -a untagged=()
  PRIMARY='' ROUTE=''
  case $v in
    none) ;;
    '')
      for id; do [[ -n $(_reg "${IDENTITY_FILE[$id]}" tag) ]] || untagged+=("$id"); done
      ((${#untagged[@]} != 1)) || ROUTE=${untagged[0]}
      log_warn "PRIMARY_IDENTITY is not set: outside every identity directory nothing can commit. Choose this machine's identity: dotfiles identity primary <id>|none (ADR 0048)"
      ((${#untagged[@]} <= 1)) || log_warn "several identities have no tag (${untagged[*]}): none owns the plain route (ssh <forge> without a tag) until PRIMARY_IDENTITY is set"
      ;;
    *)
      valid_identity_id "$v" && [[ -n ${IDENTITY_FILE[$v]:-} ]] \
        || die "PRIMARY_IDENTITY='$v' is not an identity of the profile: one of $(printf '%s ' "$@")or none (dotfiles identity primary)"
      PRIMARY=$v ROUTE=$v
      ;;
  esac
}

# _identity_owners <id> — the owners (organisations, GitHub login) the identity
# declares, one per line: what its guard recognises in a remote URL.
_identity_owners() {
  local f=${IDENTITY_FILE[$1]}
  {
    _reg_all "$f" org
    _reg "$f" github
  } | grep -v '^$' || true
}

# _ci <text> — a wildmatch pattern matching <text> in any case: Acme → [aA][cC][mM][eE].
_ci() {
  local LC_ALL=C c u l r='' i
  for ((i = 0; i < ${#1}; i++)); do
    c=${1:i:1}
    if [[ $c == [a-zA-Z] ]]; then
      u=$(tr '[:lower:]' '[:upper:]' <<<"$c") l=$(tr '[:upper:]' '[:lower:]' <<<"$c")
      r+="[$l$u]"
    else r+=$c; fi
  done
  printf '%s' "$r"
}

# _identity_guard <id> <outdir> — a repository whose remote belongs to <id> but
# lies outside its directories must not commit as the primary (ADR 0048):
# write guard-<id>.gitconfig and append its includeIf lines to guards.part.
# Owners the primary declares too are left out: such a repository may be either's.
# Two patterns per forge and owner, in any case: every URL scheme with any user
# and port (ssh://, git+ssh://, https://user@, http://), and the scp form with
# or without a user (git@host:owner/, host:owner/).
_identity_guard() {
  local id=$1 out=$2 f=${IDENTITY_FILE[$1]} forge owner dir mine h o g=$2/guard-$1.gitconfig n=0
  local -a forges
  mine=$'\n'$(_identity_owners "$PRIMARY" | LC_ALL=C tr '[:upper:]' '[:lower:]')$'\n'
  mapfile -t forges < <(_reg_all "$f" forge)
  dir=$(_reg "$f" dir)
  while IFS= read -r owner; do
    [[ $mine != *$'\n'"$(LC_ALL=C tr '[:upper:]' '[:lower:]' <<<"$owner")"$'\n'* ]] || continue
    for forge in "${forges[@]}"; do
      # A GitHub login names repositories on github.com only.
      [[ $owner != "$(_reg "$f" github)" || $forge == github.com ]] || continue
      h=$(_ci "$forge") o=$(_ci "$owner")
      # Also with the path written with a leading slash (git@host:/owner/,
      # https://host//owner/): the forges accept both.
      printf '[includeIf "hasconfig:remote.*.url:%s"]\n\tpath = ~/.config/git/guard/%s.gitconfig\n' \
        "*://*$h*/$o/**" "$id" "*://*$h*//$o/**" "$id" "*$h:$o/**" "$id" "*$h:/$o/**" "$id" >>"$out/guards.part"
      n=$((n + 1))
    done
  done < <(_identity_owners "$id")
  ((n)) || return 0
  generated_header "$(profile_rel "$f")" >"$g"
  printf '# A repository of identity %s outside its directories: no commit, no key,\n' "$id" >>"$g"
  printf '# and never the primary identity'\''s name or e-mail (ADR 0048).\n' >>"$g"
  git config -f "$g" user.name "blocked: a repository of identity $id"
  git config -f "$g" user.email "$id.repository-outside-its-directory@blocked.invalid"
  git config -f "$g" user.signingkey "/dotfiles-blocked/this-repository-belongs-to-identity-$id--move-it-under-$dir"
  # A tag no identity can have (a tag is [a-z0-9-]): no route, no key.
  git config -f "$g" core.sshCommand "ssh -P dotfiles.blocked"
  git config -f "$g" credential.helper ""
  git config -f "$g" dotfiles.identity ""
  git config -f "$g" dotfiles.github ""
  git config -f "$g" dotfiles.scope blocked
  git config -f "$g" dotfiles.blocked "$id"
  echo "$id" >>"$out/guarded"
}

# _identity_primary_file <outdir> — primary.gitconfig: what the primary identity
# gives every repository outside the directories. Its identity only (name,
# e-mail, signing key, tag, account) and its HTTPS push rewrites: not its
# organisations' rewrites nor its extra settings, which stay in its directories.
_identity_primary_file() {
  local out=$1 g=$1/primary.gitconfig src=$1/$PRIMARY.gitconfig k forge
  generated_header "$(profile_rel "${IDENTITY_FILE[$PRIMARY]}") + PRIMARY_IDENTITY" >"$g"
  printf '# This machine'\''s primary identity, for every repository outside the\n# identity directories (ADR 0048).\n' >>"$g"
  for k in user.name user.email user.signingkey core.sshCommand dotfiles.identity dotfiles.github dotfiles.blocked; do
    git config -f "$g" "$k" "$(git config -f "$src" --get "$k")"
  done
  git config -f "$g" dotfiles.scope primary
  while IFS= read -r forge; do
    git config -f "$g" "url.git@$forge:.pushInsteadOf" "https://$forge/"
  done < <(_reg_all "${IDENTITY_FILE[$PRIMARY]}" forge)
}

# _identity_generate <id> <outdir> — write <id>.gitconfig and <id>.ssh.conf,
# append "<depth>\t<dir>\t<id>" rows to includes.tsv and a line to allowed_signers.
_identity_generate() {
  local id=$1 out=$2 f=${IDENTITY_FILE[$1]} src
  src=$(profile_rel "${IDENTITY_FILE[$1]}")
  local dir name key tag github var email forge org pub forges_csv extra_key extra_val
  local -a forges orgs
  name=$(_reg "$f" name)
  key=$(_reg "$f" key)
  tag=$(_identity_tag "$id")
  github=$(_reg "$f" github)
  mapfile -t forges < <(_reg_all "$f" forge)
  mapfile -t orgs < <(_reg_all "$f" org)
  forges_csv=$(
    IFS=,
    printf '%s' "${forges[*]}"
  )
  var=$(_email_var "$id")
  # The machine's local.env (or the environment) wins; otherwise the profile's
  # own identity.email (ADR 0035); otherwise ask, or fail closed.
  if [[ -z ${!var:-} && -n $(_reg "$f" email) ]]; then
    printf -v "$var" '%s' "$(_reg "$f" email)"
    export "${var?}"
  fi
  require_var "$var"
  email=${!var}

  # A newline in a value (it may come from the environment, which wins over
  # local.env) would inject config lines, e.g. a [core] sshCommand.
  valid_email "$email" || die "$var='$email' is not an e-mail address (identity '$id')"

  # -- git identity file --
  # Values are written by git itself: it quotes and escapes them (a '#' or '"'
  # written raw would cut the value short, or make every git command fail).
  # Sections are new each time, so the comments stay where they are printed.
  local g=$out/$id.gitconfig
  generated_header "$src" >"$g"
  git config -f "$g" user.name "$name"
  git config -f "$g" user.email "$email"
  # shellcheck disable=SC2088  # git expands this "~/" itself
  git config -f "$g" user.signingkey "~/.ssh/$key.pub"
  # Which identity a repository resolves to, for tools (the prompt) and the doctor.
  git config -f "$g" dotfiles.identity "$id"
  # The GitHub account gh uses in these directories (bin/gh-identity, ADR 0018).
  # Written even when empty: an identity nested in another's directory must
  # not inherit that identity's account through the earlier include.
  git config -f "$g" dotfiles.github "$github"
  # Where this identity applies: its directories (the primary's fallback and the
  # guards say otherwise in identities.gitconfig), and no guard (ADR 0048).
  git config -f "$g" dotfiles.scope directory
  git config -f "$g" dotfiles.blocked ""
  # Every identity carries its tag, so none inherits another's (the fallback's,
  # a parent directory's): the key follows the directory (ADR 0003, 0048).
  printf '# Every git ssh operation in this identity'\''s directories carries tag "%s" -> ssh picks %s.\n' "$tag" "$key" >>"$g"
  git config -f "$g" core.sshCommand "ssh -P $tag"
  if [[ $id != "$ROUTE" ]]; then
    printf '# Never let a global credential helper authenticate HTTPS as another identity.\n' >>"$g"
    git config -f "$g" credential.helper ""
  fi
  for forge in "${forges[@]}"; do
    # The organisation's HTTPS URLs become SSH; the key still comes from the
    # directory (core.sshCommand tag), never from the URL (ADR 0023).
    for org in "${orgs[@]}"; do
      git config -f "$g" "url.git@$forge:$org/.insteadOf" "https://$forge/$org/"
    done
    git config -f "$g" "url.git@$forge:.pushInsteadOf" "https://$forge/"
  done
  # Extras: any section other than [identity] in the registry file, verbatim,
  # in their own block (not merged into the sections above).
  if [[ -n $(_identity_extras "$f") ]]; then
    printf '# Extra settings from the registry entry:\n' >>"$g"
    while IFS=$'\t' read -r extra_key extra_val; do
      git config -f "$out/$id.extra" --add "$extra_key" "$extra_val"
    done < <(_identity_extras "$f")
    cat "$out/$id.extra" >>"$g"
  fi

  # -- ssh route (absolute paths: ssh expands ~ from passwd, not $HOME) --
  {
    generated_header "$src"
    # No "<forge>-<tag>" alias: an alias would let a URL choose the key and
    # would escape the forge's pinned host keys (ADR 0023).
    printf 'Match host %s tagged %s\n' "$forges_csv" "$tag"
    printf '    User git\n    IdentityFile %s/.ssh/%s\n' "$HOME" "$key"
    if [[ $id == "$ROUTE" ]]; then
      printf '# The plain route (no tag), owned by this machine'\''s primary identity: only\n'
      printf '# for the real forge name and only without any tag (ADR 0048).\n'
      # `?*`, not `*`: OpenSSH before 10 compares a missing tag as "", which
      # `*` matches — `!tagged *` would then never match there (ADR 0046).
      printf 'Match host %s originalhost %s !tagged ?*\n' "$forges_csv" "$forges_csv"
      printf '    User git\n    IdentityFile %s/.ssh/%s\n' "$HOME" "$key"
    fi
  } >"$out/$id.ssh.conf"

  # -- includeIf rows; sorted by depth later so the most specific dir wins --
  while IFS= read -r dir; do
    dir=${dir%/}
    printf '%s\t%s\t%s\n' "$(($(tr -cd / <<<"$(_expand "$dir")" | wc -c)))" "$dir" "$id" >>"$out/includes.tsv"
  done < <(_reg_all "$f" dir)

  printf '%s\n' "${forges[@]}" >>"$out/forges"

  # -- allowed signers --
  pub=$HOME/.ssh/$key.pub
  if [[ -r $pub ]]; then
    printf '%s namespaces="git" %s\n' "$email" "$(cut -d' ' -f1,2 "$pub")" >>"$out/allowed_signers"
  else
    log_warn "identity '$id': $(tildify "$pub") missing — create it, then re-run ./install:"
    log_warn "  ssh-keygen -t ed25519 -a 100 -C \"\$$var\" -f ~/.ssh/$key"
  fi
}

module_install() {
  local id out dir f depth forges_csv history=$HOME/.config/git/allowed_signers.history
  local -a ids
  _identity_load
  mapfile -t ids < <(_identity_ids)
  ((${#ids[@]})) || die "no identities in the profile (identity/*.conf in: $(profile_dirs | tr '\n' ' '))"
  _identity_validate "${ids[@]}"
  _identity_roles "${ids[@]}"

  out=$(mktemp -d)
  # shellcheck disable=SC2064  # expand now: $out is local
  trap "rm -rf '$out'" EXIT
  : >"$out/includes.tsv"
  : >"$out/forges"
  : >"$out/guards.part"
  : >"$out/guarded"
  generated_header "the profile's identity/*.conf + $(tildify "$history")" >"$out/allowed_signers"
  for id in "${ids[@]}"; do _identity_generate "$id" "$out"; done
  # Rotated/retired keys (with valid-before=...) keep old signatures verifiable.
  [[ -f $history ]] && cat "$history" >>"$out/allowed_signers"

  # macOS: git sees a directory with the case the disk keeps, whatever was
  # typed; the condition must match it whatever case the profile wrote.
  local cond=gitdir
  [[ $_PLATFORM_OS != darwin ]] || cond=gitdir/i

  # identities.gitconfig, in three parts; git applies later entries over
  # earlier ones (ADR 0048):
  #   1. the primary identity, in every repository (absent without one);
  #   2. guards: another identity's repository, outside its directories, stops;
  #   3. the directories, shallowest first, so the MOST SPECIFIC one wins —
  #      over the primary and the guards too, never by registry file order.
  {
    generated_header "the profile's identity/*.conf + PRIMARY_IDENTITY in $(tildify "$DOTFILES_LOCAL_ENV")"
    printf '[dotfiles]\n'
    [[ -z ${PRIMARY_IDENTITY:-} ]] || printf '\tprimary = %s\n' "${PRIMARY:-none}"
    printf '\troute = %s\n' "$ROUTE"
  } >"$out/head.part"
  : >"$out/primary.part"
  if [[ -n $PRIMARY ]]; then
    for id in "${ids[@]}"; do [[ $id == "$PRIMARY" ]] || _identity_guard "$id" "$out"; done
    _identity_primary_file "$out"
    # Every repository ("gitdir:/"), and nothing outside a repository: a tool
    # that reads user.email in a client's directory before `git init` (npm
    # init, cargo new) must not get the primary's e-mail.
    {
      printf '# This machine'\''s primary identity: every repository, wherever it is,\n# unless a guard or a directory below says otherwise.\n'
      printf '[includeIf "%s:/"]\n\tpath = ~/.config/git/primary.gitconfig\n' "$cond"
    } >"$out/primary.part"
  fi
  if [[ -s $out/guards.part ]]; then
    { printf '# Guards: a repository of another identity, outside its directories.\n' && cat "$out/guards.part"; } >"$out/guards.tmp"
    mv "$out/guards.tmp" "$out/guards.part"
  fi
  {
    printf '# Directories, ordered by depth: a nested directory overrides its parent.\n'
    sort -t$'\t' -k1,1n -k2,2 "$out/includes.tsv" | while IFS=$'\t' read -r depth dir id; do
      printf '[includeIf "%s:%s/"]\n\tpath = ~/.config/git/identity/%s.gitconfig\n' "$cond" "$dir" "$id"
    done
  } >"$out/dirs.part"
  cat "$out/head.part" "$out/primary.part" "$out/guards.part" "$out/dirs.part" >"$out/identities.gitconfig"

  # The same directory → identity mapping for tools that run OUTSIDE a git
  # repository (bin/gh-identity before a clone). Most specific directory last;
  # the primary, if any, as "/": every directory no other row claims.
  {
    generated_header "the profile's identity/*.conf"
    printf '# directory<TAB>identity<TAB>GitHub login (empty: none) — for tools outside git (ADR 0018, 0048)\n'
    [[ -z $PRIMARY ]] || printf '/\t%s\t%s\n' "$PRIMARY" "$(_reg "${IDENTITY_FILE[$PRIMARY]}" github)"
    sort -t$'\t' -k1,1n -k2,2 "$out/includes.tsv" | while IFS=$'\t' read -r depth dir id; do
      printf '%s\t%s\t%s\n' "$(_expand "${dir%/}")" "$id" "$(_reg "${IDENTITY_FILE[$id]}" github)"
    done
  } >"$out/identities.tsv"

  # Every forge any identity uses: host keys come ONLY from the pinned file (ADR 0007).
  forges_csv=$(sort -u "$out/forges" | paste -sd, -)
  {
    generated_header "the profile's identity/*.conf (forge list) + pinned host keys"
    printf 'Match host %s\n' "$forges_csv"
    printf '    StrictHostKeyChecking yes\n'
    printf '    UserKnownHostsFile %s/.ssh/known_hosts.pinned\n' "$HOME"
    printf '    UpdateHostKeys no\n'
  } >"$out/forges.ssh.conf"

  ensure_dir "$HOME/.ssh/config.d" 700
  ensure_dir "$HOME/.config/git/identity"
  ensure_dir "$HOME/.config/git/guard"
  put_file "$out/forges.ssh.conf" "$HOME/.ssh/config.d/10-forges.conf" 600
  put_file "$out/identities.gitconfig" "$HOME/.config/git/identities.gitconfig" 644
  put_file "$out/allowed_signers" "$HOME/.config/git/allowed_signers" 644
  put_file "$out/identities.tsv" "$HOME/.config/dotfiles/identities.tsv" 644
  for id in "${ids[@]}"; do
    put_file "$out/$id.gitconfig" "$HOME/.config/git/identity/$id.gitconfig" 644
    put_file "$out/$id.ssh.conf" "$HOME/.ssh/config.d/20-identity-$id.conf" 600
  done
  if [[ -n $PRIMARY ]]; then
    put_file "$out/primary.gitconfig" "$HOME/.config/git/primary.gitconfig" 644
  elif [[ -e $HOME/.config/git/primary.gitconfig ]]; then
    remove_file "$HOME/.config/git/primary.gitconfig"
  fi
  while IFS= read -r id; do
    put_file "$out/guard-$id.gitconfig" "$HOME/.config/git/guard/$id.gitconfig" 644
  done <"$out/guarded"
  cut -f2 "$out/includes.tsv" | while IFS= read -r dir; do ensure_dir "$(_expand "$dir")"; done

  # Offboarding: generated files whose registry entry is gone are removed.
  for f in "$HOME"/.config/git/identity/*.gitconfig "$HOME"/.ssh/config.d/20-identity-*.conf; do
    [[ -e $f ]] || continue
    id=$(basename "$f")
    id=${id#20-identity-}
    id=${id%.gitconfig}
    id=${id%.conf}
    [[ -n ${IDENTITY_FILE[$id]:-} ]] || remove_file "$f"
  done
  # Guards no longer generated (the identity left, or the primary changed).
  for f in "$HOME"/.config/git/guard/*.gitconfig; do
    [[ -e $f ]] || continue
    grep -qxF "$(basename "$f" .gitconfig)" "$out/guarded" || remove_file "$f"
  done

  # Retired command (ADR 0047): `dotfiles doctor identity` does what it did.
  retire_link "$HOME/.local/bin/git-ssh-doctor" "$DOTFILES/bin/git-ssh-doctor"
  link "$DOTFILES/bin/dotfiles" "$HOME/.local/bin/dotfiles"
  _identity_gh_wrapper
}

# The real gh: the first `gh` on PATH that is not the wrapper.
_identity_real_gh() {
  local d c self
  local -a ds
  self=$(readlink -f -- "$DOTFILES/bin/gh-identity")
  IFS=: read -ra ds <<<"${PATH:-}"
  for d in "${ds[@]}"; do
    [[ $d == /* ]] || continue # never ./gh from the current directory
    c=$d/gh
    if [[ -x $c && ! -d $c && $(readlink -f -- "$c") != "$self" ]]; then
      printf '%s\n' "$c"
      return 0
    fi
  done
  return 1
}

# ~/.local/bin/gh → bin/gh-identity while a real gh is installed (ADR 0018).
_identity_gh_wrapper() {
  local w=$HOME/.local/bin/gh src=$DOTFILES/bin/gh-identity
  if [[ -e $w && ! -L $w ]]; then
    log_warn "$(tildify "$w") is a real gh binary: per-directory GitHub accounts are disabled (install gh with apt instead)"
    return 0
  fi
  if _identity_real_gh >/dev/null; then
    link "$src" "$w"
  elif [[ -L $w && $(readlink "$w") == "$src" ]]; then
    remove_file "$w" # gh was uninstalled
  fi
}

module_doctor() {
  "$DOTFILES/identity/doctor" "$@"
}
