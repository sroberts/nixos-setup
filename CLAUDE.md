# CLAUDE.md

Guidance for coding agents (Claude Code, Antigravity, Codex, etc.; `AGENTS.md` symlinks here) working in this repository. Comments in the `.nix` files are the deeper rationale record — when docs and code disagree, the code wins; fix the docs in the same PR.

## What this repo is

A personal NixOS flake managing every machine the owner runs. It is the **source of truth** for each system — the running machine is a function of these files. The layout is multi-host and multi-architecture (`x86_64-linux` and `aarch64-linux`): each machine is a directory under `hosts/`, layered on top of reusable role profiles under `profiles/`, and `flake.nix` discovers them automatically.

Current hosts:
- **`sjr-fw13`** (`x86_64-linux`, `profiles/desktop.nix`) — Framework 13 AMD (Ryzen AI 5 340 / AI 300 series, Radeon 840M iGPU) laptop running niri + Umbriel (side-by-side) with Noctalia on an encrypted disk with hibernation-capable swap.
- **`sjr-outpost`** (`aarch64-linux`, `profiles/server.nix`) — Headless Raspberry Pi 4 server running [Outpost](https://github.com/sroberts/outpost) (`modules/outpost.nix`) as a declarative systemd service with scheduled daily backups. Uses nixpkgs' binary-cached mainline LTS kernel (`pkgs.linuxPackages`) rather than `nixos-hardware`'s source-built vendor kernel.

The repo is built to be cloned onto a fresh machine from the NixOS live ISO / SD image and installed against. Each host's `hardware-configuration.nix` (generated per-machine by `nixos-generate-config` or matching the official Pi SD layout) is **committed** under `hosts/<hostname>/` — flakes only evaluate git-tracked files, and the LUKS UUIDs it carries are identifiers, not secrets. To stand up a new machine, run `nix run .#new-host -- [--profile desktop|server] <hostname>` on it (wraps `scripts/new-host.sh`); see `hosts/README.md`.

## Rules for any change

- **GitHub Flow, no exceptions.** Branch off `main` (`<type>/<short-name>`), commit, push, open a PR. Never push directly to `main`, and never merge without the owner's say-so. Merges are merge commits only (`gh pr merge --merge`); squash and rebase are blocked. See `CONTRIBUTING.md`.
- **Check live in-flight work before starting.** Run `gh pr list` and `gh issue list` rather than relying on prose for what is mid-flight.
- **The repo is public.** Never commit secrets, tokens, or passphrases. Secrets stay on the machine (`/etc/canary/`, `/etc/restic/home-password`, 1Password). LUKS UUIDs and SSH public keys are identifiers and are fine to commit. Never add this repo as a flake input.
- **Declarative or nothing.** No runtime edits to files on the machine, no `apt`/`brew`/`curl | sh` installers. Imperative gaps Nix can't own go in an idempotent `home.activation.<name>` block (`home/activation.nix`) or in the generated `~/TODO.md`.
- **Helper scripts are `writeShellApplication`s** with explicit `runtimeInputs` (`home/scripts.nix`), never loose shell files.
- **Toolchains are per project.** Use a flake devShell plus direnv (`nix flake init -t ~/nixos-setup#<python|node|rust|go>`), not `home.packages`. `mise` stays as the global default.
- **Pickers and shell IPC go through Noctalia v5.** Menus use `noctalia dmenu` (no rofi, wofi, or fuzzel). IPC uses `noctalia msg <command…>` (any `noctalia-shell ipc call …` snippet is v4 and stale).
- **Format, lint, and keep docs true.** Run bare `nix fmt` (`treefmt-nix`: `nixfmt`, `statix`, `deadnix`) and `nix flake check`. Update `CLAUDE.md`, `README.md`, and `INSTALL.md` in the same PR whenever you rename an option or swap a component.
- **Always update `CHANGELOG.md` before merging any PR.** Add a concise entry under `## [Unreleased]` (or the current date section) summarizing what changed before merging.
- **Evaluating is not working.** CI only proves the closure evaluates and lints cleanly. A change is done when `nh os switch` (or `sudo nixos-rebuild switch --flake .#<host>`) activates on the real machine. Kernel/sleep changes also need a manual `systemctl hibernate` and suspend-then-hibernate test.

## High-leverage gotchas

- **Flakes only see git-tracked files.** After creating any new file (e.g. under `pkgs/`, `modules/`, `home/`), run `git add -N <path>` before `nix eval`, `nix build`, or `nix flake check`, or Nix will pretend the file does not exist.
- **Multi-host safety (`x86_64-linux` + `aarch64-linux`).** Shared modules (`profiles/base.nix`, `home-manager.sharedModules`) apply to headless `sjr-outpost` too, which imports `profiles/home-server.nix` (no `niri`/`umbriel`/`noctalia`). Guard desktop-only options accordingly and check `sjr-outpost` eval after shared edits.
- **Noctalia runtime overrides silently win.** Once touched in Noctalia's UI, `~/.local/state/noctalia/settings.toml` permanently overrides declarative `community_ids` and wallpaper defaults from `home/noctalia.nix` with no warning.
- **`loginctl lock-session` is a no-op.** Noctalia does not subscribe to logind's `Lock` signal; always lock via `noctalia msg session lock`.
- **No `--no-build` on `nix flake check`.** `niri-nix` reads `Cargo.lock` from its fetched source (IFD), so `--no-build` fails with an invalid-path error.

## Current state at a glance

### `sjr-fw13`

| Area | Current setup | Where |
|---|---|---|
| Hardware | Framework 13 AMD, **Ryzen AI 5 340 / Radeon 840M** (`gfx1152`), `framework-amd-ai-300-series` module. | `hosts/sjr-fw13/default.nix` |
| Disk | Calamares layout (**not** LVM): ESP (`/boot`, vfat), LUKS2 ext4 root, separate LUKS2 swap unlocked in initrd as `boot.resumeDevice`. | `hosts/sjr-fw13/` |
| Boot | `systemd-boot` (10 generations kept) + `boot.plymouth` silent graphical boot. Secure Boot (`lanzaboote`) is staged/commented out pending `sbctl` enrollment. | `profiles/desktop.nix`, `secure-boot.md` |
| Kernel | Pinned to **6.18 LTS** (`linuxPackages_6_18`) after 7.3.0 froze on hibernate entry, with `framework-laptop-kmod` `.cer` override. | `hosts/sjr-fw13/default.nix` |
| Sleep & power | Battery idle: screensaver 5m, lock 10m, screen off 11m, `suspend-then-hibernate` 15m (`HibernateDelaySec` 3h). AC idle: 15m/20m/21m, never sleeps. `power-profiles-daemon` (TLP off), `upower`, `fwupd`, `fstrim`, `framework-tool-tui`, `keepawake` (`Mod+Alt+I`). | `hosts/sjr-fw13/default.nix`, `profiles/desktop.nix`, `home/noctalia.nix`, `home/scripts.nix` |
| Login & auth | `greetd` via `noctalia-greeter` (niri + Umbriel session picker). `fprintd` on `sudo`/`su`/`polkit-1`; **off** for `login` so typed passwords unlock GNOME keyring. | `hosts/sjr-fw13/default.nix`, `profiles/desktop.nix` |
| Session | `niri` (`niri-nix`, `niri-unstable`) + `umbriel` (scrolling default on all outputs, build-time validation via `modules/umbriel-validate.nix`), Noctalia Shell **v5.8.0** (systemd user unit, pinned read-only plugins), `swayidle` (lid-close lock only), Luciole (files), Ghostty (terminal). | `flake.nix`, `home/niri.nix`, `home/umbriel.nix`, `home/noctalia.nix`, `modules/umbriel-validate.nix` |
| Dictation | `voxtype-onnx` + Parakeet TDT 0.6b v3 on CPU (model pinned in store). Hold Right Ctrl; typed via `wtype`. | `home/ai.nix`, `pkgs/voxtype-parakeet-model.nix` |
| Local LLMs | `ollama-rocm` with `rocmOverrideGfx = "11.5.0"` (`gfx1152` → `gfx1150`) and `OLLAMA_IGPU_ENABLE=1`; declarative `loadModels`. | `hosts/sjr-fw13/default.nix`, `profiles/desktop.nix` |
| Agents & AI | Claude Code (`claude-code-nix`), Antigravity CLI (`agy`), Hermes Agent (tag-pinned flake + desktop), `crush`, `herdr` + `herdr-app`/`herdr-core` + `tally`, `anthropic-cli`. | `home/ai.nix`, `home/packages.nix`, `pkgs/`, `profiles/base.nix` |
| Backups & defense | `restic` to USB drive labelled `timemachine` (`/etc/restic/home-password` outside Nix) + Noctalia bar widget/panel (`sroberts/backup-status`); Canarytokens (`modules/canary.nix`, inert until `sudo canary-setup`). | `profiles/desktop.nix`, `assets/noctalia-plugins/backup-status/`, `home/noctalia.nix`, `modules/canary.nix`, `backup.md`, `canary.md` |

### `sjr-outpost`

Raspberry Pi 4 (`aarch64-linux`, headless). Mainline binary-cached LTS kernel (`pkgs.linuxPackages`), [Outpost](https://github.com/sroberts/outpost) (`modules/outpost.nix`) as a systemd service with daily backup timer over Tailscale, LAN + tailnet key-only SSH, `zramSwap`, capped journald, lightweight CLI `profiles/home-server.nix`.

### Active workarounds with exit conditions

- **`framework-laptop-kmod` signing `.cer` override** (`hosts/sjr-fw13/default.nix`) — drop once `nixpkgs#578004` lands.
- **Hermes `patchelfUnstable` override** (`home/ai.nix`) — drop once `inputs.hermes-agent` builds cleanly with our nixpkgs' default `patchelf`.
- **Ollama model holdbacks** (`profiles/desktop.nix`) — models requiring a newer Ollama than nixpkgs ships stay omitted until nixpkgs catches up.
- **`q-text-as-data` `pythonMetadataCheckPhase` override** (`home/packages.nix`) — drop once nixpkgs fixes upstream `q-text-as-data`'s wheel metadata name (`q` vs `q-text-as-data`).

## Commands

All builds go through the flake. Substitute `<host>` for the directory name under `hosts/` (`sjr-fw13`, `sjr-outpost` — `nix flake show` lists every host the flake exposes).

```bash
# Rebuild and switch (the default verb after any edit)
sudo nixos-rebuild switch --flake .#<host>

# Test a change without making it the default boot generation
sudo nixos-rebuild test --flake .#<host>

# Build only, don't activate
sudo nixos-rebuild build --flake .#<host>

# Update everything, the PR way: branch chore/flake-update-YYYY-MM-DD from
# origin/main in a temporary worktree, `nix flake update`, `nom build` the host,
# print `nvd diff /run/current-system <new>` + an input-rev table, then (on y)
# push + open a PR carrying both. It never activates: it prints the branch
# switch + `sudo nixos-rebuild switch` (or `nh os switch`) to run next, then
# test and `gh pr merge --merge`. Refuses on uncommitted tracked changes.
os-update

# What did the last rebuild change? nvd diff, previous generation -> running.
# `os-diff N` = generation N -> running; `os-diff N M` = N -> M.
os-diff

# nh (programs.nh, NH_FLAKE = ~/nixos-setup): rebuild without `.#<host>`,
# with nom progress and a package diff before it elevates
nh os switch

# Push-deploy sjr-outpost from sjr-fw13 (built via aarch64 binfmt, with
# automatic magicRollback if SSH drops; or `nh os switch -H sjr-outpost --target-host sroberts@sjr-outpost`)
deploy .#sjr-outpost

# Bump nixpkgs / niri / noctalia / claude-code-nix by hand
nix flake update
# Or one input at a time (Nix 2.19+ positional arg; `--update-input` is deprecated)
nix flake update noctalia

# Roll back the last activation (pair with `git revert` to keep repo + system aligned)
sudo nixos-rebuild --rollback switch

# Check the flake evaluates and outputs are well-formed
nix flake check

# Scaffold a per-project dev shell (python / node / rust / go) into the cwd,
# then `git add` the files and `direnv allow` — direnv loads it on every cd
nix flake init -t ~/nixos-setup#python
```

CI runs two gates on every PR and push to `main` (see `.github/workflows/check.yml`): `nix flake check` (no `--no-build` — niri's package needs IFD, `checks.<system>.formatting` runs `treefmt-nix` with `nixfmt` + `statix` + `deadnix` over every `.nix` file, and `checks.<system>.{canary-test,outpost-test}` boot NixOS VMs via `pkgs.testers.runNixOSTest` to test `modules/canary.nix` and `modules/outpost.nix`) and an eval of every discovered host's system closure. No stubbing is needed — each host's `hardware-configuration.nix` is committed, so the flake evaluates in CI as-is (device paths are just strings; evaluation never touches disks).

`os-update` / `os-diff` are `writeShellApplication`s in `home/scripts.nix` (rationale in the comment above them) for local, `nvd`-diffed flake updates. A scheduled weekly GitHub Action (`.github/workflows/flake-update.yml`, `#212`) also runs `nix flake update` every Monday at 07:00 UTC, opens/updates a `ci/flake-update` PR with an input-rev table, and calls `.github/workflows/check.yml` via `workflow_call` directly on the updated branch (avoiding the old `GITHUB_TOKEN` no-trigger limitation); you still live-test locally with `nh os switch` before merging. `nh` is `programs.nh` in `profiles/base.nix` with `clean` deliberately off — `nix.gc` stays the one GC mechanism (weekly, `--delete-older-than 30d`), and the nh module warns if both run.

Formatting and linting **are** enforced via `treefmt-nix` (`treefmt.nix`: `nixfmt`, `statix`, `deadnix`): run bare `nix fmt` to format the whole tree, and `nix flake check` to verify cleanly (matching CI). Umbriel's `config.toml` is validated at build time via `modules/umbriel-validate.nix` (imported via `home-manager.sharedModules` in `flake.nix`), catching TOML/schema errors during `nixos-rebuild` / `nh os switch` just like `niri validate` and Noctalia's `checkConfig`.

## Architecture

Shared role profiles live under `profiles/`, reusable service modules under `modules/`, desktop home-manager config in `home.nix` + `home/`, and per-machine state under `hosts/`:

- **`flake.nix`** — Inputs (nixpkgs unstable, home-manager, nixos-hardware, treefmt-nix, niri (niri-nix), umbriel, luciole, noctalia, noctalia-greeter, claude-code-nix, rust-overlay, herdr, hermes-agent, nix-index-database) and the `nixosConfigurations`, `formatter`, `checks`, and `templates` outputs. It does **not** hardcode hosts or target architectures: an `mkHost` helper gives every discovered host under `./hosts` `profiles/base.nix` + the `home-manager` module (with `modules/umbriel-validate.nix` in `sharedModules`), each host chooses its role profile (`profiles/desktop.nix` or `profiles/server.nix`) and declares `nixpkgs.hostPlatform` in its `hardware-configuration.nix`, and `builtins.readDir ./hosts` auto-discovers every host (so adding a machine never touches `flake.nix`). Every input `follows = "nixpkgs"` to keep one nixpkgs in the closure, **including `niri`, `umbriel`, and `luciole`**. niri comes from BANanaD3V/niri-nix (codeberg), not sodiboo/niri-flake: niri-flake pinned `libdisplay-info_0_2` (removed from nixpkgs) so it could not follow, and the resulting glibc skew against the system mesa niri dlopens black-screened login. niri-nix builds against `libdisplay-info_0_3`, so following works and niri/mesa/glibc share one nixpkgs by construction. Cost: no niri-nix.cachix.org hits, so niri builds from source (and `umbriel` similarly builds from source rather than using `noctalia.cachix.org`). `programs.niri.package` in `profiles/desktop.nix` is niri-nix's `niri-unstable`, unmodified — niri-nix's recipe already skips the sandbox-hostile EGL tests, so the old niri-flake-era `doCheck` opt-out is gone on purpose. niri-nix's package reads `Cargo.lock` from the fetched source, so evaluating it is import-from-derivation — that is why CI's `nix flake check` runs without `--no-build`. The `lanzaboote` input is **commented out** by design — see *Secure Boot* below.
- **`treefmt.nix`** — Repo-wide formatter and static analysis config (`deadnix` → `statix` → `nixfmt`) powering bare `nix fmt` and `checks.<system>.formatting`.
- **`profiles/base.nix`** — Shared by every host: Nix/GC policy, `programs.nh`, locale/tz, Tailscale (`--operator=sroberts`), key-only SSH (port 22 on `tailscale0`), Avahi `.local` resolution (resolve-only; servers also publish), `zsh` (with `programs.command-not-found` disabled), the `sroberts` user (`linger = true`), core CLI tools, and redistributable firmware.
- **`profiles/desktop.nix` + `profiles/desktop/`** — Graphical/laptop system config (imported by desktop hosts like `sjr-fw13`): `profiles/desktop.nix` is a thin entrypoint importing `profiles/desktop/` (`boot-power.nix`, `backup.nix`, `audio-network.nix`, `greeter.nix`, `ollama.nix`, `apps.nix`). Covers `niri` + `umbriel` + `noctalia-greeter` NixOS modules and `home-manager.users.sroberts = import ../../home.nix`, plus `systemd-boot`, lid/hibernation, default `power-profiles-daemon`, USB restic backups, PipeWire, Bluetooth, `xdg.portal`, `gpu-screen-recorder`, `nix-ld`, 1Password, Chromium, Docker, Ollama models, GUI apps, and fonts. Hardware-specific kernel/GPU/EC/fingerprint settings stay in `hosts/<hostname>/default.nix`.
- **`profiles/server.nix`** — Headless server config (imported by server hosts like `sjr-outpost`): NetworkManager, LAN + tailnet SSH (key-only), Avahi mDNS publishing (`<host>.local`), `zramSwap`, capped journald (256M), `fstrim`, `nix-ld`, `gh`/`tmux`/`htop`, and wires `home-manager.users.sroberts = import ./home-server.nix`.
- **`profiles/home-server.nix`** — Lightweight CLI-only home-manager config for servers (`zsh`, `starship`, `zoxide`, `fzf`, `eza`, `bat`, `tmux`, `git`/`gh`, `nix-index`/`comma`, `btop`, `neovim`, `nvd`).
- **`home.nix` + `home/` + `pkgs/`** — Desktop user-level (home-manager): `home.nix` is a thin entrypoint importing `home/` (`options.nix`, `scripts.nix`, `screensaver.nix` + `screensaver-quotes.nix`, `webapps.nix`, `noctalia.nix`, `niri.nix`, `umbriel.nix`, `shell.nix`, `ai.nix`, `packages.nix`, `activation.nix`). Standalone `callPackage` derivations under `pkgs/` (`anthropic-cli`, `qq`, `tally`, `herdr-core`, `herdr-app`, `voxtype-parakeet-model`, `impeccable-skill`, `unslop-skill`) are auto-discovered in `flake.nix` as `overlays.default` (applied to every host in `mkHost`, so modules read `pkgs.<name>`) and `packages.<system>.<name>`. Covers Noctalia config, niri + Umbriel input/outputs/binds, dual-compositor helper scripts, voxtype dictation, CLI/TUI tooling, zsh + integrations (zoxide, fzf, eza, bat, starship, mise, nix-index command-not-found + `comma` from the prebuilt nix-index-database — NixOS's channel-based `programs.command-not-found` is disabled in `profiles/base.nix` so there is one handler), and `home.activation.*` hooks for the imperative gaps Nix can't declare (LazyVim starter seed, writable starship/bat/btop/umbriel seeds, post-install TODO.md).
- **`modules/outpost.nix`** — Reusable NixOS module for [Outpost](https://github.com/sroberts/outpost). Packages the upstream static Go release binary (`linux-amd64` + `linux-arm64`, pinned via `SHA256SUMS` — no source build of Go 1.27.4 on ARM) and declares `services.outpost.*` (`outpost.service` matching upstream's `internal/autostart/systemd.go` contract so `outpost daemon restart` works natively, plus optional `outpost-backup.timer`).
- **`modules/canary.nix`** — Reusable Canarytokens host-defense module (enabled in `profiles/base.nix`; `watchPrivilegeEscalation` enabled in `profiles/server.nix`). Because this repo is public and `/nix/store` is world-readable, Nix owns only the mechanism: `canary-setup` / `canary-status` / `canary-test` CLIs, `canary-deploy.service` (materializes real `0600` honeyfiles plus a neutral `~/.config/environment.d/` file for AWS key env vars), optional non-blocking `pam_exec` hooks (`sshd` everywhere, `sudo`/`su` on servers), and `auditd` + `canary-audit-rules` + `canary-watch` (ignoring immutable `/nix/store/*-restic-*/bin/restic`). All token URLs, payloads, and decoy paths live exclusively under root-only `/etc/canary/`, and `canary-setup` randomizes env var names, `environment.d` filenames, target honeyfile paths, payload IDs, past `mtime`s, and opaque `auditd` keys (`fs_<hex>`) on-device from `/dev/urandom` so reading this repo does not reveal which items are canaries. Every unit gates on `ConditionPathExists` so unseeded hosts no-op cleanly. See `canary.md`.
- **`modules/umbriel-validate.nix`** — Home Manager shared module that wraps `xdg.configFile."umbriel/config.toml".source` with `umbriel config validate -c` at build time (no-ops on headless hosts without `programs.umbriel`).
- **`modules/impermanence.nix` + `disko/`** — Opt-in declarative Btrfs/`disko` disk layouts (`desktop-luks-btrfs.nix`, `server-btrfs.nix`) and ephemeral root rollback + `/persist` allowlist (`fleet.impermanence.*`, default `false` so existing live ext4 hosts are untouched). See `provisioning.md`.
- **`hosts/<hostname>/`** — Everything machine-specific. `default.nix` imports its role profile, any service modules from `modules/`, the `nixos-hardware` model module, sets `networking.hostName`, and carries host-specific settings (Framework AMD kernel/GPU/power/EC/fingerprint + hibernation swap UUIDs on `sjr-fw13`; mainline kernel override + `services.outpost.enable = true` on `sjr-outpost`). `hardware-configuration.nix` (committed) encodes disks, initrd modules, and `nixpkgs.hostPlatform`. See `hosts/README.md` and `scripts/new-host.sh`.

### Disk layout — two supported paths

**Default (Calamares install):** ESP + LUKS-encrypted ext4 root. If the user picked "Swap with Hibernate" in Calamares, a hibernation-sized swap partition is also created and listed in `hardware-configuration.nix`'s `swapDevices`. The hibernation swap unlock + `boot.resumeDevice` live in the host module (`hosts/<hostname>/default.nix`), not in `profiles/desktop.nix` — they're per-disk LUKS UUIDs. No LVM in this layout.

**Appendix (manual LVM-on-LUKS):**

```
nvme0n1p1  ESP (FAT32, unencrypted)
nvme0n1p2  LUKS2 → LVM "vg"
             vg/swap  92 GiB  (encrypted, holds hibernation image)
             vg/root  rest    (encrypted, ext4)
```

This path is for users who specifically want the LVM layout (multi-volume management, easier resize). It requires setting `boot.resumeDevice = "/dev/vg/swap"` in the host module (`hosts/<hostname>/default.nix`) before the install, instead of the by-UUID swap unlock the Calamares path uses. The path is a stable LVM device, independent of `hardware-configuration.nix`. Hibernation needs persistent-key encrypted swap ≥ RAM, which is why swap lives *inside* LUKS rather than as a random-key swap partition.

The Calamares teardown lines in `profiles/desktop.nix` (`services.xserver.enable = false`, `services.displayManager.gdm.enable = false`, `services.desktopManager.gnome.enable = false`) are harmless on the manual path — they're disabling things that were never installed.

### niri / Umbriel + Noctalia wiring

Noctalia is on the **v5** line (`flake.nix` pins the `v5.8.0` tag). v5 renamed the home-manager module from `programs.noctalia-shell` to `programs.noctalia`, replaced the `noctalia-shell ipc call <target> <fn>` surface with `noctalia msg <command…>`, and moved config from a hand-seeded `settings.json` to a declarative `config.toml`. Assume any v4-shaped snippet you find elsewhere is stale.

System side enables both `programs.niri` and `programs.umbriel` side-by-side, plus `services.displayManager.noctalia-greeter` (renamed from `programs.noctalia-greeter` upstream) — a Quickshell greeter that mirrors Noctalia Shell's palette, whose own NixOS module sets `services.greetd` with `mkDefault` (so there is no explicit greetd block here) and discovers both `niri.desktop` and `umbriel.desktop` in its session picker (click or `F3`). User side imports `inputs.noctalia.homeModules.default` and enables `programs.noctalia`, with `programs.noctalia.systemd.enable = true` so the shell runs as a **systemd user unit** tied to `wayland.systemd.target` (`graphical-session.target`, which both `niri.service` and `umbriel.service` bind to) — *not* a compositor autostart. That is deliberate: `nixos-rebuild switch` doesn't kill a compositor-spawned shell, which used to leave a stale store-path bar alive and produce duplicate bars. The polkit agent is Noctalia's own native one (`programs.noctalia.settings.shell.polkit_agent = true`); neither niri-nix nor Umbriel ships a polkit agent of its own, so nothing else competes for the PolicyKit1 bus name. Portals coexist by `$XDG_CURRENT_DESKTOP` (`xdg-desktop-portal-gnome` + `gtk` on niri, `xdg-desktop-portal-umbriel` + `gtk` on Umbriel). On the home-manager side niri-nix's module is `wayland.windowManager.niri.*` (freeform KDL-in-Nix checked by `niri validate` at build time), and Umbriel's module is `programs.umbriel.*` (TOML rendered to `~/.config/umbriel/config.toml` and validated at build time via `modules/umbriel-validate.nix`). Both compositors include Noctalia's generated theme file declaratively (`include "noctalia.kdl"` in niri; `include.optional.files = [ "noctalia.toml" ]` in Umbriel) so Noctalia's `apply.sh` short-circuits instead of trying to edit read-only HM symlinks.

All compositor-interacting helper scripts in `home/scripts.nix` (`launch-or-focus`, `open-link`, `webapp-launch`, `system-menu`, `screensaver`, `screensaver-run`, `screensaver-dismiss`) dispatch on the active session via `active_compositor` (`XDG_CURRENT_DESKTOP` with `-S` socket fallback for `UMBRIEL_SOCKET` / `NIRI_SOCKET`): `system-menu` calls `noctalia msg panel-toggle soul/umbriel-keybinds:panel` / `session-quit` on Umbriel (replacing Umbriel's fixed non-scrolling `cheatsheet-toggle` with Noctalia's multi-column scrollable `soul/umbriel-keybinds` overlay, categorized automatically via `# Umbriel Config GUI keybind groups:` generated from `bindEntries` in `home/umbriel.nix`); colour picking uses Noctalia v5.7's native `noctalia msg color-pick` on both compositors; and the window/output helpers use `umbriel windows --json` / `umbriel outputs --json` / `umbriel msg …` on Umbriel. Note that `umbriel msg spawn` takes one shell string (unlike `niri msg action spawn -- argv…`), so scripts quote argv with `sh_quote_cmd`.

The lock screen is Noctalia's own (its own PAM context, raised via `WlSessionLock`). **Noctalia does not subscribe to logind's `Lock` signal**, so `loginctl lock-session` is a no-op — locking must go through `noctalia msg session lock`, which is what the `Super+Alt+L` bind and swayidle's `before-sleep` use. Media/brightness keybinds in `home.nix` still go through `wpctl`, `playerctl`, and `brightnessctl` (shell-agnostic).

App binds are **launch-or-focus** (Omarchy-style `Super+Shift+<letter>`: B Chromium, O Obsidian, S Slack, G Signal, M Spotify, N Luciole, A Hermes, C Claude; the other web apps are on the `Super+Alt+W` picker). niri has no native action for this, so `launchOrFocus` in `home.nix`'s `let` block is a `writeShellApplication` over `niri msg -j windows` + jq: arg 1 is a case-insensitive, anchored `.app_id` regex, the rest is the launch command. A match is focused (`focus-window --id`; repeat presses cycle through matches by window id), otherwise niri spawns the command (`niri msg action spawn --`). Electron apps report a different app_id on native Wayland vs. XWayland, so the regexes alternate between both spellings — check `niri msg -j windows` with the app open before changing one. Each bind carries a `hotkey-overlay-title` prop (`_props` in niri-nix) so the `Super+Shift+/` overlay shows a name instead of the store-path command.

The keybind cheat sheet is niri's own hotkey overlay (`Mod+Shift+/`; the startup splash is off via `hotkey-overlay.skip-at-startup`). The overlay shows every spawn bind, as its raw argv unless the bind has a title, so **every spawn bind carries `_props.hotkey-overlay-title = "…"`** — give any new one a title too. The exception is the F-row media/brightness keys, which use `hotkey-overlay-title = null` to stay out of the overlay: it can only show their raw keysym (`XF86AudioLowerVolume`), and the keycaps are already labelled. (niri parses KDL v1 via knuffel, so the bare `null` niri-nix renders is a real null, not the string "null".) `Mod+Alt+Space` opens the **system menu** (`systemMenu` in `home.nix`'s `let` block): a `writeShellApplication` that feeds a list of actions (lock, keybinds, power profile, keep-awake via `keepawake --toggle` — deliberately not Noctalia's caffeine, which blocks the idle lock too — backup now, open nixos-setup, suspend, log out, reboot, power off) to `noctalia dmenu`, Noctalia's launcher in dmenu mode (stdin items → stdout pick, exit 1 on cancel), so the picker is the same themed panel as `Mod+Space` rather than a second launcher. Nothing in it needs sudo; "Run backup now" starts a system unit and so raises Noctalia's polkit agent.

Screen capture comes in two layers. `Print` / `Ctrl+Print` / `Alt+Print` are niri's native screenshot actions and stay that way. On top of those, **Noctalia owns annotation and recording**, so no satty, grim or wf-recorder is involved:
- `Super+Alt+S` runs `noctalia msg screenshot-region`. With `shell.screenshot.annotate = true`, the capture opens in Noctalia's built-in annotation editor, and Done saves the PNG to `~/Pictures/Screenshots` and copies it to the clipboard.
- `Super+Alt+R` toggles recording of the focused output and `Super+Alt+Shift+R` toggles recording of a slurp-picked region. Both go through Noctalia's **official `noctalia/screen_recorder` plugin** (`plugins.enabled` plus `plugin_settings."noctalia/screen_recorder"` in `home.nix`), which also supplies a bar indicator that shows only while recording. Recordings land in `~/Videos/Recordings`.
- The plugin shells out to gpu-screen-recorder. It captures over KMS, so `programs.gpu-screen-recorder.enable` in `profiles/desktop.nix` is required for the setcap `gsr-kms-server` wrapper. KMS capture ignores niri's `block-out-from "screencast"` rules.
- Plugin code is **Nix-pinned** via `noctalia-official-plugins` and `noctalia-community-plugins` (`flake = false` inputs in `flake.nix`), mounted read-only via `programs.noctalia.settings.plugins.source` (`kind = "path"`, `auto_update = "none"`), with plugin runtime binaries (`slurp`) declared in `programs.noctalia.extraPackages`.
- Build-time `noctalia config validate` validates both plugin widget types and `plugin_settings` directly against the pinned store manifests.

Idle is driven by **Noctalia's own idle manager**, declared in `programs.noctalia.settings.idle.behavior` in `home.nix`: a `screensaver` behavior at `timeout = 300` (5 min) running the Omarchy-style `screensaver` script (below), a named `lock` behavior at `timeout = 600` (10 min) using Noctalia's native `action = "lock"` (not `command = "noctalia:session lock"` — that v4 syntax runs as a shell command in v5 and silently never locks), a `screen-off` behavior at `timeout = 660` (`locked_timeout = 60`) using Noctalia's native `screen_off` action, plus a named `hibernate` behavior at `timeout = 900` (15 min) running `suspend-unless-on-ac`. On battery that is `systemctl suspend-then-hibernate`, which suspends to RAM and hibernates `HibernateDelaySec` later (3h, set in `profiles/desktop.nix`), so hibernate lands at 3h 15m total idle. **On AC the sleep step is skipped but lock and screen-off still run** — the machine stays up for long jobs without sitting unlocked or lit. Those are the battery timings. **On AC, screensaver / lock / screen-off move to 15 / 20 / 21 min.** Noctalia's idle behaviors have no power condition, so `idleTimeouts` (`home.nix` let block) rewrites the three timeouts with `noctalia msg config-set`, which writes the `~/.local/state/noctalia/settings.toml` override layer and is reloaded live. It runs from Noctalia's `hooks` (`started`, `battery_charging`, `battery_discharging`, `battery_plugged`) and reads AC state from sysfs itself, so the hooks are only a trigger. Keep its battery numbers equal to the declared `idle.behavior` defaults. Lid close: on battery logind suspends (`HandleLidSwitch`); on AC it is ignored (`HandleLidSwitchExternalPower = "ignore"`), so niri's `switch-events.lid-close` locks instead. **swayidle** (in `home.nix`) is kept for one job only: its `before-sleep` hook locks (via `noctalia msg session lock`, resolved by absolute store path because the unit's PATH is minimal) ahead of a sleep Noctalia didn't initiate — i.e. a lid close on battery — since Noctalia has no lock-on-external-suspend hook.

**Screensaver** (`screensaver` / `screensaverRun` in `home/screensaver.nix`, on the system menu as "Screensaver"): Omarchy-style — a random spy- or hacker-movie quote with its speaker (the `screensaverQuotes` list, rendered to one wrapped text file each at build time; never the same one twice in a row), animated by `tte` (terminaltexteffects) with `--random-effect`, in a fullscreen black ghostty per enabled output (`--class=dev.sjr.screensaver`; the `window-rule` in niri/Umbriel settings makes that app-id open fullscreen + focused). The launcher focuses each output in turn and waits for its window to map, writes a monotonic timestamp into `$dir/ready` once placed, and refuses to start when `noctalia msg status` reports `locked`. Inside, once `$dir/ready` exists, any key, mouse movement/click (via terminal any-event mouse tracking, DECSET 1003), or focus leaving the window closes every screensaver window. Focus is watched through the compositor's event stream (`niri msg -j event-stream` / `umbriel subscribe windows,workspaces,layers`, held open on an fd and checked with the `read -t 0` builtin), so focus is only queried after an event, plus a fallback check every ~2 s; nothing is polled per tick. Dismissing within 5 s of `$dir/ready` returns straight to the desktop without locking; after 5 s, dismissing — or any other exit via `screensaver-run`'s `EXIT` trap (a crash, or the window closed from the compositor) — locks the session first so no path reveals the desktop unlocked; `tte` runs at its default 60 fps; the idle behavior's `resume_command = "screensaver --stop"` also covers input on resume from idle.

**Keep-awake** (`keepawake` in `home.nix`'s let block, on PATH): `keepawake <cmd…>` runs a job under a logind `sleep:handle-lid-switch` **block** inhibitor that is released when the job exits; `Mod+Alt+I` (`keepawake --toggle`) holds the same inhibitor indefinitely in a transient `keepawake.service` user unit, with a notification on each change. While held, the 15-min idle step's `systemctl suspend-then-hibernate` is refused once by logind (benign — Noctalia runs a behavior's command once per idle period, no retry) and a battery lid close does not suspend, but the session **still locks and blanks** (niri's lid-close bind and Noctalia's lock/screen-off are unaffected). It deliberately does **not** take `idle`, and it is deliberately **not** Noctalia's caffeine (`noctalia msg caffeine-toggle`): Noctalia treats any logind `idle` block — which is exactly what caffeine takes — as suppressing every idle behavior, the lock included.

### Voice dictation (voxtype)

Local, offline push-to-talk-style dictation via **voxtype** (the tool Omarchy uses), declared with home-manager's own `services.voxtype` module in `home.nix`. The engine is NVIDIA **Parakeet** TDT 0.6b v3 (int8), so the package is nixpkgs' `voxtype-onnx` — `voxtype-vulkan` is Whisper-only, and Whisper small.en kept returning empty or `♪♪` transcripts for longer clips. Parakeet runs on ONNX Runtime on the CPU (nixpkgs' onnxruntime has no MIGraphX/ROCm provider for the 840M). The model is a directory of files, so `pkgs/voxtype-parakeet-model.nix` is a `linkFarm` of `pkgs.fetchurl`s pinned to one Hugging Face commit of `istupakov/parakeet-tdt-0.6b-v3-onnx`, passed to `parakeet.model` as a store path — **not** the module's `loadModels`, which downloads imperatively at service start. The daemon is a systemd user unit on `graphical-session.target` and keeps the model loaded. **Hold Right Ctrl to talk**, release to transcribe and type. The key is read by voxtype's own evdev listener (`hotkey.key = "RIGHTCTRL"`, `mode = "push_to_talk"`), not a niri bind: niri binds fire on press only and can't bind a bare modifier. evdev needs the `input` group, which `users.users.sroberts` has. Text is typed with `wtype` (niri implements `zwp_virtual_keyboard_v1`), falling back to the clipboard; `audio.max_duration_secs = 300` caps a stuck key. Status and the live recording overlay come from the community Noctalia plugin `gabedunn/voxtype` (bar widget `voxtype` + `plugin_settings."gabedunn/voxtype".osd_enabled`), so voxtype's own OSD is off (`osd.enabled = false`). OpenWhispr, the previous dictation app (flake input + NixOS module + `DICTATION_KEY`), was removed in favour of this.

### Dev environments (direnv + flake templates)

Language toolchains are per-project, not global: a project carries its own `flake.nix` devShell plus an `.envrc` containing `use flake`, and **direnv + nix-direnv** (`programs.direnv` in `home.nix`) load it on `cd` and unload it on exit. nix-direnv caches the evaluated env in `.direnv/` and GC-roots it, so re-entry is instant and garbage collection doesn't break an open project (`.direnv/` is excluded from the restic backup and added to the global git ignores). `flake.nix`'s `templates` output scaffolds one: `nix flake init -t ~/nixos-setup#<python|node|rust|go>`, sourced from `templates/<name>/` (a minimal devShell `flake.nix`, `.envrc`, `.gitignore`). The template flakes are standalone — their own `nixos-unstable` input and `flake.lock` — so they don't follow this repo's nixpkgs, and are always referenced by local path, never `github:sroberts/nixos-setup`. They are still `.nix` files in this tree, so CI's `treefmt` check (`nix flake check`) covers them; keep them `nix fmt`-clean.

**mise coexists** as the *global* default toolchain (python/node/go everywhere). Both hook zsh's prompt and both edit PATH; devShell tools win inside a direnv project because (1) mise's `activate_aggressive` stays at its default `false`, and (2) direnv's hook is added by hand in `programs.zsh.initContent` under `lib.mkAfter` (with `programs.direnv.enableZshIntegration = false`) so its precmd runs after mise's. Don't flip either. The prompt is kept quiet with `hide_env_diff` / `warn_timeout = "30s"`; starship's `direnv` module (enabled in the `starshipConfigSeed` base config) shows load/allow state instead.

### Power & hardware (Framework 13 / Ryzen AI 300 series)

`hosts/sjr-fw13/default.nix` owns all Framework 13 AMD hardware specifics: `framework-amd-ai-300-series` from `nixos-hardware`, pinned 6.18 LTS kernel (+ `framework-laptop-kmod` cert fix), `power-profiles-daemon` with `tlp` explicitly disabled, `framework-tool-tui`, Goodix `fprintd` + PAM hooks, and `ollama-rocm` Radeon 840M (`gfx1152` → `11.5.0`) iGPU settings. `profiles/desktop.nix` stays hardware-agnostic (setting `power-profiles-daemon.enable = lib.mkDefault true`), and headless servers (`profiles/server.nix`) enable neither.

## Editing patterns

- **Adding a system-wide package**: append to `environment.systemPackages` in `profiles/base.nix` (every host), `profiles/desktop.nix` (desktops/laptops), or `profiles/server.nix` (servers).
- **Adding a user CLI tool**: append to `home.packages` in `home/packages.nix` (and `profiles/home-server.nix` if it belongs on headless servers too). Prefer this over system packages unless the tool needs to be on PATH for other users or services.
- **Adding a web app** (a site in its own Chromium `--app` window with a launcher entry): add one attr to `webApps` in `home/webapps.nix` — `name`, `url` (or `tailnetHost` + `path` for a self-hosted service; the tailnet suffix is read from tailscaled at launch because this repo is public), and an `icon` (a store path: `pkgs.fetchurl` at a pinned commit for public icons, a file under `assets/webapps/` for a private repo's, or an Adwaita icon). **Outpost apps** (the user's self-hosted services, each its own tailnet node behind Outpost's login gateway) are just `tailnetHost = "<tailscale_name>"; path = "/";`. `xdg.desktopEntries` generates `webapp-<key>.desktop`, and the entry is also listed in the `Mod+Alt+W` picker (`webappMenu`, `noctalia dmenu`) with no extra step. Everything launches through `webapp-launch`, which works out the window's app-id from the final URL and **focuses an open window instead of opening a second** (via `launch-or-focus`); right-click actions pass `--new` to always open one. The app-id is `chrome-<host>_<path>-Default` with `/` → `_` (e.g. `chrome-claude.ai__-Default`). The path is part of it and the query is not, so actions must stay on the start path. Claude also has a direct bind, `Mod+Shift+C`, and the colour picker is on `Mod+Alt+C`. Don't use Chromium's "Install page as app": it writes non-reproducible `chrome-<extid>-Default.desktop` files, and a PWA installed next to a declared entry shows up as a second launcher item whose windows nothing here recognises.
- **Adding a language toolchain for one project**: don't add it to `home.packages` — scaffold a devShell with `nix flake init -t ~/nixos-setup#<template>` in that project. **Adding a new template**: create `templates/<name>/` (`flake.nix` + `.envrc` with `use flake` + `.gitignore` with `.direnv/`), add a `templates.<name>` entry (`path` + `description`, `inherit welcomeText`) in `flake.nix`, `git add` it, and verify with `nix flake init -t <repo>#<name>` in a scratch dir plus `nix develop -c <tool> --version`.
- **Adding an imperative install step** (something not in nixpkgs): prefer packaging it under `pkgs/` first; if it truly needs mutable runtime state, add a `home.activation.<name>` block in `home/activation.nix` following the existing `lazyvimStarter` / `umbrielOutputsSeed` patterns — guard with an existence check so reruns are idempotent.
- **Bumping niri or Noctalia independently of nixpkgs**: `nix flake update niri` (or `noctalia`). The `--update-input` form on `nix flake lock` is deprecated since Nix 2.19.
- **Adding a new host**: run `nix run .#new-host -- [--profile desktop|server] <name>` on the target machine (see `hosts/README.md`). It scaffolds `hosts/<name>/` and the flake auto-discovers it — no `flake.nix` edit. Anything machine-specific (role profile import, hostname, `nixos-hardware` model module, host-specific services, `hardware-configuration.nix`) goes in that directory; shared config stays in `profiles/` and `modules/`.
- **`allowUnfree` is on** (`nixpkgs.config.allowUnfree = true`) for `lmstudio`, `typora`, `1password`. Unfree additions are fine.

## Secure Boot

Lanzaboote is a deliberate **post-install** step, not part of the initial build. The `lanzaboote` flake input in `flake.nix`, plus its module import and `boot.lanzaboote` block in `profiles/desktop.nix`, are all commented out. Enabling them before keys are enrolled in the firmware will brick the boot. The full runbook is in `secure-boot.md`; touch those commented blocks only when following it.

The lanzaboote block uses `lib.mkForce` to override systemd-boot; `lib` is already in `profiles/desktop.nix`'s function arguments (`{ config, lib, pkgs, inputs, ... }`), so no signature change is needed.

## What's *not* declarative (by design)

Listed in `home.activation.todoMd` (the generated `~/TODO.md`): authenticating Claude Code, signing into 1Password / Gmail / GitHub / Slack / Discord / Signal / Zoom, joining Tailscale, setting wallpaper in Noctalia (its Material You-style theme derives from the wallpaper and auto-syncs to `noctalia-greeter` via `passwordless-sync-users` + `shell.greeter_sync.auto_sync`), Obsidian Sync, Typora license, Chromium extensions, `sudo fwupdmgr update`. These are credentials, account state, and firmware updates — not something Nix should own.

Ollama models are **not** on that list: `services.ollama.loadModels` in `profiles/desktop.nix` pulls them declaratively on first start via `ollama-model-loader.service`.

## Reference docs in this repo

- **`INSTALL.md`** — Single canonical install runbook for the Framework 13 AMD host (`sjr-fw13`): partition → encrypt → install → set up the working copy → verify. Other desktop machines follow the same shape (Calamares base → `scripts/new-host.sh` → `nixos-rebuild`) with different hardware-specific values; `INSTALL.md` is the template. Includes the auth model (token for the clone, then build from the local path so Nix never sees the token), the "Stack at a glance" rationale table, known gotchas, and Arch+DankLinux migration notes.
- **`hosts/sjr-outpost/README.md`** — Bootstrap and Outpost setup runbook for the Raspberry Pi 4 server (`sjr-outpost`): flash official NixOS aarch64 SD image → `nixos-rebuild switch --flake .#sjr-outpost` → `tailscale up` → Outpost gateway/user/app setup.
- **`hosts/README.md`** — The per-host layout, profile overview (`base`, `desktop`, `server`), and the runbook for standing up a new machine with `scripts/new-host.sh` (deterministic config across different hardware).
- **`secure-boot.md`** — lanzaboote enrollment runbook (hardware-agnostic for the `sbctl` steps; Framework-specific BIOS quirks flagged inline), including optional TPM2 LUKS auto-unlock and recovery from a bricked boot.
- **`backup.md`** — Backup runbook for the restic-to-USB-drive setup configured in `profiles/desktop.nix`: running a backup on demand, verifying one landed, browsing snapshots as directories (`restic mount`), restoring a single file or the whole home, preparing a replacement drive, and troubleshooting. Note the two things Nix does not own here — a labelled physical drive and the password at `/etc/restic/home-password`, which is the only key to the repo.
- **`canary.md`** — Canarytokens host-defense runbook for `modules/canary.nix`: minting tokens at `canarytokens.org/nest/`, running `sudo canary-setup`, verifying with `sudo canary-status` / `sudo canary-test`, rotating tokens, and keeping manage URLs strictly in 1Password.
- **`CONTRIBUTING.md`** — Branch/PR workflow and the per-merge checks. Every change goes through a feature branch and a PR; the repo blocks squash and rebase merges, so use `gh pr merge --merge`.
