# NixOS module for Canarytokens (https://canarytokens.org/nest/) host defense.
#
# OpSec & public-repo architecture:
#   This repository is public and /nix/store is world-readable, so Nix owns
#   ONLY the mechanism — never token URLs, AWS keys, decoy payloads, or exact
#   honeyfile paths. Every secret lives in root-only runtime files under
#   `/etc/canary/` (mode 0700/0600), seeded once per host via `sudo canary-setup`
#   (the same pattern as `/etc/restic/home-password` and `wishlist-ts-setup`).
#
#   Honeyfiles are materialized as real 0600 files owned by the user with
#   randomized realistic older mtimes — never symlinks into /nix/store. AWS
#   key environment variables (randomized backup/storage variable names, chosen
#   on-device during `sudo canary-setup`) are written to a randomized neutral
#   file under `~/.config/environment.d/` and loaded by a generic environment.d
#   shell hook (no mention of "canary" in `/etc/zshenv` or `/etc/zshrc`).
#   Target paths, payload filenames, mtimes, and auditd watch keys (`fs_<hex>`)
#   are all randomized on-device at setup time so reading this public module
#   does not reveal which files or env vars are traps.
#
#   Every systemd unit gates on `ConditionPathExists` and every PAM hook is
#   `optional` + non-blocking (3s timeout in background), so hosts build, boot,
#   and accept SSH cleanly before `/etc/canary/` is seeded.
#
# See canary.md for the full setup, testing, and rotation runbook.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.canary;
  hooksEnv = "${cfg.configDir}/hooks.env";
  manifestPath = "${cfg.configDir}/manifest.json";
  payloadsDir = "${cfg.configDir}/payloads";

  # Shared dispatcher: fires either an HTTP/HTTPS Canarytoken URL or a
  # `dns:<token-domain>` Canarytoken (encoding host, event, and detail into
  # sanitized DNS labels or HTTP User-Agent + query parameters).
  canaryDispatch = pkgs.writeShellApplication {
    name = "canary-dispatch";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      dnsutils
      gnused
      hostname
    ];
    text = ''
      strict=0
      if [ "''${1:-}" = "--strict" ]; then
        strict=1
        shift
      fi

      target="''${1:-}"
      event="''${2:-event}"
      detail="''${3:-none}"

      if [ -z "$target" ]; then
        exit 0
      fi

      host="$(hostname -s 2>/dev/null || hostname 2>/dev/null || echo unknown)"

      sanitize_label() {
        printf '%s' "$1" \
          | tr '[:upper:]' '[:lower:]' \
          | sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//' \
          | cut -c1-48
      }

      if [[ "$target" == dns:* ]]; then
        domain="''${target#dns:}"
        domain="''${domain%.}"
        l_host="$(sanitize_label "$host")"
        l_event="$(sanitize_label "$event")"
        l_detail="$(sanitize_label "$detail")"
        fqdn="''${l_detail:-x}.''${l_event:-x}.''${l_host:-x}.''${domain}"
        if [ "$strict" -eq 1 ]; then
          dig +short +time=3 +tries=1 "$fqdn" A >/dev/null
        else
          dig +short +time=2 +tries=1 "$fqdn" A >/dev/null 2>&1 || true
        fi
      else
        ua="canary/''${host}/''${event}/''${detail}"
        sep="?"
        if [[ "$target" == *"?"* ]]; then
          sep="&"
        fi
        url="''${target}''${sep}host=$(sanitize_label "$host")&event=$(sanitize_label "$event")&detail=$(sanitize_label "$detail")"
        if [ "$strict" -eq 1 ]; then
          curl -fsS --max-time 5 -A "$ua" "$url" >/dev/null
        else
          curl -fsS --max-time 3 -A "$ua" "$url" >/dev/null 2>&1 || true
        fi
      fi
    '';
  };

  # PAM session hook for sshd (and sudo/su on servers). Runs as root via
  # `pam_exec.so quiet seteuid`, checks `/etc/canary/hooks.env`, optionally
  # skips Tailscale CGNAT peers (100.64.0.0/10) for SSH, and dispatches
  # asynchronously so login latency is zero and failures never deny access.
  canaryPamHook = pkgs.writeShellApplication {
    name = "canary-pam-hook";
    runtimeInputs = with pkgs; [
      coreutils
      canaryDispatch
    ];
    text = ''
      # Only fire when a session actually opens (skip close_session).
      if [ "''${PAM_TYPE:-}" != "open_session" ]; then
        exit 0
      fi

      if [ ! -r "${hooksEnv}" ]; then
        exit 0
      fi

      SSH_TOKEN_URL=""
      SSH_IGNORE_TAILSCALE="0"
      PRIVESC_TOKEN_URL=""
      # shellcheck disable=SC1090,SC1091
      . "${hooksEnv}" || exit 0

      svc="''${PAM_SERVICE:-unknown}"
      user="''${PAM_USER:-unknown}"
      rhost="''${PAM_RHOST:-local}"

      is_tailscale_ip() {
        local ip="$1"
        if [[ "$ip" =~ ^100\.([0-9]{1,3})\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
          local second="''${BASH_REMATCH[1]}"
          if [ "$second" -ge 64 ] && [ "$second" -le 127 ]; then
            return 0
          fi
        fi
        return 1
      }

      token_url=""
      event=""
      detail=""

      case "$svc" in
        sshd)
          token_url="''${SSH_TOKEN_URL:-}"
          if [ "''${SSH_IGNORE_TAILSCALE:-0}" = "1" ] && is_tailscale_ip "$rhost"; then
            exit 0
          fi
          event="ssh"
          detail="''${user}-''${rhost}"
          ;;
        sudo | su)
          token_url="''${PRIVESC_TOKEN_URL:-}"
          event="privesc-''${svc}"
          detail="''${user}-by-''${PAM_RUSER:-unknown}"
          ;;
        *)
          exit 0
          ;;
      esac

      if [ -z "$token_url" ]; then
        exit 0
      fi

      # Detach completely so PAM never waits on DNS/HTTP.
      nohup canary-dispatch "$token_url" "$event" "$detail" >/dev/null 2>&1 </dev/null &
      exit 0
    '';
  };

  # Materializes real 0600 honeyfiles and the neutral environment.d drop-in
  # from `/etc/canary/manifest.json` with realistic older mtimes (never
  # /nix/store symlinks).
  canaryDeploy = pkgs.writeShellApplication {
    name = "canary-deploy";
    runtimeInputs = with pkgs; [
      coreutils
      jq
    ];
    text = ''
      if [ ! -r "${manifestPath}" ]; then
        exit 0
      fi

      owner="${cfg.user}:${cfg.group}"
      tmp=""
      trap 'rm -f "''${tmp:-}"' EXIT

      # Deploy honeyfiles as real files (never store symlinks).
      while IFS=$'\t' read -r source target mode mtime; do
        [ -n "$source" ] && [ -n "$target" ] || continue
        if [ ! -r "$source" ]; then
          echo "canary-deploy: warning: missing payload $source (skipping $target)" >&2
          continue
        fi
        parent="$(dirname "$target")"
        if [ ! -d "$parent" ]; then
          install -d -m 0750 -o "${cfg.user}" -g "${cfg.group}" "$parent"
        fi
        tmp="$(mktemp "$parent/.tmp.XXXXXX")"
        cp "$source" "$tmp"
        chmod "''${mode:-0600}" "$tmp"
        chown "$owner" "$tmp"
        if [ -n "$mtime" ]; then
          touch -d "$mtime" "$tmp" || true
        fi
        mv -f "$tmp" "$target"
      done < <(
        jq -r '.files[]? | [.source, .target, (.mode // "0600"), (.mtime // "2026-02-14T09:30:00Z")] | @tsv' \
          "${manifestPath}"
      )

      # Deploy the neutral environment.d file (e.g. BACKUP_AWS_* keys).
      env_target="$(jq -r '.env.target // empty' "${manifestPath}")"
      if [ -n "$env_target" ]; then
        env_mtime="$(jq -r '.env.mtime // "2026-03-10T11:15:00Z"' "${manifestPath}")"
        env_dir="$(dirname "$env_target")"
        if [ ! -d "$env_dir" ]; then
          install -d -m 0700 -o "${cfg.user}" -g "${cfg.group}" "$env_dir"
        fi
        tmp="$(mktemp "$env_dir/.tmp.XXXXXX")"
        jq -r '.env.vars // {} | to_entries[] | "\(.key)=\(.value)"' "${manifestPath}" > "$tmp"
        chmod 0600 "$tmp"
        chown "$owner" "$tmp"
        if [ -n "$env_mtime" ]; then
          touch -d "$env_mtime" "$tmp" || true
        fi
        mv -f "$tmp" "$env_target"
      fi
    '';
  };

  # Loads dynamic `auditctl -w` read watches from `/etc/canary/manifest.json`
  # using per-host randomized opaque audit keys (`fs_<hex>`) so neither decoy
  # file paths nor predictable `canary_*` keys appear in `/nix/store` or
  # `audit.log`. Tracks installed keys in `/run/canary-audit-keys` so re-runs
  # remove only our own previous watches cleanly.
  canaryAuditRules = pkgs.writeShellApplication {
    name = "canary-audit-rules";
    runtimeInputs = with pkgs; [
      audit
      coreutils
      jq
    ];
    text = ''
      if [ ! -r "${manifestPath}" ]; then
        exit 0
      fi

      state_keys="/run/canary-audit-keys"
      declare -A known_keys=()
      if [ -r "$state_keys" ]; then
        while IFS= read -r k; do
          [ -n "$k" ] && known_keys["$k"]=1
        done < "$state_keys"
      fi
      while IFS= read -r k; do
        [ -n "$k" ] && known_keys["$k"]=1
      done < <(jq -r '.files[]? | (.auditKey // ("canary_" + .tag))' "${manifestPath}")

      # Clear any previously loaded watches belonging to this module.
      while IFS= read -r rule; do
        key=""
        case "$rule" in
          *"-k "*) key="''${rule##*-k }" ;;
        esac
        key="''${key%% *}"
        if [ -n "$key" ] && { [ -n "''${known_keys[$key]:-}" ] || [[ "$key" == canary_* ]]; }; then
          # shellcheck disable=SC2086
          auditctl -d ''${rule#-w } >/dev/null 2>&1 || auditctl ''${rule/-w /-W } >/dev/null 2>&1 || true
        fi
      done < <(auditctl -l 2>/dev/null || true)

      : > "$state_keys"
      chmod 0600 "$state_keys"

      while IFS=$'\t' read -r audit_key target; do
        [ -n "$audit_key" ] && [ -n "$target" ] || continue
        if [ ! -e "$target" ]; then
          echo "canary-audit-rules: skipping missing target $target" >&2
          continue
        fi
        auditctl -w "$target" -p r -k "$audit_key"
        printf '%s\n' "$audit_key" >> "$state_keys"
      done < <(
        jq -r '.files[]? | select(.watch != false) | [(.auditKey // ("canary_" + .tag)), .target] | @tsv' \
          "${manifestPath}"
      )
    '';
  };

  # Follows `/var/log/audit/audit.log` for SYSCALL hits matching the per-host
  # randomized audit keys in `/etc/canary/manifest.json`, filters out immutable
  # Nix-store benign readers (restic, canary-deploy, systemd, auditctl),
  # rate-limits per tag, and dispatches AUDIT_TOKEN_URL.
  canaryWatch = pkgs.writeShellApplication {
    name = "canary-watch";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      gnused
      jq
      canaryDispatch
    ];
    text = ''
      if [ ! -r "${hooksEnv}" ] || [ ! -r "${manifestPath}" ]; then
        echo "canary-watch: config not seeded; exiting cleanly"
        exit 0
      fi

      AUDIT_TOKEN_URL=""
      AUDIT_COOLDOWN_SECS="300"
      # shellcheck disable=SC1090,SC1091
      . "${hooksEnv}"

      if [ -z "''${AUDIT_TOKEN_URL:-}" ]; then
        echo "canary-watch: AUDIT_TOKEN_URL not configured; exiting cleanly"
        exit 0
      fi

      declare -A key_to_tag=()
      while IFS=$'\t' read -r audit_key tag; do
        [ -n "$audit_key" ] && [ -n "$tag" ] || continue
        key_to_tag["$audit_key"]="$tag"
      done < <(
        jq -r '.files[]? | select(.watch != false) | [(.auditKey // ("canary_" + .tag)), .tag] | @tsv' \
          "${manifestPath}"
      )

      if [ "''${#key_to_tag[@]}" -eq 0 ]; then
        echo "canary-watch: no watched honeyfiles in manifest; exiting cleanly"
        exit 0
      fi

      cooldown="''${AUDIT_COOLDOWN_SECS:-300}"
      audit_log="/var/log/audit/audit.log"

      # Wait briefly for auditd to create its log on a fresh boot.
      for _ in $(seq 1 30); do
        [ -r "$audit_log" ] && break
        sleep 1
      done
      if [ ! -r "$audit_log" ]; then
        echo "canary-watch: $audit_log not readable after 30s" >&2
        exit 1
      fi

      extra_ignored=(${lib.escapeShellArgs cfg.extraIgnoredAuditExes})

      is_ignored_exe() {
        local exe="$1"
        case "$exe" in
          # Only ignore immutable Nix-store binaries — never a user-placed
          # binary merely named `restic` in /tmp.
          /nix/store/*-restic-*/bin/restic) return 0 ;;
          /nix/store/*-canary-deploy*/bin/*) return 0 ;;
          /nix/store/*-systemd-*/lib/systemd/*) return 0 ;;
          /nix/store/*-audit-*/bin/auditctl) return 0 ;;
        esac
        local p
        for p in "''${extra_ignored[@]}"; do
          [ "$exe" = "$p" ] && return 0
        done
        return 1
      }

      declare -A last_fired=()

      # Tail only new records (`-n 0`) and follow rotation (`-F`).
      while IFS= read -r line; do
        case "$line" in
          *'type=SYSCALL'*'key="'*) ;;
          *) continue ;;
        esac

        key="$(printf '%s\n' "$line" | sed -nE 's/.*key="([^"]+)".*/\1/p')"
        [ -n "$key" ] || continue
        tag="''${key_to_tag[$key]:-}"
        [ -n "$tag" ] || continue

        exe="$(printf '%s\n' "$line" | sed -nE 's/.*exe="([^"]+)".*/\1/p')"
        comm="$(printf '%s\n' "$line" | sed -nE 's/.*comm="([^"]+)".*/\1/p')"
        uid="$(printf '%s\n' "$line" | sed -nE 's/.* uid=([0-9]+).*/\1/p')"

        if is_ignored_exe "''${exe:-}"; then
          continue
        fi

        now="$(date +%s)"
        prev="''${last_fired[$tag]:-0}"
        if [ $((now - prev)) -lt "$cooldown" ]; then
          continue
        fi
        last_fired[$tag]="$now"

        echo "canary-watch: honeyfile read detected tag=$tag comm=''${comm:-unknown} exe=''${exe:-unknown} uid=''${uid:-unknown}" >&2
        canary-dispatch "$AUDIT_TOKEN_URL" "read-''${tag}" "''${comm:-unknown}-uid''${uid:-x}" &
      done < <(tail -Fn0 "$audit_log")
    '';
  };

  # Interactive wizard (`sudo canary-setup`) that populates `/etc/canary/`
  # without ever putting secrets in shell history, argv, Git, or /nix/store.
  # Randomizes env var names, environment.d filenames, target honeyfile paths,
  # mtimes, payload filenames, and auditd watch keys ON-DEVICE at setup time so
  # reading this public module does not reveal which items are canaries.
  canarySetup = pkgs.writeShellApplication {
    name = "canary-setup";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      systemd
    ];
    text = ''
      if [ "$(id -u)" -ne 0 ]; then
        echo "error: run with sudo: sudo canary-setup" >&2
        exit 1
      fi

      user_home="/home/${cfg.user}"
      install -d -m 0700 -o root -g root "${cfg.configDir}" "${payloadsDir}"

      tmp_hooks=""
      tmp_manifest=""
      trap 'rm -f "''${tmp_hooks:-}" "''${tmp_manifest:-}"' EXIT

      # On-device randomization helpers (backed by /dev/urandom, never fixed in Nix).
      rand_hex() {
        od -An -tx1 -N "$1" /dev/urandom | tr -d ' \n'
      }

      rand_int() {
        shuf -i "''${1}-''${2}" -n 1 --random-source=/dev/urandom
      }

      rand_pick() {
        printf '%s\n' "$@" | shuf -n 1 --random-source=/dev/urandom
      }

      # Random historical mtime 35–420 days in the past (daytime-skewed).
      rand_past_mtime() {
        local now days_ago hour minute second ts
        now="$(date -u +%s)"
        days_ago="$(rand_int 35 420)"
        hour="$(rand_int 8 22)"
        minute="$(rand_int 0 59)"
        second="$(rand_int 0 59)"
        ts=$((now - days_ago * 86400 - hour * 3600 - minute * 60 - second))
        date -u -d "@$ts" '+%Y-%m-%dT%H:%M:%SZ'
      }

      # Load existing hooks.env as defaults if present.
      SSH_TOKEN_URL=""
      SSH_IGNORE_TAILSCALE="0"
      PRIVESC_TOKEN_URL=""
      AUDIT_TOKEN_URL=""
      AUDIT_COOLDOWN_SECS="300"
      if [ -r "${hooksEnv}" ]; then
        # shellcheck disable=SC1090,SC1091
        . "${hooksEnv}" || true
      fi

      echo "=== Canarytokens host setup ($(hostname -s 2>/dev/null || hostname)) ==="
      echo "Service: https://canarytokens.org/nest/ (Thinkst Canarytokens)"
      echo "  - Every prompt below names the exact Canarytoken type to mint on /nest/."
      echo "  - Suggested env var names, filenames, mtimes, and audit keys are randomized"
      echo "    on-device from /dev/urandom (or type your own to match your personal style)."
      echo "  - Save every token's manage/delete URL in 1Password — never on this host."
      echo

      prompt_secret() {
        local label="$1"
        local current="$2"
        local val=""
        if [ -n "$current" ]; then
          printf '%s [already set — Enter to keep, "-" to clear]: ' "$label" >&2
        else
          printf '%s [Enter to skip]: ' "$label" >&2
        fi
        IFS= read -rs val
        echo >&2
        if [ "$val" = "-" ]; then
          printf ""
        elif [ -z "$val" ]; then
          printf '%s' "$current"
        else
          printf '%s' "$val"
        fi
      }

      prompt_text() {
        local label="$1"
        local default="$2"
        local val=""
        if [ -n "$default" ]; then
          printf '%s [%s]: ' "$label" "$default" >&2
        else
          printf '%s: ' "$label" >&2
        fi
        IFS= read -r val
        if [ -z "$val" ]; then
          printf '%s' "$default"
        else
          printf '%s' "$val"
        fi
      }

      echo "--- 1. Active Linux alert hooks ---"
      echo "Canarytoken type on /nest/: 'Web bug / URL token' (paste the http(s):// URL)"
      echo "                         OR 'DNS token' (enter as: dns:<token-hostname>)"
      echo
      echo "  [SSH login hook] Fired by pam_exec whenever an sshd session opens."
      SSH_TOKEN_URL="$(prompt_secret "  SSH login token URL (Web bug/URL or dns:<host>)" "$SSH_TOKEN_URL")"
      SSH_IGNORE_TAILSCALE="$(prompt_text "  Ignore Tailscale 100.64.0.0/10 IPs for SSH alerts? (0=alert all, 1=non-tailnet only)" "$SSH_IGNORE_TAILSCALE")"
      echo
      echo "  [Privilege escalation hook] Fired by pam_exec on sudo/su (active on servers)."
      PRIVESC_TOKEN_URL="$(prompt_secret "  sudo/su token URL (Web bug/URL or dns:<host>)" "$PRIVESC_TOKEN_URL")"
      echo
      echo "  [Honeyfile read-watcher] Fired by auditd/canary-watch when any non-backup"
      echo "  process reads a watched honeyfile on disk."
      AUDIT_TOKEN_URL="$(prompt_secret "  auditd read-watcher token URL (Web bug/URL or dns:<host>)" "$AUDIT_TOKEN_URL")"
      AUDIT_COOLDOWN_SECS="$(prompt_text "  Audit alert cooldown seconds per file" "$AUDIT_COOLDOWN_SECS")"
      echo

      tmp_hooks="$(mktemp "${cfg.configDir}/.hooks.XXXXXX")"
      {
        printf 'SSH_TOKEN_URL=%q\n' "$SSH_TOKEN_URL"
        printf 'SSH_IGNORE_TAILSCALE=%q\n' "$SSH_IGNORE_TAILSCALE"
        printf 'PRIVESC_TOKEN_URL=%q\n' "$PRIVESC_TOKEN_URL"
        printf 'AUDIT_TOKEN_URL=%q\n' "$AUDIT_TOKEN_URL"
        printf 'AUDIT_COOLDOWN_SECS=%q\n' "$AUDIT_COOLDOWN_SECS"
      } > "$tmp_hooks"
      chmod 0600 "$tmp_hooks"
      chown root:root "$tmp_hooks"
      mv -f "$tmp_hooks" "${hooksEnv}"

      # Start from existing manifest if present so re-runs are additive.
      manifest_json='{"env":null,"files":[]}'
      if [ -r "${manifestPath}" ]; then
        manifest_json="$(cat "${manifestPath}")"
      fi

      declare -a stale_files=()

      echo "--- 2. Backup AWS key environment variables ---"
      echo "Canarytoken type on /nest/: 'AWS Keys' (fires via Thinkst's decoy AWS account"
      echo "whenever an attacker/stealer tries the Access Key ID + Secret Access Key)."
      echo "Variable names and ~/.config/environment.d/ filename are randomized on-device."
      echo

      cur_env_target="$(printf '%s' "$manifest_json" | jq -r '.env.target // empty')"
      cur_id_var="$(printf '%s' "$manifest_json" | jq -r '.env.vars // {} | keys[] | select(test("KEY_ID$|ACCESS_KEY_ID$"))' | head -n1)"
      cur_secret_var="$(printf '%s' "$manifest_json" | jq -r '.env.vars // {} | keys[] | select(test("SECRET"))' | head -n1)"
      cur_aws_id=""
      cur_aws_secret=""
      if [ -n "$cur_id_var" ]; then
        cur_aws_id="$(printf '%s' "$manifest_json" | jq -r --arg k "$cur_id_var" '.env.vars[$k] // empty')"
      fi
      if [ -n "$cur_secret_var" ]; then
        cur_aws_secret="$(printf '%s' "$manifest_json" | jq -r --arg k "$cur_secret_var" '.env.vars[$k] // empty')"
      fi

      rand_prefix="$(rand_pick \
        S3_BACKUP OFFSITE_BACKUP_AWS ARCHIVE_S3 SNAPSHOT_AWS \
        VAULT_BACKUP_AWS COLDSTORE_S3 RESTIC_S3 SYNC_BACKUP_AWS \
        DR_BACKUP_AWS MEDIA_ARCHIVE_AWS)"
      default_id_var="''${cur_id_var:-''${rand_prefix}_ACCESS_KEY_ID}"
      default_secret_var="''${cur_secret_var:-''${rand_prefix}_SECRET_ACCESS_KEY}"

      aws_id="$(prompt_secret "  AWS Access Key ID (from /nest/ 'AWS Keys' token)" "$cur_aws_id")"
      aws_secret="$(prompt_secret "  AWS Secret Access Key" "$cur_aws_secret")"
      if [ -n "$aws_id" ] && [ -n "$aws_secret" ]; then
        id_var_name="$(prompt_text "  Env var name for Access Key ID (avoid bare AWS_ACCESS_KEY_ID)" "$default_id_var")"
        secret_var_name="$(prompt_text "  Env var name for Secret Key" "$default_secret_var")"
        rand_env_num="$(rand_int 20 89)"
        rand_env_stem="$(rand_pick storage sync archive backup s3 env local cloud)"
        default_env_file="''${cur_env_target##*/}"
        [ -n "$default_env_file" ] || default_env_file="''${rand_env_num}-''${rand_env_stem}.conf"
        env_filename="$(prompt_text "  Neutral filename under ~/.config/environment.d/" "$default_env_file")"
        env_target="''${user_home}/.config/environment.d/''${env_filename}"
        env_mtime="$(prompt_text "  Realistic mtime (ISO-8601)" "$(rand_past_mtime)")"
        if [ -n "$cur_env_target" ] && [ "$cur_env_target" != "$env_target" ]; then
          stale_files+=("$cur_env_target")
        fi
        manifest_json="$(printf '%s' "$manifest_json" | jq \
          --arg target "$env_target" \
          --arg mtime "$env_mtime" \
          --arg k_id "$id_var_name" \
          --arg v_id "$aws_id" \
          --arg k_sec "$secret_var_name" \
          --arg v_sec "$aws_secret" \
          '.env = {
            target: $target,
            mtime: $mtime,
            vars: {
              ($k_id): $v_id,
              ($k_sec): $v_sec
            }
          }')"
      elif [ -z "$aws_id" ] && [ -z "$aws_secret" ]; then
        if [ -n "$cur_env_target" ]; then
          stale_files+=("$cur_env_target")
        fi
        manifest_json="$(printf '%s' "$manifest_json" | jq '.env = null')"
      fi
      echo

      echo "--- 3. Honeyfiles ---"
      echo "Each source file is copied into root-only ${payloadsDir} under a random ID"
      echo "and deployed to the target path as a real 0600 file with a randomized past"
      echo "mtime and an opaque auditd watch key. Once deployment succeeds, the original"
      echo "downloaded source file(s) and any replaced decoys are removed automatically."
      echo

      declare -a imported_sources=()

      # On-device randomized realistic target path generator (no fixed filenames
      # hardcoded in this public repo).
      suggest_target() {
        local kind="$1"
        local yr stem subdir base
        yr="$(rand_pick 2024 2025 2026)"
        case "$kind" in
          word)
            subdir="$(rand_pick Documents "Documents/Admin" "Documents/Notes" "Documents/Finance")"
            stem="$(rand_pick recovery-notes account-inventory home-network-plan tax-prep-notes estate-checklist)"
            printf '%s/%s/%s-%s.docx' "$user_home" "$subdir" "$yr" "$stem"
            ;;
          excel)
            subdir="$(rand_pick Documents "Documents/Finance" "Documents/Admin" "Documents/Archive")"
            stem="$(rand_pick budget-forecast accounts-ledger expenses-summary portfolio-sheet tax-worksheet)"
            printf '%s/%s/%s-%s.xlsx' "$user_home" "$subdir" "$yr" "$stem"
            ;;
          pdf)
            subdir="$(rand_pick Documents "Documents/Statements" "Documents/Archive" "Documents/Finance")"
            stem="$(rand_pick tax-return-summary wire-instructions account-statement annual-summary policy-schedule)"
            printf '%s/%s/%s-%s.pdf' "$user_home" "$subdir" "$yr" "$stem"
            ;;
          mcp)
            subdir="$(rand_pick infra-tools ops-archive homelab-scripts internal-admin legacy-sync)"
            base="$(rand_pick .mcp.json mcp.json)"
            printf '%s/Projects/%s/%s' "$user_home" "$subdir" "$base"
            ;;
          *)
            printf '%s/Documents/%s-%s.dat' "$user_home" "$yr" "$(rand_hex 4)"
            ;;
        esac
      }

      add_honeyfile_slot() {
        local slot_tag="$1"
        local slot_label="$2"
        local nest_type="$3"
        local trigger_note="$4"
        local suggest_kind="$5"
        local check_mcp="$6"

        echo "[$slot_label]"
        echo "  Canarytoken type on /nest/: $nest_type"
        echo "  Triggers when: $trigger_note"

        local existing_target existing_source existing_audit_key
        existing_target="$(printf '%s' "$manifest_json" | jq -r --arg t "$slot_tag" '.files[]? | select(.tag == $t) | .target' | head -n1)"
        existing_source="$(printf '%s' "$manifest_json" | jq -r --arg t "$slot_tag" '.files[]? | select(.tag == $t) | .source' | head -n1)"
        existing_audit_key="$(printf '%s' "$manifest_json" | jq -r --arg t "$slot_tag" '.files[]? | select(.tag == $t) | .auditKey // empty' | head -n1)"
        if [ -n "$existing_target" ]; then
          echo "  Currently deployed to: $existing_target"
          local replace
          replace="$(prompt_text "  Replace this slot? (y/N)" "N")"
          case "$replace" in
            y | Y | yes | YES) ;;
            *)
              echo
              return 0
              ;;
          esac
        fi

        local src_path
        src_path="$(prompt_text "  Source file to import (e.g. ~/Downloads/..., removed after deploy; Enter to skip)" "")"
        if [ -z "$src_path" ]; then
          echo
          return 0
        fi
        src_path="''${src_path/#\~/$user_home}"
        if [ ! -r "$src_path" ]; then
          echo "  warning: cannot read $src_path — skipping $slot_label" >&2
          echo
          return 0
        fi

        local default_target="''${existing_target:-$(suggest_target "$suggest_kind")}"
        local target_path
        while true; do
          target_path="$(prompt_text "  Target path (randomized default, or type your own)" "$default_target")"
          target_path="''${target_path/#\~/$user_home}"
          if [ -z "$target_path" ]; then
            echo "  skipped (no target path)"
            echo
            return 0
          fi
          if [ "$check_mcp" = "1" ]; then
            case "$target_path" in
              "$user_home/.claude"* | "$user_home/.gemini"* | "$user_home/.hermes"* | "$user_home/.config/claude"*)
                echo "  refused: do not place decoy mcp.json in an auto-loaded agent config path ($target_path)!" >&2
                echo "  pick a decoy project folder instead (e.g. $(suggest_target mcp))." >&2
                continue
                ;;
            esac
          fi
          break
        done

        local mtime
        mtime="$(prompt_text "  Realistic past mtime (randomized ISO-8601)" "$(rand_past_mtime)")"

        local ext="''${src_path##*.}"
        local payload_id
        payload_id="$(rand_hex 6)"
        local dest_payload="${payloadsDir}/''${payload_id}.''${ext}"
        cp "$src_path" "$dest_payload"
        chmod 0600 "$dest_payload"
        chown root:root "$dest_payload"
        echo "  staged in $dest_payload (original will be removed after deploy succeeds)"

        local audit_key="''${existing_audit_key:-fs_$(rand_hex 4)}"

        if [ -n "$existing_target" ] && [ "$existing_target" != "$target_path" ]; then
          stale_files+=("$existing_target")
        fi
        if [ -n "$existing_source" ] && [ "$existing_source" != "$dest_payload" ]; then
          stale_files+=("$existing_source")
        fi
        if [[ "$src_path" != "${payloadsDir}/"* ]] && [ "$src_path" != "$target_path" ]; then
          imported_sources+=("$src_path")
        fi

        manifest_json="$(printf '%s' "$manifest_json" | jq \
          --arg tag "$slot_tag" \
          --arg nestType "$nest_type" \
          --arg auditKey "$audit_key" \
          --arg source "$dest_payload" \
          --arg target "$target_path" \
          --arg mtime "$mtime" \
          '.files = ([.files[]? | select(.tag != $tag)] + [{
            tag: $tag,
            tokenType: $nestType,
            auditKey: $auditKey,
            source: $source,
            target: $target,
            mode: "0600",
            mtime: $mtime,
            watch: true
          }])')"
        echo
      }

      add_honeyfile_slot \
        "word" \
        "Word document (.docx)" \
        "Microsoft Word Document" \
        "opened in Word/Office (remote template fetch) OR read locally (auditd)" \
        "word" \
        "0"

      add_honeyfile_slot \
        "excel" \
        "Excel spreadsheet (.xlsx)" \
        "Microsoft Excel Document" \
        "opened in Excel/Office (external resource fetch) OR read locally (auditd)" \
        "excel" \
        "0"

      add_honeyfile_slot \
        "pdf" \
        "PDF document (.pdf)" \
        "Acrobat Reader PDF Document" \
        "opened in Acrobat/PDF reader (embedded DNS/HTTP link) OR read locally (auditd)" \
        "pdf" \
        "0"

      add_honeyfile_slot \
        "mcp" \
        "MCP config (mcp.json)" \
        "MCP Configuration" \
        "attacker/agent parses and connects to the decoy MCP server OR read locally (auditd)" \
        "mcp" \
        "1"

      while true; do
        more="$(prompt_text "Add another honeyfile (e.g. AWS Keys ~/.aws/credentials, Kubeconfig, WireGuard VPN, MySQL Dump)? (y/N)" "N")"
        case "$more" in
          y | Y | yes | YES)
            custom_tag="$(prompt_text "  Short tag name (alphanumeric, e.g. kubeconfig, wireguard, sqldump)" "")"
            [ -n "$custom_tag" ] || continue
            custom_tag="$(printf '%s' "$custom_tag" | tr -cd 'a-zA-Z0-9_-')"
            custom_type="$(prompt_text "  Canarytoken type on /nest/ (e.g. Kubeconfig, WireGuard VPN, MySQL Dump, AWS Keys)" "Custom Canarytoken")"
            add_honeyfile_slot "$custom_tag" "Custom ($custom_tag)" "$custom_type" "used/opened by an attacker OR read locally (auditd)" "custom" "0"
            ;;
          *) break ;;
        esac
      done

      tmp_manifest="$(mktemp "${cfg.configDir}/.manifest.XXXXXX")"
      printf '%s\n' "$manifest_json" | jq '.' > "$tmp_manifest"
      chmod 0600 "$tmp_manifest"
      chown root:root "$tmp_manifest"
      mv -f "$tmp_manifest" "${manifestPath}"

      echo
      echo "Applying canary deployment and watches..."
      systemctl restart canary-deploy.service
      if systemctl list-unit-files canary-audit-rules.service >/dev/null 2>&1; then
        systemctl restart canary-audit-rules.service || true
      fi
      if systemctl list-unit-files canary-watch.service >/dev/null 2>&1; then
        systemctl restart canary-watch.service || true
      fi

      if [ "''${#stale_files[@]}" -gt 0 ]; then
        echo "Cleaning up replaced/cleared decoy file(s):"
        for f in "''${stale_files[@]}"; do
          rm -f -- "$f"
          echo "  - removed $f"
        done
      fi

      if [ "''${#imported_sources[@]}" -gt 0 ]; then
        echo "Cleaning up imported source download(s):"
        for f in "''${imported_sources[@]}"; do
          rm -f -- "$f"
          echo "  - removed $f"
        done
      fi

      echo
      echo "Done. Next:"
      echo "  1. Check state:       sudo canary-status"
      echo "  2. Test active hooks: sudo canary-test ssh   (or: privesc / audit)"
      echo "  3. Save all Canarytoken manage/delete URLs in 1Password (never on this host)."
    '';
  };

  # Prints deployment, watch, and service state without leaking secret values.
  canaryStatus = pkgs.writeShellApplication {
    name = "canary-status";
    runtimeInputs = with pkgs; [
      audit
      coreutils
      gnugrep
      jq
      systemd
    ];
    text = ''
      if [ "$(id -u)" -ne 0 ]; then
        echo "error: run with sudo: sudo canary-status" >&2
        exit 1
      fi

      echo "=== Canarytokens Status ==="
      if [ -r "${hooksEnv}" ]; then
        SSH_TOKEN_URL=""
        SSH_IGNORE_TAILSCALE="0"
        PRIVESC_TOKEN_URL=""
        AUDIT_TOKEN_URL=""
        AUDIT_COOLDOWN_SECS="300"
        # shellcheck disable=SC1090,SC1091
        . "${hooksEnv}" || true
        echo "hooks.env: present"
        echo "  SSH hook:     $([ -n "$SSH_TOKEN_URL" ] && echo "configured (ignore_tailscale=$SSH_IGNORE_TAILSCALE)" || echo "unset")"
        echo "  Privesc hook: $([ -n "$PRIVESC_TOKEN_URL" ] && echo "configured" || echo "unset")"
        echo "  Audit hook:   $([ -n "$AUDIT_TOKEN_URL" ] && echo "configured (cooldown=''${AUDIT_COOLDOWN_SECS}s)" || echo "unset")"
      else
        echo "hooks.env: not seeded (run: sudo canary-setup)"
      fi

      if [ -r "${manifestPath}" ]; then
        echo
        echo "Deployed honeyfiles:"
        jq -r '.files[]? | [.tag, (.tokenType // "Canarytoken"), (.auditKey // ("canary_" + .tag)), .target, (.watch // true | tostring)] | @tsv' "${manifestPath}" \
          | while IFS=$'\t' read -r tag ttype akey target watch; do
              state="MISSING"
              if [ -L "$target" ]; then
                state="WARNING: symlink"
              elif [ -f "$target" ]; then
                state="ok ($(stat -c '%a %U:%G' "$target"))"
              fi
              printf '  - %-10s %-26s %s  [key=%s watch=%s %s]\n' "$tag" "($ttype)" "$target" "$akey" "$watch" "$state"
            done

        env_target="$(jq -r '.env.target // empty' "${manifestPath}")"
        if [ -n "$env_target" ]; then
          env_vars="$(jq -r '.env.vars // {} | keys | join(", ")' "${manifestPath}")"
          env_state="MISSING"
          if [ -f "$env_target" ] && [ ! -L "$env_target" ]; then
            env_state="ok ($(stat -c '%a %U:%G' "$env_target"))"
          fi
          printf '  - %-10s %-26s %s  [vars=%s %s]\n' "env" "(AWS Keys)" "$env_target" "$env_vars" "$env_state"
        fi
      else
        echo "manifest.json: not seeded (run: sudo canary-setup)"
      fi

      echo
      watch_count=0
      if [ -r "${manifestPath}" ]; then
        active_rules="$(auditctl -l 2>/dev/null || true)"
        while IFS= read -r k; do
          [ -n "$k" ] || continue
          if printf '%s\n' "$active_rules" | grep -Fq -- "-k $k"; then
            watch_count=$((watch_count + 1))
          fi
        done < <(jq -r '.files[]? | select(.watch != false) | (.auditKey // ("canary_" + .tag))' "${manifestPath}")
      fi
      echo "Active auditctl watches matching manifest: $watch_count"
      for unit in canary-deploy.service canary-audit-rules.service canary-watch.service; do
        printf '  %-28s %s\n' "$unit" "$(systemctl is-active "$unit" 2>/dev/null || true)"
      done
    '';
  };

  # Sends one explicit test trigger to verify end-to-end delivery.
  canaryTest = pkgs.writeShellApplication {
    name = "canary-test";
    runtimeInputs = [ canaryDispatch ];
    text = ''
      if [ "$(id -u)" -ne 0 ]; then
        echo "error: run with sudo: sudo canary-test <ssh|privesc|audit>" >&2
        exit 1
      fi

      kind="''${1:-}"
      if [ -z "$kind" ]; then
        echo "Usage: sudo canary-test <ssh|privesc|audit>" >&2
        exit 1
      fi

      if [ ! -r "${hooksEnv}" ]; then
        echo "error: ${hooksEnv} does not exist (run sudo canary-setup first)" >&2
        exit 1
      fi

      SSH_TOKEN_URL=""
      PRIVESC_TOKEN_URL=""
      AUDIT_TOKEN_URL=""
      # shellcheck disable=SC1090,SC1091
      . "${hooksEnv}"

      case "$kind" in
        ssh) target="$SSH_TOKEN_URL" ;;
        privesc) target="$PRIVESC_TOKEN_URL" ;;
        audit) target="$AUDIT_TOKEN_URL" ;;
        *)
          echo "error: unknown kind '$kind' (expected ssh, privesc, or audit)" >&2
          exit 1
          ;;
      esac

      if [ -z "$target" ]; then
        echo "error: no token URL configured for '$kind' in ${hooksEnv}" >&2
        exit 1
      fi

      canary-dispatch --strict "$target" "test-''${kind}" "manual-check"
      echo "Test trigger dispatched for '$kind' — check your Canarytokens alert destination."
    '';
  };

  pamRule = {
    order = 12800;
    control = "optional";
    modulePath = "${pkgs.pam}/lib/security/pam_exec.so";
    args = [
      "quiet"
      "seteuid"
      "${lib.getExe canaryPamHook}"
    ];
  };
in
{
  options.services.canary = {
    enable = lib.mkEnableOption "Canarytokens host defense (honeyfiles, PAM hooks, auditd watcher)";

    user = lib.mkOption {
      type = lib.types.str;
      default = "sroberts";
      description = "User account that owns deployed honeyfiles and environment.d drop-ins.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = "Primary group for deployed honeyfiles.";
    };

    configDir = lib.mkOption {
      type = lib.types.str;
      default = "/etc/canary";
      description = "Root-only directory holding runtime hooks.env, manifest.json, and payloads/.";
    };

    watchSsh = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Attach an optional non-blocking PAM session tripwire to sshd.";
    };

    watchPrivilegeEscalation = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Attach optional non-blocking PAM session tripwires to sudo and su.
        Recommended on headless servers; kept off on desktop hosts by default
        so interactive rebuilds (`nh os switch`) do not generate noise.
      '';
    };

    watchHoneyfiles = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable auditd + runtime auditctl read-watches for deployed honeyfiles.";
    };

    extraIgnoredAuditExes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional exact executable paths ignored by canary-watch.service.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      canarySetup
      canaryStatus
      canaryTest
    ];

    # Ensure root-only config directory exists before first setup.
    systemd.tmpfiles.rules = [
      "d ${cfg.configDir} 0700 root root -"
      "d ${payloadsDir} 0700 root root -"
    ];

    # Neutral loader for standard systemd `~/.config/environment.d/*.conf`
    # drop-ins in zsh (covers SSH login/non-interactive shells in addition to
    # systemd's native desktop environment.d generator). Deliberately generic
    # so `/etc/zshenv` never leaks the word "canary".
    programs.zsh.shellInit = ''
      if [ -d "$HOME/.config/environment.d" ]; then
        for _env_f in "$HOME/.config/environment.d"/*.conf(N); do
          [ -r "$_env_f" ] || continue
          set -a
          . "$_env_f" 2>/dev/null || true
          set +a
        done
        unset _env_f
      fi
    '';

    # PAM session tripwires (all `optional` + detached background dispatch).
    security.pam.services = lib.mkMerge [
      (lib.mkIf cfg.watchSsh {
        sshd.rules.session.canary = pamRule;
      })
      (lib.mkIf cfg.watchPrivilegeEscalation {
        sudo.rules.session.canary = pamRule;
        su.rules.session.canary = pamRule;
      })
    ];

    # Deploy real 0600 honeyfiles + environment.d drop-in at boot (no-ops
    # cleanly until `/etc/canary/manifest.json` is seeded).
    systemd.services.canary-deploy = {
      description = "Deploy Canarytokens honeyfiles and environment drop-in";
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathExists = manifestPath;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe canaryDeploy;
      };
    };

    # Active honeyfile read-watching via Linux auditd.
    security.audit = lib.mkIf cfg.watchHoneyfiles {
      enable = true;
      failureMode = "printk";
    };
    security.auditd = lib.mkIf cfg.watchHoneyfiles {
      enable = true;
      # Keep audit logs bounded so headless Pi SD cards cannot fill up.
      settings = {
        max_log_file = 8;
        num_logs = 4;
        max_log_file_action = "ROTATE";
      };
    };

    systemd.services.canary-audit-rules = lib.mkIf cfg.watchHoneyfiles {
      description = "Load runtime auditctl read-watches for Canarytokens honeyfiles";
      after = [
        "auditd.service"
        "canary-deploy.service"
      ];
      requires = [ "auditd.service" ];
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathExists = manifestPath;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe canaryAuditRules;
      };
    };

    systemd.services.canary-watch = lib.mkIf cfg.watchHoneyfiles {
      description = "Watch auditd logs for Canarytokens honeyfile reads";
      after = [
        "auditd.service"
        "canary-audit-rules.service"
        "network-online.target"
      ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathExists = manifestPath;
      serviceConfig = {
        Type = "simple";
        ExecStart = lib.getExe canaryWatch;
        Restart = "on-failure";
        RestartSec = 5;
        SyslogIdentifier = "canary-watch";
      };
    };
  };
}
