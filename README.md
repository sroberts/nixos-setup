# Quartermaster

A keyboard-driven, local-first Linux desktop for developers, declared in one NixOS flake.

Daily-driven · Umbriel · Noctalia v5 · NixOS unstable · MIT

![Umbriel scrolling workspace with translucent Ghostty, Neovim, and btop](assets/screenshots/workspace.webp)
*Tiled Ghostty (`0.92` opacity) with Umbriel blur, 10 px rounded corners, and Material You theming (`nvim` + `btop`): [home/umbriel.nix](home/umbriel.nix), [home/noctalia.nix](home/noctalia.nix), [home/shell.nix](home/shell.nix)*

Every choice is already made: the compositor, the shell, the keybinds, the idle timings, the backups, the firewall. Each one sits next to a comment that explains why. Wipe the disk, clone the repo, rebuild, and you get the same machine back. It is meant to be read, forked, and borrowed from, not imported whole: hosts hardcode my user and hardware, and the flake exports no `nixosModules`.

## Why

A modern Linux desktop is hundreds of small decisions, usually made one at a time in dotfiles that drift until nobody remembers why. This repo makes them once, in code. The opinions:

- **Declared, or it doesn't exist.** No hand-edited config files and no `curl | sh` installers. What Nix can't own, like sign-ins and firmware updates, lands in a generated `~/TODO.md`: [home/activation.nix](home/activation.nix).
- **Keyboard first, windows on a scrolling strip.** Umbriel lays windows out on a scrolling strip. `Super+Shift+<letter>` focuses an app if it's open and launches it if not, and every bind has a title in the `Super+Shift+/` overlay: [home/umbriel.nix](home/umbriel.nix), [home/umbriel.nix](home/umbriel.nix).
- **One shell for everything.** Noctalia draws the bar, launcher, menus, notifications, lock screen, and greeter, themed from the wallpaper. Every picker, including the `Super+Alt+Space` system menu, uses the same panel: [home/noctalia.nix](home/noctalia.nix).
- **AI runs on the laptop first.** Ollama on the integrated GPU, offline push-to-talk dictation, and a `quick-ask` popup that hands off to Claude in one keystroke: [home/ai.nix](home/ai.nix).
- **Locked down by default, even in public.** Unknown USB devices are blocked, firewall ports open only on Tailscale or while the app runs, and canary tripwires randomize their secrets on the device so this public repo doesn't reveal them: [modules/canary.nix](modules/canary.nix).
- **Toolchains belong to projects.** Each project carries a dev shell that direnv loads on `cd`; `mise` is only the global fallback: [templates/](templates/).

## The stack, and why

Several of these were picked after the obvious choice broke; the comment next to each one in the repo says what went wrong.

| Layer | Choice | Why |
|---|---|---|
| Base | NixOS unstable, one flake, one nixpkgs | Every input follows the same nixpkgs, so the compositor, mesa, and glibc always come from one set. A skew between them once black-screened the login ([flake.nix](flake.nix)). |
| Kernel | 6.18 LTS, pinned | 7.3.0 froze on hibernate entry. Any kernel move gets a manual hibernate test ([hosts/sjr-fw13/default.nix](hosts/sjr-fw13/default.nix)). |
| Compositor | Umbriel | A scrolling tiler from the same ecosystem as the shell, with its config checked at build time ([home/umbriel.nix](home/umbriel.nix)). |
| Shell | Noctalia v5, as a systemd user unit | Not a compositor autostart: a rebuild used to leave the old bar running next to the new one ([home/noctalia.nix](home/noctalia.nix)). |
| Menus | `noctalia dmenu` | No rofi, wofi, or fuzzel. One themed panel for every picker. |
| Lock | Noctalia's lock, called directly | The shell ignores logind's lock signal, so `loginctl lock-session` would do nothing. Lid close, idle, and the screensaver all call `noctalia msg session lock`. |
| Auth | Fingerprint, then YubiKey | Either one answers `sudo` and polkit prompts. Both are off at login on purpose: only a typed password unlocks the login keyring ([profiles/desktop/security.nix](profiles/desktop/security.nix)). |
| Idle | Noctalia idle manager + power hooks | Timings are rewritten when the charger goes in or out. On AC it never sleeps, but still locks and blanks. |
| Keep-awake | logind sleep inhibitor | Deliberately not the shell's caffeine mode, which also blocks the lock screen. |
| Power | power-profiles-daemon, not TLP | power-saver on battery, balanced on AC, a manual performance pick left alone. Charging stops at 80%. |
| Capture | Noctalia annotate + gpu-screen-recorder | Region shots open in the shell's editor; recording is a pinned plugin. No satty, grim, or wf-recorder. |
| Dictation | voxtype + Parakeet TDT 0.6b, on CPU | Replaced Whisper, which returned empty transcripts on long clips. The model is pinned in the Nix store ([pkgs/voxtype-parakeet-model.nix](pkgs/voxtype-parakeet-model.nix)). |
| Local LLMs | Ollama on ROCm | The Radeon 840M (`gfx1152`) runs as `gfx1150`. Models are listed in config and pulled on first start ([profiles/desktop/ollama.nix](profiles/desktop/ollama.nix)). |
| Apps | Ghostty, Luciole, Chromium `--app` | Web apps are declared, not installed from the browser, so there are no duplicate launchers ([home/webapps.nix](home/webapps.nix)). |
| Backups | restic: hourly USB, daily over Tailscale | The repo password lives on the machine, outside Nix, because this repo is public ([backup.md](backup.md)). |
| Secrets | On the machine or in 1Password | Never in git. LUKS UUIDs and public keys are identifiers and are committed on purpose. |
| Updates | `os-update` + a weekly CI PR | Nothing activates on its own. Every bump is a branch, a build, a package diff, and a PR. |

## Built here

Where nothing off the shelf fit, the repo has its own tool, declared in Nix with pinned dependencies ([home/scripts.nix](home/scripts.nix) unless noted).

| Tool | Key | What it does |
|---|---|---|
| `launch-or-focus` | `Super+Shift+B/O/S/G/M/N/A/C` | Focus an app if it's open, cycle its windows on repeat presses, launch it if not. Matches Electron apps under both Wayland and XWayland names. |
| `system-menu` | `Super+Alt+Space` | Lock, keybinds, power profile, keep-awake, back up now, suspend, log out, reboot. Nothing needs sudo. |
| `webapp-launch` | `Super+Alt+W` | Each declared site in its own app window; a second launch focuses the open one ([home/webapps.nix](home/webapps.nix)). |
| `quick-ask` | `Super+Alt+A` | A floating prompt answered by the local model, with one key to hand off to Claude or the clipboard. |
| Dictation relay | hold Right Ctrl | A sandboxed system service reads only Right Ctrl, so your user and any AI agent running as you can't read raw keystrokes. `Super+Alt+V` dictates a cleaned-up prompt ([modules/voxtype-hotkey.nix](modules/voxtype-hotkey.nix)). |
| `screensaver` | 5 min idle | A spy-movie quote animated fullscreen on every screen. Input within 5 seconds returns to the desktop; after that every exit locks ([home/screensaver.nix](home/screensaver.nix)). |
| `keepawake` | `Super+Alt+I` | Holds off sleep and lid-suspend while the screen still locks. |
| `lock-secrets` | before sleep | Clears cached SSH agent keys and the clipboard before every suspend or hibernate, and sleep waits until it is done; `lock-secrets --all` also locks the login keyring. |
| `usbguard-menu` | `Super+Alt+U` | Notifies on blocked devices, allows one for the session, or copies a serial-free rule to commit. |
| Backup status | bar widget | A Noctalia plugin written for this repo: snapshot age, free space, next run, "back up now", logs ([assets/noctalia-plugins/backup-status/](assets/noctalia-plugins/backup-status/)). |
| Canary tripwires | `sudo canary-setup` | Honeyfiles, fake cloud keys, and login tripwires, randomized on the device ([modules/canary.nix](modules/canary.nix)). |
| `os-update` / `os-diff` | CLI | Update inputs in a throwaway worktree, build, diff the packages, open a PR; show what any past rebuild changed. |

<details>
<summary>More screenshots</summary>

| | |
|---|---|
| ![Clean desktop with full-width Noctalia frosted bar](assets/screenshots/desktop.webp)<br>*Full-width frosted Noctalia v5 bar and wallpaper-driven palette: [home/noctalia.nix](home/noctalia.nix)* | ![Noctalia dmenu system-menu hub](assets/screenshots/system-menu.webp)<br>*`system-menu` (`Mod+Alt+Space`), a Noctalia `dmenu` hub: [home/scripts/system-menu.sh](home/scripts/system-menu.sh)* |
| ![Noctalia blurred lock screen with fingerprint prompt](assets/screenshots/lockscreen.webp)<br>*Noctalia lock screen with fingerprint prompt, synced to `noctalia-greeter`: [profiles/desktop/greeter.nix](profiles/desktop/greeter.nix)* | ![Screensaver with terminaltexteffects spy-movie quotes](assets/screenshots/screensaver.webp)<br>*`tte` spy-movie quote screensaver: [home/screensaver.nix](home/screensaver.nix)* |

</details>

## Borrow a piece

You need Nix 2.19 or newer with flakes enabled (`experimental-features = nix-command flakes`).

Scaffold a per-project dev shell (`python`, `node`, `rust`, or `go`) in an empty directory:

```bash
nix flake init -t github:sroberts/quartermaster#python
git init && git add -A
nix develop -c python --version
```

The last command prints the devShell's Python version (`Python 3.14.11` at the time of writing). With direnv installed, `direnv allow` loads the shell on every `cd`.

| Piece | How to use it | What it does |
|---|---|---|
| devShell templates | `nix flake init -t github:sroberts/quartermaster#<python\|node\|rust\|go>` | Standalone `flake.nix` + `.envrc` + `.gitignore` ([templates/](templates/)) |
| Outpost module | `imports = [ "${quartermaster}/modules/outpost.nix" ];` | `services.outpost.*`: Outpost as a systemd service with a backup timer |
| Canary module | `imports = [ "${quartermaster}/modules/canary.nix" ];` | `services.canary.*`: honeyfiles, PAM tripwires, auditd watcher ([canary.md](canary.md)) |
| Impermanence module | `imports = [ "${quartermaster}/modules/impermanence.nix" ];` | `fleet.impermanence.*`: opt-in Btrfs wipe-on-boot root with a `/persist` allowlist ([provisioning.md](provisioning.md)) |
| Packages | `packages.<system>.<name>`, `overlays.default` | Derivations under [pkgs/](pkgs/) (`anthropic-cli`, `qq`, `tally`, `herdr-*`, ...) |

In the table, `quartermaster` is this repo added as a flake input (`inputs.quartermaster.url = "github:sroberts/quartermaster";`). `services.outpost.user` and `services.canary.user` default to `sroberts`, so set them to your own user.

To run the whole thing on your own hardware, fork it and follow [INSTALL.md](INSTALL.md) (Framework 13) or [hosts/sjr-outpost/README.md](hosts/sjr-outpost/README.md) (Pi 4). Then run `nix run .#new-host -- --profile desktop <hostname>` on the new machine ([hosts/README.md](hosts/README.md)).

## Runs on

The same flake manages every machine I run. Hosts are auto-discovered from `hosts/` across `x86_64-linux` and `aarch64-linux`, and every input follows one nixpkgs so nothing skews.

- **`sjr-fw13`** (`x86_64-linux`, `profiles/desktop.nix`): Framework 13 AMD (Ryzen AI 5 340 / Radeon 840M) laptop running Umbriel with the Noctalia v5 shell, on an encrypted disk with hibernation-capable swap. See [INSTALL.md](INSTALL.md).
- **`sjr-outpost`** (`aarch64-linux`, `profiles/server.nix`): headless Raspberry Pi 4 running [Outpost](https://github.com/sroberts/outpost) ([modules/outpost.nix](modules/outpost.nix)) for self-hosted services behind Tailscale and Outpost's login gateway. See [hosts/sjr-outpost/README.md](hosts/sjr-outpost/README.md).

![Fleet topology: sjr-fw13 and sjr-outpost on the tailnet and LAN, with the USB backup drive](assets/topology.webp)
*Generated from `nixosConfigurations` by [nix-topology](https://github.com/oddlama/nix-topology) (`nix build .#topology`): [topology.nix](topology.nix)*

## Where to start

- **Fresh install of the Framework 13 host:** [INSTALL.md](INSTALL.md). The default path uses the Calamares installer for an encrypted base, then layers this flake on top with `nixos-rebuild`, so you keep a rollback safety net. A manual LVM-on-LUKS layout is an appendix in the same file. For other hardware, pick a different `nixos-hardware` module and revisit the disk, swap, and hibernate choices.
- **Fresh install of the Pi 4 server:** [hosts/sjr-outpost/README.md](hosts/sjr-outpost/README.md).
- **Adding a host:** run `nix run .#new-host -- [--profile desktop|server] <name>` on the target machine ([hosts/README.md](hosts/README.md)). Hosts and their architectures are auto-discovered, so `flake.nix` needs no edit.
- **Changing a running system:** edit a `.nix` file, then `nh os switch`.
- **Enabling Secure Boot:** [secure-boot.md](secure-boot.md), only after the encrypted system boots reliably.
- **Restoring a file or recovering after disk loss:** [backup.md](backup.md).
- **Setting up Canarytokens tripwires:** [canary.md](canary.md).
- **Declarative disks with disko and impermanence:** [provisioning.md](provisioning.md).
- **Why something is the way it is:** the comments in `profiles/*.nix`, `modules/*.nix`, and `home/*.nix`, plus the "Stack at a glance" table in [INSTALL.md](INSTALL.md). [CLAUDE.md](CLAUDE.md) has the architecture notes.

## Day-to-day commands

Substitute `<host>` with a directory name under `hosts/` (`sjr-fw13`, `sjr-outpost`).

```bash
# Apply a config change (nh shows a package diff before elevating)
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

# Push-deploy the Pi from the laptop (deploy-rs, with automatic rollback)
deploy .#sjr-outpost

# Roll back the last activation
sudo nixos-rebuild --rollback switch

# Clean up old generations and free /nix/store
nix-collect-garbage -d                   # user generations
sudo nix-collect-garbage -d              # system generations
```

After every config edit you intend to keep, commit it. The repo is the source of truth, and drift between repo and machine is the bug this setup exists to prevent. Each host's `hardware-configuration.nix` is committed under `hosts/<name>/` (LUKS UUIDs are identifiers, not secrets), so the repo fully describes every machine.

## Repo layout

| Path | What it is |
|---|---|
| `flake.nix` | Inputs, host auto-discovery (`mkHost`), and the `formatter`, `checks`, `packages`, `overlays`, `apps`, `deploy`, and `templates` outputs. lanzaboote is commented out until [secure-boot.md](secure-boot.md). |
| `topology.nix` | Fleet diagram annotations for nix-topology (`nix build .#topology`, rendered to `assets/topology.webp`). |
| `treefmt.nix` | Formatter and lint config (`deadnix`, `statix`, `nixfmt`) behind `nix fmt` and `nix flake check`. |
| `profiles/base.nix` | Every host: Nix/GC policy, `nh`, locale, Tailscale, key-only SSH, Avahi, `zsh`, the user, core CLI tools, kernel hardening. |
| `profiles/desktop.nix` + `profiles/desktop/` | Laptop/desktop stack: boot and power (Plymouth, scx_bpfland, earlyoom), backups, audio and network, greeter, Ollama, GUI apps. |
| `profiles/server.nix` | Headless stack: NetworkManager, LAN + tailnet SSH, mDNS, `zramSwap`, capped journald, and `profiles/home-server.nix`. |
| `home.nix` + `home/` | Desktop home-manager config: Umbriel, Noctalia, helper scripts, shell, AI tools, web apps, packages, activation hooks. |
| `pkgs/` | Standalone `callPackage` derivations, exposed as `overlays.default` and `packages.<system>`. |
| `modules/` | Reusable NixOS modules: `outpost`, `canary`, `impermanence`, `voxtype-hotkey`, and the `umbriel-validate` home-manager module. |
| `tests/` | NixOS VM tests wired into `checks.<system>`. |
| `templates/` | devShell templates for `nix flake init -t`. |
| `disko/` | Opt-in declarative Btrfs disk layouts ([provisioning.md](provisioning.md)). |
| `hosts/<name>/` | Per-machine `default.nix` and committed `hardware-configuration.nix` ([hosts/README.md](hosts/README.md)). |
| `scripts/new-host.sh` | Host scaffolder behind `nix run .#new-host`. |
| `assets/` | Screenshots, wallpapers, Noctalia plugins, web app icons. |
| `CHANGELOG.md` | Notable changes, updated in every PR. |
| `CLAUDE.md` / `AGENTS.md` | Agent quick-start, rules, gotchas, and architecture notes (`AGENTS.md` is a symlink). |

## First time on a new machine

1. **Set your git identity in `home/shell.nix`** (`programs.git.settings.user.{name,email}`). The committed values are mine.
2. **Commit `flake.lock`** after the first build, so the next install reproduces the same input versions.
3. **Work through `~/TODO.md`**, generated on first activation: credentials, account sign-ins, firmware updates. These can't be declared.

## When something breaks

- **Build fails:** read the error from the bottom up. The cause is usually 5 to 15 lines above the final `error:` line.
- **System won't boot after a rebuild:** pick an older generation from the systemd-boot menu, then `sudo nixos-rebuild --rollback switch` to make it the default. Pair it with `git revert` so the repo matches the live system.
- **Disk filling up:** `nix-collect-garbage -d` as your user and as root (system generations live in a separate profile).
- **Firmware update breaks Secure Boot or TPM unlock:** expected. Re-enroll keys or fall back to the LUKS passphrase ([secure-boot.md](secure-boot.md)).

<details>
<summary>Vocabulary, if you're new to Nix</summary>

- **Flake:** a repo with pinned dependencies. Inputs go in `flake.nix` and get locked into `flake.lock`. Build with `--flake .#<host>`.
- **Module:** a `.nix` file that declares config options. `profiles/*.nix` are the system modules, `home.nix` and `profiles/home-server.nix` are the home-manager modules, and `modules/*.nix` hold reusable services.
- **home-manager:** manages user-scope config (dotfiles, user packages, shell) the way NixOS manages the system. Configured per user inside the NixOS config.
- **Generation:** an immutable snapshot of the system, created on every `nixos-rebuild switch`. Listed in the boot menu and in `/nix/var/nix/profiles/system-*-link`. Rolling back means booting or activating an older one.
- **`stateVersion`:** pinned to `26.05` here. It marks the schema version of stateful services so nixpkgs updates don't migrate them by surprise. Don't bump it without reading the release notes.

</details>

## Contributing, security, license

- Bug reports and small fix or doc PRs are welcome: [CONTRIBUTING.md](CONTRIBUTING.md).
- Report vulnerabilities privately: [SECURITY.md](SECURITY.md).
- Code is [MIT](LICENSE). Wallpapers under `assets/wallpapers/` and `assets/face.jpg` are not covered; they belong to their creators.
