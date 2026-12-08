# Canarytokens Host Defense Runbook

Programmatic [Thinkst Canarytokens](https://canarytokens.org/nest/) integration
for `sjr-fw13` and `sjr-outpost`, implemented in [`modules/canary.nix`](modules/canary.nix).

## OpSec & On-Device Randomization

Because this repository is public and `/nix/store` is world-readable, **no
token URLs, AWS keys, decoy payloads, decoy filenames, env var names, or
timestamps live in Git or Nix**. Every secret lives under root-only
`/etc/canary/` (`0700`/`0600`) on each host. Until you seed a host with
`sudo canary-setup`, every canary service and PAM hook is a clean no-op.

To ensure that even an attacker reading `modules/canary.nix` on GitHub cannot
identify which files, env vars, or audit keys are traps, **`sudo canary-setup`
randomizes every fingerprint on-device from `/dev/urandom`** (and lets you
override any suggestion with your own naming style):

- **Environment variable names & drop-in filename:** Picks a fresh random
  backup/storage prefix (e.g. `OFFSITE_BACKUP_AWS_*`, `ARCHIVE_S3_*`,
  `COLDSTORE_S3_*`, etc.) and a random `~/.config/environment.d/<nn>-<stem>.conf`
  filename rather than a fixed variable or file name.
- **Target honeyfile paths & names:** Generates a fresh random subdirectory and
  plausible filename per run (`.docx`, `.xlsx`, `.pdf`, `.mcp.json`), and
  stores payloads under opaque random IDs in `/etc/canary/payloads/<hex>.<ext>`.
- **Timestamps (`mtime`):** Assigns every deployed file and env drop-in a
  distinct random timestamp 35–420 days in the past.
- **Auditd watch keys:** Assigns an opaque random key (`fs_<hex>`) per watched
  file rather than predictable `canary_word` / `canary_pdf` labels, and watches
  read, write, and attribute changes (`-p rwa`) to catch both exfiltration and
  tampering/deletion.

## Security Hardening

- **No secrets on process command lines:** `canary-dispatch` reads token URLs
  from root-only `/etc/canary/hooks.env` by hook name and feeds both
  `curl --config -` (HTTP tokens) and `dig -f -` (DNS tokens) over stdin, so
  neither secret URLs, DNS token domains, nor alert metadata ever appear in
  `/proc/*/cmdline` or `ps`.
- **Root-only local alert log:** `canary-watch.service` writes honeyfile hit
  records only to root-only `/var/log/canary/events.log` (`0700`/`0600`,
  auto-trimmed at 512 KiB) rather than `journald`, so a compromised `wheel`
  user running `journalctl` gets no indication that they tripped a trap.
- **Symlink-safe deployment (`setpriv`):** `canary-deploy` verifies every path
  component under `$HOME` is non-symlink, drops privileges to `sroberts:users`
  before writing inside `$HOME` (feeding payload bytes over stdin from root),
  skips rewriting unchanged files (preserving inodes), and stamps newly created
  parent directories with the decoy's historical `mtime` (`0755`).
- **Safe `environment.d` parsing:** `/etc/zshenv` parses `KEY=VALUE` lines in
  pure zsh without `source` or `eval` and never mentions "canary".
- **Sandboxed watcher:** `canary-watch.service` runs under `ProtectSystem=strict`,
  `ProtectHome=true`, `NoNewPrivileges=true`, and an empty capability bounding set.

---

## Definitive Canarytoken Mapping (`https://canarytokens.org/nest/`)

Mint **separate tokens per host** on [canarytokens.org/nest/](https://canarytokens.org/nest/)
with descriptive memos so every alert tells you *which host* and *which trap*
fired. Each prompt in `sudo canary-setup` also repeats the exact token type to
select.

| Local Trap | Exact Token Type on `canarytokens.org/nest/` | Host Mechanism | What Triggers the Alert |
|---|---|---|---|
| **SSH login hook** *(all hosts)* | **Web bug / URL token** *(or **DNS token**, entered as `dns:<hostname>`)* | `pam_exec` on `sshd` (`optional`, detached 3s timeout) | Any SSH `open_session` (optionally skipping `100.64.0.0/10` Tailscale peers). Encodes host, user, and source IP. |
| **`sudo` / `su` hook** *(servers only: `sjr-outpost`)* | **Web bug / URL token** *(or **DNS token**)* | `pam_exec` on `sudo` & `su` (`optional`, detached) | Any `sudo` or `su` `open_session` on a headless server. Off by default on desktop (`sjr-fw13`) to avoid `nh os switch` noise. |
| **Honeyfile read-watcher** *(all hosts)* | **Web bug / URL token** *(or **DNS token**)* | `auditd` + `canary-audit-rules` + `canary-watch` | Any non-benign process opening/reading a watched honeyfile on disk (immutable `/nix/store/*-restic-*/bin/restic`, `canary-deploy`, `systemd`, `auditctl` are ignored; per-file cooldown default 300s). |
| **Backup AWS key env vars** *(all hosts)* | **AWS Keys** | Deployed to randomized `~/.config/environment.d/<nn>-<stem>.conf` (`0600`), sourced via generic `/etc/zshenv` | Attacker/stealer reads `env` or `/proc/*/environ` and tries the key against AWS (fires via Thinkst's decoy AWS account). Avoids bare `AWS_*` so legitimate `aws` CLI usage never self-triggers. |
| **Word honeyfile (`.docx`)** | **Microsoft Word Document** | `canary-deploy.service` (real `0600` file, randomized past `mtime`) | Opened in Word/Office (remote template callback) **or** read locally (`auditd`). |
| **Excel honeyfile (`.xlsx`)** | **Microsoft Excel Document** | `canary-deploy.service` (real `0600` file, randomized past `mtime`) | Opened in Excel/Office (external resource callback) **or** read locally (`auditd`). |
| **PDF honeyfile (`.pdf`)** | **Acrobat Reader PDF Document** | `canary-deploy.service` (real `0600` file, randomized past `mtime`) | Opened in Acrobat/PDF reader (embedded DNS/HTTP callback) **or** read locally (`auditd`). |
| **MCP honeyfile (`mcp.json`)** | **MCP Configuration** | `canary-deploy.service` (decoy project dir; refuses `~/.claude*`, `~/.gemini*`, `~/.hermes*`) | Attacker or rogue agent discovers and connects to the decoy MCP server **or** reads it locally (`auditd`). |
| **Optional extras** | **AWS Keys** (`~/.aws/credentials`), **Kubeconfig** (`~/.kube/config`), **WireGuard VPN** (`.conf`), **MySQL Dump** (`.sql`), etc. | `canary-deploy.service` + `auditd` | Credential replay, VPN handshake, DB import, **or** local read (`auditd`). |

> [!IMPORTANT]
> Save every token's **manage/delete URL** in **1Password**, never on the
> monitored host — otherwise an intruder could silence your alerts.

*(Tip: for DNS tokens, enter `dns:<your-token-hostname>` when prompted by
`canary-setup`, e.g. `dns:abc123.canarytokens.com`. Subdomains carry
`<detail>.<event>.<host>`.)*

---

## Step 1 — Seed the host

```bash
sudo canary-setup
```

The wizard:
1. Reads secret URLs and keys without echo (nothing lands in shell history or argv).
2. Suggests freshly randomized on-device env var names, `environment.d` filenames, target paths, and past `mtime`s (press Enter to accept or type your own).
3. Copies each downloaded decoy file into root-only `/etc/canary/payloads/<rand>.<ext>`, writes `/etc/canary/hooks.env` and `/etc/canary/manifest.json` (`0600`), and restarts `canary-deploy`, `canary-audit-rules`, and `canary-watch`.
4. **Cleans up automatically** once deployment succeeds: removes the original downloaded source files (e.g. from `~/Downloads`) and any replaced/cleared decoy paths. Nothing is deleted if you cancel mid-run.

After `sudo canary-setup` completes, open a new shell and verify your chosen
backup AWS env var names appear in `env` (without leaking the word `canary`).

---

## Step 2 — Verify

```bash
# Inspect deployed honeyfiles, env var names, auditctl watch count, and units
# (never prints secret URLs or key values)
sudo canary-status

# Send one controlled test trigger for each active hook
sudo canary-test ssh
sudo canary-test audit
# On servers (sjr-outpost):
sudo canary-test privesc

# Check local root-only honeyfile hit log (not emitted to journald)
sudo tail -n 20 /var/log/canary/events.log
```

---

## Rotating or retiring tokens

- **Replace or move a decoy:** Re-run `sudo canary-setup` (existing values are
  preserved as defaults; enter `-` to clear a hook URL/env var or `y` to replace
  a honeyfile slot). Old target files and payloads are cleaned up automatically;
  no `nixos-rebuild` is required.
- **Disable a retired token:** Use its manage URL saved in 1Password.

---

## Optional: Outpost Web Push alerts

`canarytokens.org/nest/` supports **Webhook URLs** as an alert destination. You
can point your tokens at a small Outpost service on `sjr-outpost` with
`funnel = true` and `public_paths = ["/webhook/canary"]` that forwards incoming
Canarytoken alerts to Outpost's local `$OUTPOST_PUSH_URL/v1/send` endpoint for
instant Web Push alerts on your phone and desktop.
