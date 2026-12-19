# shellcheck shell=bash
# Input validation: the ONE definition of each rule (ADR 0029). Every caller —
# the registry, host templates, local.env, PROFILE_PATH, rendered values, the
# module list — uses these predicates instead of its own regex. Predicates
# only answer (exit status); callers decide the message.
#
# Regexes run in the C locale: in a UTF-8 locale bash's [a-z] follows the
# locale's collation and accepts letters such as "á" (ADR 0029).

# A lowercase name: identities, tags, host templates, modules.
valid_slug() {
  local LC_ALL=C
  [[ $1 =~ ^[a-z0-9][a-z0-9-]*$ ]]
}

# An identity id (its file name, its tag, its EMAIL_<ID>, shown in the prompt):
# 2–32 characters, starts with a letter, no trailing hyphen, not a reserved word.
valid_identity_id() {
  local LC_ALL=C
  [[ $1 =~ ^[a-z][a-z0-9-]{0,30}[a-z0-9]$ ]] || return 1
  case $1 in default | none | all | root | profile | engine) return 1 ;; *) return 0 ;; esac
}

# A registry passphrase policy value (absent means required, ADR 0035).
valid_passphrase_policy() { [[ $1 == required || $1 == optional ]]; }

# A GitHub login: 1–39 characters, alphanumerics and inner hyphens.
valid_github_login() {
  local LC_ALL=C
  [[ $1 =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,37}[A-Za-z0-9])?$ ]]
}

# A hostname as written in ssh config and git URLs (lowercase).
valid_hostname() {
  local LC_ALL=C
  [[ $1 =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]]
}

# An e-mail address: one @, no whitespace or control characters around it.
valid_email() {
  local LC_ALL=C
  [[ $1 =~ ^[^@[:space:][:cntrl:]]+@[^@[:space:][:cntrl:]]+$ ]]
}

# A key file name in ~/.ssh: a plain file name, never a path.
valid_key_name() {
  local LC_ALL=C
  [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
}

# An organisation or group on a forge, GitLab subgroups included (a/b/c).
valid_org() {
  local LC_ALL=C
  [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*(/[A-Za-z0-9][A-Za-z0-9._-]*)*$ ]]
}

# A local.env / template variable name.
valid_env_name() {
  local LC_ALL=C
  [[ $1 =~ ^[A-Z][A-Z0-9_]*$ ]]
}

# Text that can be spliced into a generated file without adding lines or
# escape sequences: no control characters (newline, tab, ESC, …).
no_control_chars() { [[ $1 != *[[:cntrl:]]* ]]; }

# A path without "." or ".." components (it means what it says).
no_dot_components() { [[ /$1/ != */../* && /$1/ != */./* ]]; }

# Path characters safe to splice into git config ([includeIf "gitdir:…"]),
# ssh config and TSV files: no quotes, backslashes or control characters.
safe_path_chars() { [[ $1 != *[\"\\[:cntrl:]]* ]]; }

# A path under the user's control: ~/… or absolute, no . or .., safe characters.
# shellcheck disable=SC2088  # matching a literal "~/" prefix on purpose
valid_home_path() {
  [[ $1 == '~/'* || $1 == /* ]] && no_dot_components "$1" && safe_path_chars "$1"
}

# A file a profile layer adds to shell, tmux or git config (ADR 0040): a
# plain name, e.g. 10-aliases.zsh.
valid_layer_file_name() {
  local LC_ALL=C
  [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
}

# A path written inside single quotes in generated zsh or tmux config: letters,
# digits, space and / . _ + @ - only (no quote, $, backslash or control
# character can change what it means).
quotable_path() {
  local LC_ALL=C
  [[ $1 =~ ^[A-Za-z0-9/._+@\ -]+$ ]]
}
