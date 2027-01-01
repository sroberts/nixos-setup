# Changelog

All notable changes to this NixOS flake are documented in this file.

Every PR **must** add a concise entry under `## [Unreleased]` (or the current date section) before merging.

## [Unreleased]

### Added
- **Cross-arch fleet push-deploy (`#180`)** (`flake.nix`, `hosts/sjr-fw13/default.nix`, `hosts/sjr-outpost/default.nix`, `home/packages.nix`, `hosts/sjr-outpost/README.md`, `CLAUDE.md`): enabled `boot.binfmt.emulatedSystems = [ "aarch64-linux" ]` on `sjr-fw13`, wired `deploy-rs` (`deploy.nodes.sjr-outpost` with `magicRollback = true` + `pkgs.deploy-rs` on PATH), added `@wheel` to `nix.settings.trusted-users` on `sjr-outpost`, and documented remote push-deploy + optional Attic/Cachix binary cache options.
- **Flake app `nix run .#new-host` (`#226`)** (`flake.nix`, `scripts/new-host.sh`, `hosts/README.md`, `INSTALL.md`, `README.md`, `CLAUDE.md`): wrapped `scripts/new-host.sh` in `pkgs.writeShellApplication` with pinned `runtimeInputs` and build-time `shellcheck`, exposed as `apps.<system>.new-host` for both `x86_64-linux` and `aarch64-linux`, and added `--help`.
- **Weekly Nix store deduplication (`#219`)** (`profiles/base.nix`): enabled `nix.optimise.automatic = true` across all hosts so a weekly timer hard-links duplicate store files without slowing down individual builds.
- **Weekly `flake.lock` update workflow (`#212`)** (`.github/workflows/flake-update.yml`, `.github/workflows/check.yml`, `CLAUDE.md`): added a scheduled weekly Monday GitHub Action (plus `workflow_dispatch`) that runs `nix flake update`, summarizes changed inputs using `home/scripts/os-update-lock-diff.jq`, opens/updates the `ci/flake-update` PR, and invokes reusable `check.yml` (`workflow_call`) directly against the updated branch so checks always run even with stock `GITHUB_TOKEN`.
- **NixOS VM tests for `canary` and `outpost` modules (`#221`)** (`tests/canary.nix`, `tests/outpost.nix`, `flake.nix`, `CLAUDE.md`): added `pkgs.testers.runNixOSTest` integration tests wired into `checks.<system>.{canary-test,outpost-test}` verifying `canary` (inert boot + synthetic manifest deployment, `0600` ownership, `auditctl` watches, `canary-watch` sandboxing, `canary-status`) and `outpost` (`outpost.service` socket readiness, `outpost list`, `outpost-backup.timer`/`outpost-backup.service`).
- **System-wide `quick-ask` entry point (`#237`)** (`home/scripts.nix`, `home/packages.nix`, `home/niri.nix`, `home/umbriel.nix`, `home/ai.nix`): added `quick-ask` (local Ollama `fast` model first via `gum` + `glow`, with one-keystroke hand-off to `claude -p`, interactive Claude Code, local `agent` model, or clipboard), wired floating Ghostty window rules (`dev.sjr.quick-ask`) and `Mod+Alt+A` across both niri and Umbriel, and added it to `system-menu` and `MACHINE.md`.
- **Local LLM post-processing & prompt profile for `voxtype` (`#236`)** (`home/scripts.nix`, `home/ai.nix`, `home/niri.nix`, `home/umbriel.nix`): added `voxtype-postprocess` (calls local Ollama `fast` model with 8s timeout and graceful raw fallback), wired `[output.post_process]` (`cleanup`) and `[profiles.prompt]` (`prompt`), and bound `Mod+Alt+V` across both niri and Umbriel to toggle prompt-profile dictation.
- **Generated shared agent machine map (`#238`)** (`home/ai.nix`): generated a concise Nix-sourced `MACHINE.md` (fleet hosts, Ollama model roles, shared MCP servers, helper scripts, and `comma` / devShell guidance) and wired it into `~/.config/ai/MACHINE.md`, Claude Code (`~/.claude/CLAUDE.md`), Antigravity (`~/.gemini/config/GEMINI.md`), Hermes (`~/.hermes/AGENTS.md`), and Crush (`options.global_context_paths`).
- **Unified Nix MCP server config across all agents (`#233`)** (`home/ai.nix`, `home/scripts.nix`, `home/options.nix`): defined `context7`, `github` (via a `github-mcp` stdio wrapper using `pkgs.github-mcp-server` + `gh auth token`), `memory`, `playwright`, and `agent-browser` once in `home/ai.nix` and rendered them into Crush (`crush.json`), Claude Code (`~/.claude.json` via jq merge), Hermes (`services.hermes-agent.settings.mcp_servers`), and Antigravity CLI (`~/.gemini/config/mcp_config.json`).
- **Home Manager backup extension (`#240`)** (`flake.nix`): set `home-manager.backupFileExtension = "hm-bak"` in `mkHost` so switches move aside colliding unmanaged files instead of aborting activation.
- **Backup status Noctalia bar widget & panel (`sroberts/backup-status`)** (`assets/noctalia-plugins/backup-status/`, `home/noctalia.nix`, `profiles/desktop.nix`, `CLAUDE.md`): added a local Luau Noctalia v5 plugin (mounted via `kind = "path"` `local` source) showing live `restic-backups-home` status, hover tooltip with last snapshot age/drive free space/next hourly run, an attached dropdown panel with a Polkit-backed **Back up now** trigger (`systemctl start --no-block`) and **Logs** pager, and completion notifications; excluded `~/.gvfs` from `services.restic.backups.home` so hourly snapshots exit 0 cleanly instead of exit 3 on the user-owned FUSE mount.
- **Silent graphical boot (`boot.plymouth`)** (`profiles/desktop.nix`): enabled Plymouth with quiet kernel logging (`quiet`, `splash`, `udev.log_level=3`, `rd.udev.log_level=3`, `boot.consoleLogLevel = 3`) so cold boot transitions cleanly from the vendor logo and LUKS prompt into `noctalia-greeter`.
- **Desktop responsiveness (`ananicy-cpp` + `zramSwap`)** (`profiles/desktop.nix`): enabled `services.ananicy` (`ananicy-cpp` + `ananicy-rules-cachyos`) to keep Umbriel/PipeWire smooth during builds, and high-priority `zramSwap` (`priority = 100`, `memoryPercent = 25`) ahead of the LUKS hibernation swap.
- **Authenticated GitHub flake fetches in CI** (`.github/workflows/check.yml`): passed `access-tokens = github.com=${{ secrets.GITHUB_TOKEN }}` to eliminate transient GitHub API `429` rate-limit failures.
- **niri blur & rounded corners** (`#202`, `home/niri.nix`, `home/noctalia.nix`): global `geometry-corner-radius 10` + `clip-to-geometry` + `background-effect` blur (xray off for Noctalia layers, blur on the window switcher), Ghostty `opacity 0.92`, frosted bar (`background_opacity = 0.85`), and `notification.layer = "top"` so toasts stay under the screensaver.
- **Noctalia v5 plugins** (`home/noctalia.nix`, `home/scripts.nix`): enabled `samxu29/umbriel-scratchpad`, `prponkshe/umbriel-displays`, `davemhammer/tailscale`, `noctalia/notes`, and `noctalia/wallpaper_depth` (with NixOS-native `numpy`/`onnxruntime`/`pillow` in `extraPackages`), added bar widgets for Umbriel scratchpads and Tailscale, and wired Displays, Notes, and Wallpaper depth into `system-menu`.
- **Writable Umbriel display layout** (`home/umbriel.nix`, `home/activation.nix`): moved `[output.*]` into `~/.config/umbriel/outputs.toml` (seeded once by `home.activation.umbrielOutputsSeed` and included via `include.optional.files = [ "outputs.toml" "noctalia.toml" ]`) so `prponkshe/umbriel-displays` persists live monitor adjustments cleanly.
- **Changelog policy** (`CHANGELOG.md`, `CLAUDE.md`, `CONTRIBUTING.md`, `.github/pull_request_template.md`): required updating `CHANGELOG.md` before merging every PR.

### Changed
- **Split `profiles/desktop.nix` into focused modules (`#242`)** (`profiles/desktop.nix`, `profiles/desktop/`, `CLAUDE.md`): split the 654-line desktop profile into `boot-power.nix`, `backup.nix`, `audio-network.nix`, `greeter.nix`, `ollama.nix`, and `apps.nix` behind a thin `profiles/desktop.nix` entrypoint (zero behavior change; `nvd diff` reports zero package/selection changes, `+0B`).
- **Extracted helper scripts to `home/scripts/*.sh` (`#220`)** (`home/scripts.nix`, `home/scripts/`): moved all inline `writeShellApplication` script bodies out of `home/scripts.nix` (1,329 → ~200 lines) into standalone `.sh` files (plus `os-update-lock-diff.jq`) wired via `builtins.readFile` and `runtimeEnv`, keeping build-time `shellcheck` intact.
- **Exposed `pkgs/` as flake packages and `overlays.default` (`#239`)** (`flake.nix`, `pkgs/anthropic-cli.nix`, `profiles/base.nix`, `home/`): moved `anthropic-cli` out of `profiles/base.nix` into `pkgs/anthropic-cli.nix`, auto-discovered `pkgs/*.nix` as `overlays.default` (applied in `mkHost`) and `packages.<system>.<name>` (so `nix build .#tally` etc. work directly), and replaced `config.my.packages` with `pkgs.<name>`.
- **Fetch `hermes-agent` via archive tarball URL (`#216`)** (`flake.nix`, `flake.lock`): switched `inputs.hermes-agent.url` from `github:` (`api.github.com/repos/.../tarball`) to `https://github.com/NousResearch/hermes-agent/archive/refs/tags/v0.23.3.tar.gz` (`codeload.github.com`) to avoid intermittent GitHub API `429` rate-limit failures in CI without triggering Nix 2.24 vs 2.35 `git+https` `.gitattributes` CRLF hash skew.
- **Ollama Flash Attention + 8-bit KV cache (`#234`)** (`hosts/sjr-fw13/default.nix`): enabled `OLLAMA_FLASH_ATTENTION = "1"` and `OLLAMA_KV_CACHE_TYPE = "q8_0"` on `sjr-fw13` to halve KV cache memory for long-context local models (Hermes 131K context).
- **Trimmed Ollama models to three roles (`#235`)** (`profiles/desktop.nix`, `home/options.nix`, `home/ai.nix`, `home/activation.nix`): reduced `services.ollama.loadModels` from 8 models to 3 named roles (`agent` = `qwen3.6:35b-a3b`, `fast` = `nemotron-3.5-bolt:e4b`, `alt` = `gemma4:26b-a4b`), exposed them via `config.my.ai.models`, and aligned Hermes and Crush (`large` = `agent`, `small` = `fast`) to the same set.
- **Declarative packages for `TODO.md` manual installs (`#225`)** (`home/packages.nix`, `home/ai.nix`, `home/activation.nix`): added `pkgs.jsongrep` (`jg`) and `pkgs.playdate-sdk` to `home.packages`, wired `PLAYWRIGHT_BROWSERS_PATH` (`pkgs.playwright-driver.browsers`) and `AGENT_BROWSER_EXECUTABLE_PATH` (`pkgs.chromium`) into Crush's browser MCPs, and dropped those three manual install bullets from `~/TODO.md`.
- **Pinned Crush MCP servers (`#214`)** (`home/ai.nix`): replaced unversioned `npx -y` commands for Crush's `memory`, `playwright`, and `agent-browser` MCP servers with locked nixpkgs store paths (`pkgs.mcp-server-memory`, `pkgs.playwright-mcp`, `pkgs.agent-browser`) and dropped the multi-minute cold-download timeouts.
- **Pinned CyberChef, Impeccable, and Unslop (`#213`)** (`pkgs/impeccable-skill.nix`, `pkgs/unslop-skill.nix`, `home/default.nix`, `home/packages.nix`, `home/activation.nix`, `CLAUDE.md`): replaced the switch-time `cyberchef` curl/unzip hook with `pkgs.cyberchef` (ships `/bin/cyberchef` + `.desktop`), replaced the switch-time `npx impeccable install` hook with a hash-pinned `impeccable-skill` derivation (`skill-v4.13.22` + static `engine-v0.1.57`), and added `heydamir/unslop` (`unslop-skill`), linking both skills via `home.file` into `~/.claude/skills/` and `~/.gemini/skills/`.
- **Pinned LazyVim starter (`#223`)** (`flake.nix`, `flake.lock`, `home/activation.nix`): added `lazyvim-starter` (`github:LazyVim/starter`, `flake = false`) as a flake input and changed `home.activation.lazyvimStarter` to copy once from the Nix store instead of running `git clone` at switch time.
- **Declarative `framework` Claude skill (`#222`)** (`home/activation.nix`): replaced `home.activation.frameworkSkill` with `home.file.".claude/skills/framework/SKILL.md"` (`force = true`).
- **Removed one-time `wishlistTsCredMigrate` activation hook (`#224`)** (`home/activation.nix`): deleted the completed `~/.config/wishlist` → `~/.config/wishlist-ts/oauth` migration hook after confirming `~/.config/wishlist` is gone and `~/.config/wishlist-ts/oauth` is in place on `sjr-fw13`.
- **Flake inputs updated (2026-12-27)** (`flake.lock`, `home/packages.nix`, `CLAUDE.md`): bumped `nixpkgs` (`0bb8272` → `08188e7`), `claude-code-nix` (`2.1.330` → `2.1.358`), `home-manager`, `niri`, `umbriel` (`1.0.0` → `1.1.0`), `luciole`, `noctalia-greeter`, Noctalia official/community plugins, `nixos-hardware`, `rust-overlay`, and `nix-index-database`; added a temporary `pythonMetadataCheckPhase` override on `q-text-as-data` in `home/packages.nix` until nixpkgs fixes its wheel metadata name (`q` vs `q-text-as-data`).
- **Noctalia v5.7.0 → v5.8.0** (`#202`, `flake.nix`, `flake.lock`).
- **Window switcher & workspace toggle binds** (`home/umbriel.nix`, `home/niri.nix`): swapped `Super+Tab` to Noctalia's `window-switcher` overlay and moved previous-workspace toggle (`workspace-focus-last` / `focus-workspace-previous`) to `Alt+Tab` across both compositors.
- **Screensaver focus watching is event-driven** (`home/screensaver.nix`): each window reads the compositor's event stream (`niri msg -j event-stream`, `umbriel subscribe`) instead of running `focused-window` + `jq` every 0.1 s, with a ~2 s fallback check. About 20 processes a second per output while idle drops to a few per minute.

### Fixed
- **Umbriel scratchpad bar icons** (`home/noctalia.nix`): disabled `show_label` and `active_indicator` on `widget.umbriel_scratchpad` (`samxu29/umbriel-scratchpad:bar`) so multi-character scratchpad names (`spotify`, `term`, `monitor`, `stash`) no longer overflow the fixed 13px badge circle and the active dot no longer clips into app icons.
- **Screensaver lock-on-exit, 5 s grace window, mouse wake, and 60 fps** (`home/screensaver.nix`): added a 5-second unlock-free grace window after the screensaver becomes ready (measured monotonically via `/proc/uptime` in `$dir/ready`), plus terminal any-event mouse tracking (`DECSET 1003`) so both keyboard and mouse movement dismiss the screensaver (unlock-free within 5 s, locking after) even when started manually outside an idle period; once 5 s elapses, `screensaver-run`'s `EXIT` trap locks on every exit path (including crashes and compositor window closes). `tte` drops from 120 to its default 60 fps, which halves idle GPU redraws (ghostty plus Umbriel's scanline effect) and plays effects at their designed speed.

## 2026-12-20

### Added
- **Umbriel hotkey overlay** (`#203`): replaced the single-column `keybinds-menu` dmenu script with Noctalia's multi-column scrollable `soul/umbriel-keybinds` panel on `Super+Shift+/` and `system-menu`, categorized automatically from `bindEntries` via `my.umbriel.extraHeader` and `modules/umbriel-validate.nix`.

### Removed
- **Cursor trail effect** (`#204`): removed `effects.cursor = "trail"` and its shader include from `home/umbriel.nix`.

## 2026-12-17

### Added
- **Umbriel 1.0 & Wayland desktop polish** (`#199`): enabled `NIXOS_OZONE_WL = "1"` and `general.xwayland_native_resolution = true`, home-row overview jump shortcuts (`asdfghjklqwertyuiop`), per-app scrolling ribbon widths, sticky `term`/`monitor` (`Super+Alt+B`)/`spotify` (`Super+Alt+M`) scratchpads, spring window transitions (`reveal`/`squash`), and CRT scanlines on `dev.sjr.screensaver`.

## 2026-12-15

### Changed
- **Agent & repo docs** (`#196`): added agent quick-start, rules, gotchas, and current state tables to `CLAUDE.md`, symlinked `AGENTS.md -> CLAUDE.md`, and refreshed `README.md`.

## 2026-12-14

### Added
- **`treefmt-nix` & build-time Umbriel validation** (`#182`): added `treefmt.nix` (`deadnix`, `statix`, `nixfmt`) for bare `nix fmt` + `nix flake check`, plus `modules/umbriel-validate.nix` running `umbriel config validate -c` at build time.

### Changed
- **Framework 13 host refactor** (`#183`): switched `sjr-fw13` to `framework-amd-ai-300-series` and moved hardware-specific kernel, power, fingerprint, and ROCm Ollama config from `profiles/desktop.nix` to `hosts/sjr-fw13/default.nix`.
- **Umbriel default layout** (`#197`): made `scrolling` the default layout across all outputs.

### Removed
- **Zellij** (`#198`): removed `programs.zellij` and its Noctalia community template entry.
