# Changelog

All notable changes to this NixOS flake are documented in this file.

Every PR **must** add a concise entry under `## [Unreleased]` (or the current date section) before merging.

## [Unreleased]

### Added
- **Desktop responsiveness (`ananicy-cpp` + `zramSwap`)** (`profiles/desktop.nix`): enabled `services.ananicy` (`ananicy-cpp` + `ananicy-rules-cachyos`) to keep Umbriel/PipeWire smooth during builds, and high-priority `zramSwap` (`priority = 100`, `memoryPercent = 25`) ahead of the LUKS hibernation swap.
- **Authenticated GitHub flake fetches in CI** (`.github/workflows/check.yml`): passed `access-tokens = github.com=${{ secrets.GITHUB_TOKEN }}` to eliminate transient GitHub API `429` rate-limit failures.

## 2026-12-20

### Added
- **Umbriel hotkey overlay** (`#203`): replaced the single-column `keybinds-menu` dmenu script with Noctalia's multi-column scrollable `soul/umbriel-keybinds` panel on `Super+Shift+/` and `system-menu`, categorized automatically from `bindEntries` via `my.umbriel.extraHeader` and `modules/umbriel-validate.nix`.

### Removed
- **Cursor trail effect** (`#204`): removed `effects.cursor = "trail"` and its shader include from `home/umbriel.nix`.
