# markdownlint (mdl) style for this repository — `make lint-docs`.
all
# One sentence per line (docs/conventions.md): lines are as long as sentences.
exclude_rule 'MD013'
# Numbered steps are numbered 1, 2, 3 (copy-pasteable, readable as plain text).
rule 'MD029', style: :ordered
# Nested lists are indented by two spaces.
rule 'MD007', indent: 2
# CHANGELOG repeats "Added", "Fixed"… under every version.
rule 'MD024', allow_different_nesting: true
# Registry examples are git-config files, whose indentation is a tab.
rule 'MD010', ignore_code_blocks: true
