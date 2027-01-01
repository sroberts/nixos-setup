# nixos-setup

Personal NixOS flake — one repo, one source of truth for every machine I run. The layout is multi-host and multi-architecture (`x86_64-linux` and `aarch64-linux`): each machine is a directory under `hosts/` that `flake.nix` discovers automatically, layered on top of reusable role profiles under `profiles/`. Adding a machine is `scripts/new-host.sh` — see `hosts/README.md`.

### Hosts

- **`sjr-fw13`** (`x86_64-linux`, `profiles/desktop.nix`) — Framework 13 AMD (Ryzen AI 5 340 / Radeon 840M) laptop running niri + Umbriel (side-by-side) with Noctalia on an encrypted disk with hibernation-capable swap. See `INSTALL.md`.
- **`sjr-outpost`** (`aarch64-linux`, `profiles/server.nix`) — Headless Raspberry Pi 4 server running [Outpost](https://github.com/sroberts/outpost) (`modules/outpost.nix`) for self-hosted services behind Tailscale + Outpost's login gateway. See `hosts/sjr-outpost/README.md`.

## Screenshots

![Umbriel scrolling workspace with translucent Ghostty, Neovim, and btop](assets/screenshots/workspace.webp)
*Tiled Ghostty (`0.92` opacity) with Umbriel blur, 10 px rounded corners, and Material You theming (`nvim` + `btop`): [home/umbriel.nix](home/umbriel.nix), [home/noctalia.nix](home/noctalia.nix), [home/shell.nix](home/shell.nix)*

| | |
|---|---|
| ![Clean desktop with full-width Noctalia frosted bar](assets/screenshots/desktop.webp)<br>*Clean desktop with full-width frosted Noctalia v5 bar and wallpaper-driven palette: [home/noctalia.nix](home/noctalia.nix), [assets/wallpapers/](assets/wallpapers/)* | ![Noctalia dmenu system-menu hub](assets/screenshots/system-menu.webp)<br>*`system-menu` (`Mod+Alt+Space`) Noctalia `dmenu` hub for Quick Ask, screensaver, displays, notes, and power profiles: [home/scripts/system-menu.sh](home/scripts/system-menu.sh), [home/noctalia.nix](home/noctalia.nix)* |
| ![Noctalia blurred lock screen with fingerprint prompt](assets/screenshots/lockscreen.webp)<br>*Noctalia session lock screen with blurred wallpaper, fingerprint prompt, and weather (synced to `noctalia-greeter`): [home/noctalia.nix](home/noctalia.nix), [profiles/desktop/greeter.nix](profiles/desktop/greeter.nix)* | ![Omarchy-style screensaver with terminaltexteffects spy-movie quotes](assets/screenshots/screensaver.webp)<br>*Fullscreen mirrored `tte` spy-movie quote screensaver with CRT scanlines under Umbriel: [home/screensaver.nix](home/screensaver.nix), [home/screensaver-quotes.nix](home/screensaver-quotes.nix)* |

## Files

| File | What it is |
|---|---|
| `flake.nix` | Entry point. Declares all inputs (nixpkgs, home-manager, nixos-hardware, treefmt-nix, niri, umbriel, luciole, noctalia, noctalia-greeter, claude-code-nix, herdr, hermes-agent, nix-index-database; lanzaboote is commented out — opt in via `secure-boot.md`), auto-discovers every host under `hosts/`, and exports `formatter`, `checks`, and devShell `templates`. |
| `treefmt.nix` | Repo-wide formatter and lint config (`deadnix`, `statix`, `nixfmt`) invoked by bare `nix fmt` and `nix flake check`. |
| `profiles/base.nix` | Shared by every host: Nix/GC policy, `nh`, locale/tz, Tailscale, key-only SSH, Avahi `.local` resolution, `zsh`, the `sroberts` user, core CLI utilities. |
| `profiles/desktop.nix` | Hardware-agnostic desktop/laptop stack: `systemd-boot`, lid/hibernation, default `power-profiles-daemon`, PipeWire, Bluetooth, niri + Umbriel + noctalia-greeter, Docker, Ollama models, GUI apps, USB restic backups, and `home.nix`. |
| `profiles/server.nix` | Headless server stack: NetworkManager, LAN + tailnet SSH, Avahi mDNS publishing, `zramSwap`, capped journald, `nix-ld`, and lightweight CLI `profiles/home-server.nix`. |
| `profiles/home-server.nix` | Lightweight CLI-only home-manager config for servers (`zsh`, `starship`, `zoxide`, `fzf`, `eza`, `bat`, `tmux`, `git`/`gh`, `nix-index`/`comma`). |
| `home.nix` + `home/` | Desktop user-level (home-manager): thin `home.nix` entrypoint importing modular feature files under `home/` (`niri.nix`, `umbriel.nix`, `noctalia.nix`, `scripts.nix`, `shell.nix`, `ai.nix`, `webapps.nix`, `screensaver.nix`, `packages.nix`, `activation.nix`, `options.nix`). |
| `pkgs/` | Standalone `callPackage` derivations (`anthropic-cli`, `qq`, `tally`, `herdr-core`, `herdr-app`, `voxtype-parakeet-model`, `impeccable-skill`, `unslop-skill`), exposed via `overlays.default` and `packages.<system>`. |
| `modules/outpost.nix` | Reusable NixOS module packaging [Outpost](https://github.com/sroberts/outpost) (prebuilt static amd64/arm64 release binary) and declaring `services.outpost.*` (`outpost.service` + optional `outpost-backup.timer`). |
| `modules/canary.nix` | Reusable Canarytokens host-defense module (`services.canary.*`): real `0600` honeyfile deployer, backup AWS env vars, PAM SSH/`sudo` tripwires, `auditd` read-watcher, and `canary-setup`/`canary-status`/`canary-test` CLIs (secrets stay in root-only `/etc/canary/`). |
| `modules/umbriel-validate.nix` | Home Manager shared module that runs `umbriel config validate -c` at build time whenever `programs.umbriel` is enabled. |
| `modules/impermanence.nix` | Opt-in ephemeral Btrfs root + declarative `/persist` state allowlist (`fleet.impermanence.*`). |
| `disko/` | Opt-in declarative Btrfs/`disko` disk layouts (`desktop-luks-btrfs.nix`, `server-btrfs.nix`; see `provisioning.md`). |
| `hosts/<name>/` | Per-machine: `default.nix` (role profile, hostname, `nixos-hardware` model module, hardware/host-specific settings & swap) + committed `hardware-configuration.nix` (disks + `nixpkgs.hostPlatform`). See `hosts/README.md`. |
| `scripts/new-host.sh` | Scaffolds a new `hosts/<name>/` (`--profile desktop\|server`) on a fresh machine (`nix run .#new-host`). |
| `flake.lock` | Pins every input to a specific commit. Generated on first build, then committed. |
| `INSTALL.md` | Single canonical install runbook (partition → encrypt → install → verify) plus rationale, gotchas, and migration notes. |
| `secure-boot.md` | lanzaboote post-install runbook (Framework-specific BIOS bits flagged inline; the `sbctl` flow itself is hardware-agnostic). |
| `backup.md` | Backup runbook: how to run, verify, and restore from the restic snapshots on the USB drive. |
| `canary.md` | Canarytokens runbook: minting tokens at `canarytokens.org/nest/`, seeding `/etc/canary/` with `sudo canary-setup`, verifying, and rotating. |
| `hosts/README.md` | Per-host layout and the runbook for standing up a new machine. |
| `CHANGELOG.md` | Chronological log of notable changes; updated in every PR before merge. |
| `CONTRIBUTING.md` | Branch/PR workflow, the per-merge checks, and what gets a PR rejected. |
| `CLAUDE.md` / `AGENTS.md` | Agent quick-start, rules, high-leverage gotchas, at-a-glance host state, and deeper architecture notes (`AGENTS.md` symlinks to `CLAUDE.md`). |

## Where to start

- **Fresh install of the Framework 13 host** → `INSTALL.md`. Default path uses the
  Calamares GUI installer for an encrypted base, then layers this flake on
  top with `nixos-rebuild`. Robust and has a rollback safety net.
  Hibernation-capable install (manual LVM-on-LUKS) is documented as an
  appendix in the same file. Adapting the runbook to other hardware is
  mostly picking a different `nixos-hardware` module and revisiting
  the disk/swap/hibernate choices.
- **Fresh install of the Raspberry Pi 4 Outpost server (`sjr-outpost`)** → `hosts/sjr-outpost/README.md`.
- **Adding a new host** → run `nix run .#new-host -- [--profile desktop|server] <name>` on the target machine; see `hosts/README.md`. No edits to `flake.nix` needed — hosts and their target architectures are auto-discovered.
- **Already running, want to make a change** → edit a `.nix` file, then `sudo nixos-rebuild switch --flake .#<host>` (use the directory name under `hosts/`).
- **Enabling Secure Boot** → `secure-boot.md`. Do this only after the encrypted system boots reliably.
- **Restoring a file, or recovering after disk loss** → `backup.md`.
- **Setting up Canarytokens tripwires** → `canary.md` (`sudo canary-setup` after rebuilding).
- **Want to know why X is the way it is** → read `profiles/*.nix`, `modules/*.nix`, and `home.nix` directly; the "Stack at a glance" table in `INSTALL.md` covers the high-level desktop decisions, and the comments in the `.nix` files cover the rest.

## Day-to-day commands

Substitute `<host>` for the directory name under `hosts/` (`sjr-fw13`, `sjr-outpost`). `nix flake show` lists every host the flake exposes.

```bash
# Apply a config change you just made (nh shows a package diff before elevating)
nh os switch
# or directly:
sudo nixos-rebuild switch --flake .#<host>

# Format and lint the whole repo (treefmt: nixfmt, statix, deadnix)
nix fmt
nix flake check

# Try a change without making it the default boot generation
sudo nixos-rebuild test --flake .#<host>

# Build for next boot, don't activate now
sudo nixos-rebuild boot --flake .#<host>

# Update all inputs on a branch, build, show what changes (nvd), open a PR
os-update

# What did the last rebuild change?
os-diff

# Update all inputs by hand (writes flake.lock)
nix flake update

# Update one input (Nix 2.19+)
nix flake update noctalia

# Roll back the last activation
sudo nixos-rebuild --rollback switch

# Clean up old generations + free /nix/store
nix-collect-garbage -d                   # user generations
sudo nix-collect-garbage -d              # system generations
```

After every config edit you intend to keep: `git add -A && git commit`. The repo *is* the source of truth — drift between repo and machine is the bug you're trying to avoid. Each host's `hardware-configuration.nix` is committed under `hosts/<name>/` (the LUKS UUIDs are identifiers, not secrets), so the repo fully describes every machine.

## First-time-on-this-machine prep

1. **Set your git identity in `home/shell.nix`** if it isn't already — `programs.git.settings.user.{name,email}`. The committed values are mine (Scott J Roberts + GitHub no-reply); change if you're someone else.
2. **Commit `flake.lock`** after the first build, so the next install reproduces the same input versions.
3. Work through `~/TODO.md` (auto-generated on first activation) — credentials, firmware updates, etc. These genuinely can't be declared.

## When something breaks

- **Build fails** — read the error from the bottom up; the actual cause is usually 5-15 lines above the final `error:` line. Nix evaluates lazily, so the top of the stack is often a generic "module assertion failed."
- **System won't boot after a rebuild** — pick an older generation from the systemd-boot menu (it lists them by date). Then `sudo nixos-rebuild --rollback switch` to make that the default again. Pair with `git revert` so the repo matches the live system.
- **Disk filling up** — `nix-collect-garbage -d` removes old generations and lets the store shrink. Run as your user *and* as root (system generations live in a separate profile).
- **After firmware update breaks Secure Boot / TPM unlock** — expected; re-enroll keys or fall back to the LUKS passphrase. See `secure-boot.md`.

## Vocabulary (if you're new to Nix)

- **Flake** — a self-contained repo with pinned dependencies. Inputs go in `flake.nix`, get locked into `flake.lock`. Build by `--flake .#<host>`.
- **Module** — a `.nix` file that declares config options. `profiles/base.nix` + `profiles/{desktop,server}.nix` are the system modules; `home.nix` / `profiles/home-server.nix` are the home-manager modules; `modules/*.nix` hold reusable services (e.g. `modules/outpost.nix`). Each flake input contributes additional modules too.
- **home-manager** — manages user-scope config (dotfiles, user packages, shell) the same way NixOS manages system-scope config. Configured per-user inside the NixOS config.
- **Generation** — an immutable snapshot of the system, created on every `nixos-rebuild switch`. Visible in the boot menu and in `/nix/var/nix/profiles/system-*-link`. Rollback = boot or activate an older one.
- **`stateVersion`** — pinned to `26.05` here. Marks the schema version of stateful services (databases, etc.) so future nixpkgs updates don't surprise-migrate them. Don't bump it without reading the release notes.
