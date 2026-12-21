# Idempotent Home Manager activation hooks for writable dotfiles, wallpapers,
# skills, and the post-install ~/TODO.md checklist.
{
  config,
  pkgs,
  ...
}:
{
  # LazyVim starter — clone once, leave existing config alone
  home.activation.lazyvimStarter = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      if [ ! -e "$HOME/.config/nvim" ]; then
        ${pkgs.git}/bin/git clone --depth=1 https://github.com/LazyVim/starter "$HOME/.config/nvim"
        rm -rf "$HOME/.config/nvim/.git"
      fi
    '';
  };

  # Materialize mise-managed tools at rebuild time, not lazily on first
  # shell. `programs.mise.globalConfig.tools` (above) only writes the TOML;
  # the actual download happens on `mise install` or when a shell with the
  # activate hook touches a directory whose config references the tool.
  # That's why `which go` could 404 right after a rebuild even though the
  # eval line is in ~/.zshrc — go hadn't been installed yet. Running
  # `mise install` here makes the rebuild authoritative for what's on disk.
  #
  # The pipe to systemd-cat sends both stdout and stderr into the journal
  # under the `mise-install` identifier — `journalctl -t mise-install`
  # surfaces any failure that `|| true` would otherwise swallow. Kept
  # non-fatal so a transient network hiccup can't block the rebuild;
  # mise will retry on next switch or shell.
  home.activation.miseInstall = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      ${pkgs.mise}/bin/mise install --yes 2>&1 \
        | ${pkgs.systemd}/bin/systemd-cat -t mise-install -p info \
        || true
    '';
  };

  # CyberChef — no nixpkgs package; pull the latest release zip
  home.activation.cyberchef = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DEST="$HOME/.local/share/cyberchef"
      LAUNCHER="$HOME/.local/bin/cyberchef"
      if [ ! -x "$LAUNCHER" ] || [ ! -d "$DEST" ]; then
        TMP=$(${pkgs.coreutils}/bin/mktemp -d)
        URL=$(${pkgs.curl}/bin/curl -fsSL https://api.github.com/repos/gchq/CyberChef/releases/latest \
              | ${pkgs.gnugrep}/bin/grep -oE '"browser_download_url": *"[^"]+\.zip"' \
              | ${pkgs.coreutils}/bin/head -1 \
              | ${pkgs.gnused}/bin/sed -E 's/.*"(https[^"]+)".*/\1/')
        if [ -n "$URL" ]; then
          ${pkgs.curl}/bin/curl -fsSL -o "$TMP/cc.zip" "$URL" && {
            ${pkgs.coreutils}/bin/mkdir -p "$DEST" "$HOME/.local/bin"
            ${pkgs.unzip}/bin/unzip -q -o "$TMP/cc.zip" -d "$DEST"
            IDX=$(${pkgs.findutils}/bin/find "$DEST" -maxdepth 3 -name 'CyberChef_v*.html' -print -quit)
            [ -z "$IDX" ] && IDX=$(${pkgs.findutils}/bin/find "$DEST" -maxdepth 3 -name 'index.html' -print -quit)
            if [ -n "$IDX" ]; then
              ${pkgs.coreutils}/bin/printf '#!/usr/bin/env bash\nxdg-open "%s"\n' "$IDX" > "$LAUNCHER"
              ${pkgs.coreutils}/bin/chmod +x "$LAUNCHER"
            fi
          }
        fi
        ${pkgs.coreutils}/bin/rm -rf "$TMP"
      fi
    '';
  };

  # Impeccable — AI design skill for Claude Code (https://impeccable.style).
  # Not in nixpkgs; installed via `npx impeccable install`, which auto-detects
  # the coding tool and writes the skill under .claude/skills/. Run from $HOME
  # so its "project" install lands in the *global* skills dir (~/.claude/skills/,
  # available in every project).
  #
  # Two things this hook has to paper over, both because home-manager runs
  # activation with a bare PATH (coreutils/findutils/grep/sed only — no node,
  # no shell) and no TTY:
  #   1. The installer prompts for target + location. Redirecting stdin from
  #      /dev/null makes those reads hit EOF and take the defaults
  #      (detected-harnesses / project), so it never blocks on a missing TTY.
  #   2. npx spawns child processes that need `node` AND a shell on PATH. With
  #      the bare activation PATH those fail with `spawn sh ENOENT` / `node:
  #      not found` and nothing installs. So prepend nodejs to PATH and point
  #      npm's script-shell at bash (nixpkgs bash has bin/bash but no bin/sh,
  #      which is exactly the `sh` npm can't find otherwise).
  # `.claude` is pre-created so auto-detection resolves to Claude Code on a
  # fresh box; guard on the installed skill dir so reruns are a no-op; --yes so
  # npx never stops to confirm the one-off package download; `|| true` so a
  # network hiccup doesn't fail the rebuild (next switch retries, like cyberchef).
  home.activation.impeccable = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      if [ ! -d "$HOME/.claude/skills/impeccable" ]; then
        ${pkgs.coreutils}/bin/mkdir -p "$HOME/.claude"
        ( cd "$HOME" \
          && PATH="${pkgs.nodejs}/bin:$PATH" \
             npm_config_script_shell="${pkgs.bash}/bin/bash" \
             ${pkgs.nodejs}/bin/npx --yes impeccable install </dev/null ) 2>&1 || true
      fi
    '';
  };

  # `framework` skill for Claude Code — framework_tool usage for this laptop's
  # EC: fans, charge limit, thermals, backlight, PD ports, firmware versions.
  # Authored in this repo (assets/skills/framework/) rather than fetched, so it
  # is version-controlled with the config it documents.
  #
  # Installed to the GLOBAL skills dir (~/.claude/skills/, alongside impeccable)
  # so it is available in every project, not just this one — the
  # hardware is the same wherever you're working.
  #
  # Unlike home.activation.wallpapers, this OVERWRITES on every rebuild: the
  # repo is the source of truth for the skill, so a local edit is drift to be
  # corrected, not a user tweak to preserve.
  home.activation.frameworkSkill = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DEST="$HOME/.claude/skills/framework"
      ${pkgs.coreutils}/bin/mkdir -p "$DEST"
      ${pkgs.coreutils}/bin/install -m 0644 \
        ${../assets/skills/framework/SKILL.md} "$DEST/SKILL.md"
    '';
  };

  # Move a pre-existing wishlist Tailscale credential out of
  # ~/.config/wishlist, which turned out to be one of wishlist's own config
  # candidates (see the wishlist notes above). Anyone who ran
  # wishlist-ts-setup before this fix has the file at the old path and a
  # directory that makes plain `wishlist` abort; both have to go.
  #
  # Mode is preserved by `mv`, and the content is never read or echoed. The
  # rmdir is deliberately non-forcing: if anything else is in there it stays
  # and is reported, rather than being deleted on the user's behalf.
  home.activation.wishlistTsCredMigrate = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      OLD_DIR="''${XDG_CONFIG_HOME:-$HOME/.config}/wishlist"
      OLD="$OLD_DIR/tailscale-oauth"
      NEW_DIR="''${XDG_CONFIG_HOME:-$HOME/.config}/wishlist-ts"
      NEW="$NEW_DIR/oauth"

      if [ -e "$OLD" ] && [ ! -e "$NEW" ]; then
        ${pkgs.coreutils}/bin/install -d -m 0700 "$NEW_DIR"
        ${pkgs.coreutils}/bin/mv "$OLD" "$NEW"
        echo "wishlist: moved Tailscale credential to $NEW"
      fi

      # An empty directory at the old path is still fatal to `wishlist`.
      if [ -d "$OLD_DIR" ]; then
        if ${pkgs.coreutils}/bin/rmdir "$OLD_DIR" 2>/dev/null; then
          echo "wishlist: removed $OLD_DIR (it shadowed wishlist's own config path)"
        else
          echo "wishlist: WARNING $OLD_DIR still exists and is not empty." >&2
          echo "wishlist: plain \`wishlist\` will abort with \"is a directory\"" >&2
          echo "wishlist: until it is moved aside." >&2
        fi
      fi
    '';
  };

  # Wallpaper library — seeds ~/Pictures/Wallpapers with the assets in
  # ../assets/wallpapers/. Copy-once per file: if a wallpaper already exists
  # at the destination (user replaced it, deleted-and-recreated it, or picked
  # up one from a previous rebuild), we leave it alone. The user is free to
  # delete a shipped wallpaper — it'll reappear on the next rebuild UNLESS
  # they also remove it from ../assets/wallpapers/. Noctalia scans this
  # directory at runtime; the file named in
  # `programs.noctalia.settings.wallpaper.default.path` above becomes the seed
  # selection until the user picks another in the UI (which lands in
  # ~/.local/state/noctalia/settings.toml and wins).
  home.activation.wallpapers = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DIR="$HOME/Pictures/Wallpapers"
      SRC_DIR="${../assets/wallpapers}"
      ${pkgs.coreutils}/bin/mkdir -p "$DIR"
      for src in "$SRC_DIR"/*; do
        [ -f "$src" ] || continue
        dest="$DIR/$(${pkgs.coreutils}/bin/basename "$src")"
        if [ ! -e "$dest" ]; then
          ${pkgs.coreutils}/bin/install -m 0644 "$src" "$dest"
        fi
      done
    '';
  };

  # Writable base config for starship (see programs.starship above). Noctalia's
  # starship template edits ~/.config/starship.toml in place to inject its
  # palette, so this file cannot be a read-only home-manager symlink. We seed
  # the declarative base (module styles, palette name — but NOT the palette
  # table, which Noctalia appends) into a plain writable file. Change-detected
  # against the store path of the base: on a fresh $HOME or whenever the base
  # content below changes we (re)write it, otherwise we leave the file alone so
  # Noctalia's injected [palettes.noctalia] block survives rebuilds. After a
  # (re)seed the block is briefly absent until Noctalia next applies the theme
  # (shell start / wallpaper change) — starship just falls back to defaults in
  # the meantime.
  home.activation.starshipConfigSeed = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DEST="$HOME/.config/starship.toml"
      STAMP="$HOME/.cache/noctalia/.starship-base-src"
      SRC="${pkgs.writeText "starship-base.toml" ''
        add_newline = false
        palette = "noctalia"

        [character]
        success_symbol = "[➜](bold subtext1)"
        error_symbol = "[➜](bold text)"

        [directory]
        style = "text bold"

        [git_branch]
        style = "overlay1"

        [git_status]
        style = "subtext1"

        [cmd_duration]
        style = "overlay0"

        [hostname]
        style = "overlay1"

        [username]
        style_user = "overlay1"
        style_root = "text bold"

        # Off by default in starship. In a directory with an .envrc it shows
        # "direnv loaded/allowed" (or "not allowed" for an .envrc that still
        # needs `direnv allow`) — see programs.direnv. The prompt-side
        # replacement for the env-diff spam hide_env_diff suppresses.
        [direnv]
        disabled = false
        style = "overlay1"
      ''}"
      ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$DEST")" \
                                     "$(${pkgs.coreutils}/bin/dirname "$STAMP")"
      # Stamp on a hash of the CONTENT, not the store path: writeText's path
      # changes on every nixpkgs bump, which used to reseed (and strip
      # Noctalia's injected theme) after each flake update.
      WANT="$(${pkgs.coreutils}/bin/sha256sum "$SRC" | ${pkgs.coreutils}/bin/cut -d' ' -f1)"
      if [ ! -f "$DEST" ] || \
         [ "$(${pkgs.coreutils}/bin/cat "$STAMP" 2>/dev/null)" != "$WANT" ]; then
        ${pkgs.coreutils}/bin/rm -f "$DEST"
        ${pkgs.coreutils}/bin/install -m 0644 "$SRC" "$DEST"
        printf '%s' "$WANT" > "$STAMP"
      fi
    '';
  };

  # btop temperature scale — Fahrenheit.
  #
  # Deliberately NOT programs.btop.settings. Noctalia's builtin `btop`
  # template writes `color_theme = "noctalia"` into this same btop.conf (see
  # the builtin_ids note above), so home-manager can't own the file as a
  # read-only store symlink without breaking theming — the same collision
  # that bit bat and fuzzel.
  #
  # So instead of owning btop.conf, enforce the one line. btop rewrites the
  # whole file on exit, keeping its own defaults and Noctalia's theme line
  # intact; we only ever touch temp_scale. Idempotent, so reruns are no-ops.
  #
  # On a fresh $HOME btop.conf doesn't exist yet (btop writes it on first
  # run), so seed a minimal file with just this key — btop fills in the rest
  # of its defaults around it.
  home.activation.btopFahrenheit = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      CONF="$HOME/.config/btop/btop.conf"
      ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$CONF")"
      if [ ! -f "$CONF" ]; then
        echo 'temp_scale = "fahrenheit"' > "$CONF"
      elif ${pkgs.gnugrep}/bin/grep -q '^temp_scale' "$CONF"; then
        ${pkgs.gnused}/bin/sed -i 's/^temp_scale = .*/temp_scale = "fahrenheit"/' "$CONF"
      else
        echo 'temp_scale = "fahrenheit"' >> "$CONF"
      fi
    '';
  };

  # bat base config — writable, for the same reason as starship above (see the
  # long note at programs.bat). Carries the `--map-syntax` line that
  # home-manager's ghostty module would otherwise inject via
  # programs.bat.config, which is exactly what used to materialize this path
  # as a read-only symlink. `--theme=noctalia` is deliberately NOT set here:
  # Noctalia's apply.sh appends it and strips any pre-existing `--theme=` line,
  # so declaring it would just be overwritten. Re-seeding on a content change
  # drops that appended line, but the template re-appends on the next palette
  # apply (or a `noctalia msg session ...`-triggered re-theme).
  home.activation.batConfigSeed = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DEST="${config.xdg.configHome}/bat/config"
      STAMP="$HOME/.cache/noctalia/.bat-base-src"
      SRC="${pkgs.writeText "bat-base-config" ''
        --map-syntax='${config.xdg.configHome}/ghostty/config:Ghostty Config'
      ''}"
      ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$DEST")" \
                                     "$(${pkgs.coreutils}/bin/dirname "$STAMP")"
      # Stamp on a hash of the CONTENT, not the store path: writeText's path
      # changes on every nixpkgs bump, which used to reseed (and strip
      # Noctalia's injected theme) after each flake update.
      WANT="$(${pkgs.coreutils}/bin/sha256sum "$SRC" | ${pkgs.coreutils}/bin/cut -d' ' -f1)"
      if [ ! -f "$DEST" ] || \
         [ "$(${pkgs.coreutils}/bin/cat "$STAMP" 2>/dev/null)" != "$WANT" ]; then
        ${pkgs.coreutils}/bin/rm -f "$DEST"
        ${pkgs.coreutils}/bin/install -m 0644 "$SRC" "$DEST"
        printf '%s' "$WANT" > "$STAMP"
      fi
    '';
  };

  # User avatar at ~/.face (the conventional path login managers, greeters,
  # and AccountsService read). Pulled from GitHub; download to a temp file
  # and move into place so a failed fetch never leaves a truncated ~/.face.
  home.activation.faceIcon = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      if [ ! -e "$HOME/.face" ]; then
        TMP=$(${pkgs.coreutils}/bin/mktemp)
        if ${pkgs.curl}/bin/curl -fsSL -o "$TMP" "https://avatars.githubusercontent.com/u/44774?v=4"; then
          ${pkgs.coreutils}/bin/mv "$TMP" "$HOME/.face"
        else
          ${pkgs.coreutils}/bin/rm -f "$TMP"
        fi
      fi
    '';
  };

  # Noctalia config is fully declarative in v5 — see programs.noctalia.settings
  # above (→ ~/.config/noctalia/config.toml, build-time validated). v4's
  # home.activation.noctaliaConfigSeed (which hand-wrote settings.json +
  # plugins.json and jq-asserted the fprintd flags) is gone: v5 renamed and
  # restructured every one of those keys, moved the polkit agent into
  # [shell].polkit_agent, and dropped the QML LockContext fingerprint flags
  # entirely (auth is now native C++). Runtime settings-UI changes are written
  # to a separate ~/.local/state/noctalia/settings.toml overrides file, so nothing
  # here needs to hand a mutable file to Noctalia the way v4 did.

  # Seed writable ~/.config/umbriel/outputs.toml on first activation so
  # `prponkshe/umbriel-displays` can update resolutions, refresh rates, scales,
  # and monitor positions live without fighting a read-only Home Manager
  # symlink. Included by ~/.config/umbriel/config.toml via
  # `include.optional.files = [ "outputs.toml" "noctalia.toml" ]`.
  home.activation.umbrielOutputsSeed = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
            DEST="''${XDG_CONFIG_HOME:-$HOME/.config}/umbriel/outputs.toml"
            if [ ! -f "$DEST" ]; then
              ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$DEST")"
              ${pkgs.coreutils}/bin/cat > "$DEST" <<'EOF'
      [output."Dell Inc. DELL P3221D C57ZQ83"]
      position = [0, 0]

      [output."BOE NE135A1M-NY1 Unknown"]
      position = [2560, 480]
      scale = 2.0
      EOF
            fi
    '';
  };

  # Post-install TODO checklist
  home.activation.todoMd = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
            if [ ! -f "$HOME/TODO.md" ]; then
              ${pkgs.coreutils}/bin/cat > "$HOME/TODO.md" <<'TODO'
      # Post-install TODO

      Things the flake can't do for you.

      - [ ] Connect to Wifi (or verify NetworkManager picked it up)
      - [ ] Sign into 1Password (desktop + Chromium extension)
      - [ ] Sign into Gmail
      - [ ] Sign into GitHub: `gh auth login`
      - [ ] Join Tailscale: `sudo tailscale up`
      - [ ] Set up Obsidian Sync + enable Iconize community plugin
      - [ ] Register Typora license
      - [ ] Pick Typora theme: Themes → Noctalia (renamed from "Noctalia Mono" —
            re-pick it if Typora still has the old name selected)
      - [ ] Chromium extensions: sign in to 1Password / Obsidian Web Clipper / Instapaper (the extensions install themselves via profiles/desktop.nix)
      - [ ] Sign in to Slack, Discord, Signal, Zoom
      - [ ] AnythingLLM Desktop: first launch → Settings → LLM Preference → **Ollama** → Base URL `http://localhost:11434`, then pick a model from `ollama list` (e.g. `gpt-oss:20b`). Data lives under `~/.config/AnythingLLM/` (or `~/.local/share/AnythingLLM/`); nothing is stored in the Nix store.
      - [ ] wishlist Tailscale discovery: run `wishlist-ts-setup`. It points you at
            https://login.tailscale.com/admin/settings/oauth to generate an OAuth
            client (tick ONLY `devices:read`), then prompts for the id and secret and
            writes ~/.config/wishlist-ts/oauth at 0600. It prompts rather than
            taking arguments ON PURPOSE: passing a secret on a command line would
            record it in ~/.zsh_history in plaintext.
            An OAuth client is used rather than an API key because Tailscale API keys
            expire every 90 days. The credential is deliberately NOT in the flake —
            Nix store paths are world-readable.
            Then `wishlist-ts` lists the tailnet alongside ~/.ssh/config. Plain
            `wishlist` works without any of this (ssh config only).
      - [ ] herdr desktop app (https://herdr.dev/): launch `herdr-app` once and sign
            in to whichever agent you use; herdr-core starts on demand and keeps
            agents alive after the window closes. The app and core are PINNED in
            home.nix and self-update is switched off on purpose (the store is
            read-only) — upstream ships several releases a week, so check
            https://releases.herdr.dev/app/latest.json and .../core/latest.json
            and bump the version + hash together. `hc update` will refuse with
            "update it in your Nix configuration", which is the intended answer.
            The look is declared too (migrated from the herdr TUI's config.toml):
            appearance, theme and 12 colours are merged into
            ~/.config/herdr-app/settings.json on every rebuild, so changing the
            theme in the app's own picker does NOT stick — edit home.nix instead.
            Everything else in that file (zoom, sounds, telemetry) stays yours.
      - [ ] Hermes Agent: the model (qwen3.6:35b-a3b on local Ollama) is declared
            in home.nix, so there is no provider or key to enter. Check that
            `ollama list` shows qwen3.6:35b-a3b (~22 GB, pulled by
            ollama-model-loader.service on first start), then run `hermes`.
            Config is managed: `hermes setup`, `hermes config set` and the
            app's settings panes all refuse, so change
            services.hermes-agent.settings instead. Optional API keys
            (OpenRouter, xAI, ...) go in ~/.hermes/.env by hand. The CLI is pinned in flake.nix (hermes-agent input), so
            bump the tag there instead of using `hermes update`.
      - [ ] Download Playdate Simulator: https://play.date/dev/
      - [ ] Check mise toolchains landed: `mise ls` — if python/node/go show `(missing)`, look at `journalctl -t mise-install --since -10m` for the failure, then re-run `mise install`. The rebuild hook is non-fatal by design so a transient network hiccup can't block activation.
      - [ ] Install pipx + jsongrep: `pip install --user pipx && pipx ensurepath && pipx install jsongrep`
      - [ ] Authenticate Claude Code: run `claude`
      - [ ] Sign in to Antigravity CLI: run `agy`
      - [ ] (Optional) Customize wallpaper in Noctalia — default ships in ~/Pictures/Wallpapers
      - [ ] Sync noctalia-greeter to the shell's palette + wallpaper: Noctalia → Settings → Shell → Security → Noctalia Greeter → Sync Now (writes /var/lib/noctalia-greeter — needs admin creds, not something Nix owns)
      - [ ] Noctalia app themes (bat/discord/obsidian/zed/steam/…) are community templates fetched from api.noctalia.dev at runtime — offline first-boot won't have them until the shell reaches the network. If they're missing, confirm connectivity and toggle the wallpaper (or restart Noctalia) to re-apply.
      - [ ] Verify the template list actually took effect: `grep -A20 community_ids ~/.local/state/noctalia/settings.toml`. Once the settings UI has written a `[theme.templates]` block there, that list WINS over `community_ids` in home.nix — permanently, and silently. An app listed in the flake but missing from settings.toml is simply never themed, with no error. Fix by ticking it in Noctalia → Settings → Theme → Templates, or by stopping the shell (`systemctl --user stop noctalia`), editing that list, and starting it again.
      - [ ] Pick a wallpaper if you don't want the shipped default — the Material You palette is derived from it, so this re-colours everything. `noctalia msg wallpaper-set <path>` (the flake's `wallpaper.default.path` only seeds a fresh $HOME; settings.toml wins after that).
      - [ ] Crush browser MCPs need Chromium downloaded once:
            `npx -y agent-browser install` and `npx -y @playwright/mcp install chromium`
            (both write to their own ~/.cache dirs — no root; skip if you don't use those MCPs).
      - [ ] Crush's GitHub MCP authenticates via `gh auth token`, so run `gh auth login` (see the GitHub sign-in TODO above) before first launch — otherwise the MCP will 401.
      - [ ] `sudo fwupdmgr update` for BIOS/EC firmware
      - [ ] Set up the backup drive (see the Backups section in profiles/desktop.nix).
            Two manual steps Nix can't own — a physical disk, and a secret:
            1. Label an external drive `timemachine` (ERASES IT):
                 `sudo mkfs.ext4 -L timemachine /dev/sdX1`
               The label is how the config finds it, so any port/enclosure works.
            2. Create the repo password, root-only. Store a copy in 1Password —
               lose this and every snapshot is unreadable, by design:
                 `sudo install -d -m 0700 /etc/restic`
                 `sudo sh -c 'umask 077; head -c 32 /dev/urandom | base64 > /etc/restic/home-password'`
            Then plug the drive in; it mounts and backs up on its own.
            Running, verifying, and restoring are all covered in backup.md.
      - [ ] Test a restore once, while everything still works: recover a file to
            /tmp and diff it (see backup.md). A backup you've never restored
            from is a hypothesis, not a backup.
      - [ ] Seed Canarytokens host defense (see canary.md): mint per-host tokens
            at https://canarytokens.org/nest/ (Microsoft Word, Microsoft Excel,
            Acrobat PDF, MCP Configuration, AWS Keys for randomized backup env
            vars, plus Web bug/URL or DNS tokens for SSH and auditd read alerts),
            save manage URLs in 1Password, then run `sudo canary-setup` and
            verify with `sudo canary-status` and `sudo canary-test ssh`.
      TODO
            fi
    '';
  };
}
