# 0035. Profile format, schema 1: ids, passphrase by default, e-mail, profile.conf

- Status: Accepted (amends 0009, 0025, 0026)
- Date: 2026-12-18

## Context

A bootstrap and an identity wizard (Phase 2, M4) will write profile layers for people, and organisations will publish layers that many engines read. Before that, the format needs to be explicit about four things it left open:

- **Identity ids** were any `[a-z0-9-]+`. An id is a file name, a tag, an `EMAIL_<ID>` variable and the name shown in the prompt; `1`, `x-` or `default` are poor at all four.
- **Passphrases** were enforced only where a file said `passphrase = required`. ADR 0025 requires a passphrase for every identity key, yet a file that said nothing was checked as if keys could be unencrypted: fail-open.
- **E-mail addresses** could only come from each machine's `local.env`, so every new machine asked for them again, although a private profile is a safe place for them.
- **Nothing said which format a layer is written in**, so an older engine would half-read a newer layer, and the wizard had no setting for where identity directories go.

## Decision

- **Ids**: 2–32 characters of `a-z 0-9 -`, starting with a letter, not ending with `-`, and not `default`, `none`, `all`, `root`, `profile` or `engine` (`valid_identity_id`).
- **Passphrase**: absent means **required**; `passphrase = optional` is the only way out, and any other value is refused.
- **E-mail**: an identity file may say `email = …`. The machine's `local.env` (`EMAIL_<ID>`, or the environment) still wins; without either, `./install` asks or fails closed. Organisation layers should not carry personal addresses.
- **`profile.conf`** in a layer: `[profile] schema = 1` and `[workspace] root = ~/Workspace` (where new identity directories go by default; the last layer that sets it wins, so your own layer decides). A layer with a newer schema than the engine reads is refused with "needs a newer engine"; any other key is refused (typos fail closed). A layer without `profile.conf` is schema 1.

## Consequences

- **Breaking** for a layer with such an id (rename the file, `EMAIL_<ID>` and the directories' generated files follow on `./install`), or with an unencrypted key and no `passphrase` line (add a passphrase: `ssh-keygen -p -a 100 -f ~/.ssh/<key>`, or say `passphrase = optional`).
- Future format changes raise `profile.schema` and ship a migration; the engine refuses what it does not understand instead of guessing.

## Evidence

`tests/validate.test.sh`: accepted and refused ids (a digit first, a trailing hyphen, reserved words, 33 characters, Unicode) and policy values. `tests/multi-account.test.sh`: such ids, `passphrase = maybe` and an invalid `email` are refused; an identity without a `passphrase` line and with an unencrypted key fails the doctor (the previous doctor passed it); the profile's e-mail is used, and `local.env` wins over it. The fixture now covers both an explicit `optional` and the required default. `tests/profile.test.sh`: schema 2 and an unknown key are refused; the last layer's `workspace.root` wins.
