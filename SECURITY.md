# Security

This is a personal NixOS config. Only the current `main` branch is supported.

## Reporting a vulnerability

Report privately through GitHub: **Security > Report a vulnerability** on this repo. Don't open a public issue for anything that could expose a running machine.

Useful reports include:

- A secret, token, or private identifier committed to the repo or its history.
- A module that weakens a host, for example a firewall port opened wider than its comment says, or a systemd sandbox that doesn't hold.
- Anything in `modules/canary.nix` that lets a reader of this public repo tell which files on a host are canaries.

LUKS UUIDs, SSH public keys, and USB vendor/product IDs are identifiers, not secrets, and are committed on purpose.
