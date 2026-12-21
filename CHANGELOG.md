# Changelog

All notable changes to this NixOS flake are documented in this file.

Every PR **must** add a concise entry under `## [Unreleased]` (or the current date section) before merging.

## [Unreleased]

### Added
- **Silent graphical boot (`boot.plymouth`)** (`profiles/desktop.nix`): enabled Plymouth with quiet kernel logging (`quiet`, `splash`, `udev.log_level=3`, `rd.udev.log_level=3`, `boot.consoleLogLevel = 3`) so cold boot transitions cleanly from the vendor logo and LUKS prompt into `noctalia-greeter`.

## 2026-12-20

### Added
- **Umbriel hotkey overlay** (`#203`): replaced the single-column `keybinds-menu` dmenu script with Noctalia's multi-column scrollable `soul/umbriel-keybinds` panel on `Super+Shift+/` and `system-menu`, categorized automatically from `bindEntries` via `my.umbriel.extraHeader` and `modules/umbriel-validate.nix`.

### Removed
- **Cursor trail effect** (`#204`): removed `effects.cursor = "trail"` and its shader include from `home/umbriel.nix`.
