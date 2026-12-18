# SSH hosts beyond the forges

Two places, depending on who needs the host. Design: [ADR 0012](adr/0012-opt-in-machine-features.md), [ADR 0021](adr/0021-ssh-hosts.md).

| The host is needed… | Put it in | Owned by |
|---|---|---|
| on several of **your** machines (a team server, your NAS) | a template here, `profile/ssh/hosts/<name>.conf.tmpl` (or in another profile layer), enabled per machine | the repo: `~/.ssh/config.d/40-<name>.conf` |
| on **this** machine only, or must never enter the repo (a client's or another person's machine) | a file you write: `~/.ssh/config.d/50-<name>.conf` (50–89) | you: `./install` never touches it |

Both kinds get the same safe defaults from `~/.ssh/config` and the same checks from `./doctor`.

## A shared host (template)

```sshconfig
# profile/ssh/hosts/acme.conf.tmpl
Host acme
    HostName {{ ACME_HOSTNAME }}
    User {{ ACME_USER }}
    IdentityFile {{ HOME }}/.ssh/id_ed25519_acme
```

1. Document `ACME_HOSTNAME` / `ACME_USER` in this layer's `local.env.example` (`profile/local.env.example`), each with a comment line (used as the prompt).
2. If the key needs a passphrase, declare it in this layer's `ssh/keys.conf` (`profile/ssh/keys.conf`).
3. On each machine that needs it, add `SSH_HOSTS=acme` and the values to `~/.config/dotfiles/local.env`, then run `./install` and `./doctor`.

Turning it off is removing the name from `SSH_HOSTS` and running `./install`. The rendered file is deleted, with a backup, and its variables are no longer required.

`./install` refuses a template that would weaken the defaults. With first-match-wins, a host file is read before `Host *` and could override them. Refused:

- `Host *` / `Match all`;
- a literal `HostName` (real names stay in `local.env`, out of the repo);
- `ForwardAgent`, `ForwardX11` / `ForwardX11Trusted yes`;
- `IdentitiesOnly no`;
- `StrictHostKeyChecking no`;
- `UserKnownHostsFile /dev/null`.

## A machine-local host (your own file)

```bash
cat > ~/.ssh/config.d/50-client-x.conf <<'CONF'
Host client-x
    HostName 203.0.113.10
    User deploy
    IdentityFile ~/.ssh/id_ed25519_client-x
CONF
chmod 600 ~/.ssh/config.d/50-client-x.conf
./doctor ssh git identity
```

The doctor reads it like the repo's hosts and fails on agent forwarding, an unverified host key, or a missing key.

## Checklist for a machine you do not control (an organisation, another person)

| Do | Why |
|---|---|
| **One new key per organisation or person**: `ssh-keygen -t ed25519 -a 100 -f ~/.ssh/id_ed25519_<name>`, with a passphrase | Revoking it affects nobody else. Never reuse a git identity key or another client's key |
| Verify the host key **out of band** on first connection: compare the fingerprint with one the owner gives you (`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` on that machine) | `StrictHostKeyChecking ask` only protects you if you check before typing `yes` |
| If they use an SSH CA, add `@cert-authority *.their-domain <CA key>` to `~/.ssh/known_hosts`, and `CertificateFile` to the host | No per-host fingerprints to trust by hand |
| Through a bastion: `ProxyJump bastion-alias`, with the bastion as its own `Host` entry | Both hops get the safe defaults; the agent never leaves this machine |
| **Never `ForwardAgent`** | Root on the remote side could use your keys for as long as you stay connected |
| Give only the public key; ask them to restrict it (`from=`, `command=`) if the access is narrow | Least privilege on their side |
| When it ends: delete the host file (or the `SSH_HOSTS` entry), the key pair, and its `known_hosts` lines (`ssh-keygen -R <host>`); ask them to remove the public key | Nothing left that still opens their door |
