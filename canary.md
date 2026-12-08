# Canarytokens Host Defense Runbook

Programmatic [Canarytokens](https://canarytokens.org/nest/) integration for
`sjr-fw13` and `sjr-outpost`, implemented in [`modules/canary.nix`](modules/canary.nix).

Because this repository is public and `/nix/store` is world-readable, **no
token URLs, AWS keys, decoy payloads, or decoy filenames live in Git or Nix**.
Every secret lives under root-only `/etc/canary/` (`0700`/`0600`) on each host.
Until you seed a host with `sudo canary-setup`, every canary service and PAM
hook is a clean no-op.

---

## What gets deployed

1. **Honeyfiles** (materialized as real `0600` files owned by `sroberts:users`
   with realistic older `mtime`s — never `/nix/store` symlinks):
   - **Word document (`.docx`)**
   - **Excel spreadsheet (`.xlsx`)**
   - **PDF document (`.pdf`)**
   - **MCP config (`mcp.json`)** — placed in a decoy project folder, *not* in
     an auto-loaded agent path (`~/.claude*`, `~/.gemini*`, `~/.hermes*`)
   - Any additional decoys you want (`~/.aws/credentials`, `~/.kube/config`,
     WireGuard `.conf`, MySQL `.sql`, etc.)
2. **Backup AWS Key environment variables** (`BACKUP_AWS_ACCESS_KEY_ID` and
   `BACKUP_AWS_SECRET_ACCESS_KEY`):
   - Written to a neutral `0600` file under `~/.config/environment.d/` (e.g.
     `50-backup.conf`) so systemd user sessions, Ghostty, and SSH shells all
     export them without mentioning "canary" in `/etc/zshenv`.
   - Uses `BACKUP_AWS_*` rather than bare `AWS_*` so legitimate `aws` CLI
     usage never self-triggers the token, while `env` / secret-sweepers see a
     high-value backup credential.
3. **SSH login tripwire (`pam_exec`)** — enabled on all hosts:
   - Non-blocking (`control = "optional"`, detached background request with a
     3s timeout — can never hang or lock out SSH).
   - Supports either HTTP Web Bug tokens or `dns:<token-domain>` tokens, and
     can optionally ignore Tailscale `100.64.0.0/10` peers.
4. **Privilege escalation tripwire (`sudo` / `su` via `pam_exec`)** — enabled
   on headless servers (`profiles/server.nix`, i.e. `sjr-outpost`) and off by
   default on desktop hosts (`sjr-fw13`) to avoid `nh os switch` noise.
5. **Active honeyfile read-watcher (`auditd` + `canary-watch.service`)**:
   - Dynamically loads `auditctl -w <target> -p r -k canary_<tag>` rules from
     `/etc/canary/manifest.json` at runtime (keeping target paths out of
     `/nix/store`).
   - Ignores only immutable Nix-store benign binaries (`/nix/store/*-restic-*/bin/restic`,
     `canary-deploy`, `systemd`, `auditctl`) so hourly backups on `sjr-fw13`
     never cause false positives while passive decoys in your backup remain
     live tripwires if the backup drive is stolen.
   - Rate-limits alerts per file (default 300s cooldown).

---

## Step 1 — Mint tokens at `canarytokens.org/nest/`

Mint **separate tokens per host** with descriptive memos so every alert tells
you *which machine* and *which trap* fired (e.g. `sjr-fw13:pdf`,
`sjr-outpost:ssh`):

| Trap | Token type on `canarytokens.org/nest/` | Suggested memo |
|---|---|---|
| Word decoy | **Microsoft Word Document** | `<host>:word` |
| Excel decoy | **Microsoft Excel Document** | `<host>:excel` |
| PDF decoy | **Acrobat Reader PDF Document** | `<host>:pdf` |
| MCP decoy | **MCP Configuration** | `<host>:mcp` |
| Backup AWS env var | **AWS Keys** | `<host>:env-backup-aws` |
| SSH login hook | **Web bug / URL** (or **DNS**) | `<host>:ssh` |
| `sudo`/`su` hook *(servers)* | **Web bug / URL** (or **DNS**) | `<host>:privesc` |
| Honeyfile read-watcher | **Web bug / URL** (or **DNS**) | `<host>:audit-read` |

> [!IMPORTANT]
> Save every token's **manage/delete URL** in **1Password**, never on the
> monitored host — otherwise an intruder could disable your alerts.

*(Tip: for DNS tokens, enter `dns:<your-token-hostname>` when prompted by
`canary-setup`, e.g. `dns:abc123.canarytokens.com`. Subdomains will carry
`<detail>.<event>.<host>`.)*

---

## Step 2 — Seed the host

```bash
sudo canary-setup
```

The wizard reads secrets without echo (nothing lands in shell history or argv),
copies each downloaded decoy file into root-only `/etc/canary/payloads/`,
writes `/etc/canary/hooks.env` and `/etc/canary/manifest.json` (`0600`), and
starts `canary-deploy`, `canary-audit-rules`, and `canary-watch`. Once
deployment succeeds, it automatically removes the original downloaded source
files (e.g. from `~/Downloads`) and cleans up any replaced or cleared decoy
paths — nothing is deleted if you cancel before deployment.

After `sudo canary-setup` completes, open a new shell and verify
`env | grep BACKUP_AWS_` shows your decoy key.

---

## Step 3 — Verify

```bash
# Inspect deployed honeyfiles, auditctl watch count, and service states
# (never prints secret URLs or keys)
sudo canary-status

# Send one controlled test trigger for each active hook
sudo canary-test ssh
sudo canary-test audit
# On servers (sjr-outpost):
sudo canary-test privesc

# Optional: test the auditd read-watcher end-to-end by reading one honeyfile
# (should log to `journalctl -u canary-watch` and fire AUDIT_TOKEN_URL)
journalctl -u canary-watch -n 20
```

---

## Rotating or retiring tokens

- **Replace a token or decoy:** Re-run `sudo canary-setup` (existing values
  are preserved as defaults; enter `-` to clear a hook URL or `y` to replace a
  honeyfile slot). No `nixos-rebuild` is required.
- **Disable a retired token:** Use its manage URL saved in 1Password.
- **Remove a honeyfile completely:** Delete the deployed file, remove its
  entry from `/etc/canary/manifest.json` + `/etc/canary/payloads/`, and run
  `sudo systemctl restart canary-deploy canary-audit-rules`.

---

## Optional: Outpost Web Push alerts

`canarytokens.org/nest/` supports **Webhook URLs** as an alert destination. You
can point your tokens at a small Outpost service on `sjr-outpost` with
`funnel = true` and `public_paths = ["/webhook/canary"]` that forwards incoming
Canarytoken alerts to Outpost's local `$OUTPOST_PUSH_URL/v1/send` endpoint for
instant Web Push alerts on your phone and desktop.
