# Machine-wide rules for AI agents

These rules come from the dotfiles `agents` module and apply in every project on this machine.

- **Secrets.** Never read, print, copy or move private keys (`~/.ssh/id_*` without `.pub`), `~/.config/age/keys.txt`, `~/.config/dotfiles/local.env`, `.env` files, or tokens (`gh`, cloud CLIs, `~/.netrc`, `~/.git-credentials`). Public keys are fine.
- **Ask first** before anything that changes the machine outside the project you were asked to work on, uses `sudo`, deletes data, pushes, publishes, or is otherwise hard to undo.
- **Git identity is per directory.** Never set `user.name`, `user.email`, `user.signingkey`, `core.sshCommand` or `url.*` rewrites, and never override them with `git -c` or `GIT_AUTHOR_*`/`GIT_COMMITTER_*`: the directory decides which identity commits and signs.
- **Do not weaken safety checks** to make something pass: no `StrictHostKeyChecking no`, no `--no-verify`, no unsigned commits, no `git push --force` to a shared branch.
- **Report outcomes faithfully:** say what failed and what was skipped.
