# Shell options. EXTENDED_GLOB stays off on purpose: it makes `^` and `#`
# special, so everyday commands such as `git reset HEAD^` would fail.
setopt AUTO_CD               # a bare directory name cds into it
setopt INTERACTIVE_COMMENTS  # allow `# comments` in pasted commands
setopt NO_BEEP
setopt AUTO_PUSHD PUSHD_IGNORE_DUPS PUSHD_SILENT  # `cd -<Tab>` lists recent directories
setopt NO_FLOW_CONTROL       # free Ctrl-S / Ctrl-Q for key bindings
