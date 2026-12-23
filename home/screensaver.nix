# Omarchy-style fullscreen terminal screensaver (screensaver / screensaverRun / screensaverDismiss).
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  inherit (import ./lib/compositor.nix) compositorDetectFn shQuoteCmdFn;
  # Screensaver, Omarchy-style: a random spy- or hacker-movie quote, animated by
  # terminaltexteffects (`tte`) with a random effect per pass, in a
  # fullscreen black ghostty on every output, mirrored: every screen plays the
  # same quote with the same effect at the same moment. Any key, or focus
  # leaving the screensaver, dismisses it. Dismissing within the first 5 s
  # after the screensaver appears returns straight to the desktop without
  # locking (so nudging the mouse or tapping a key right as idle kicks in
  # doesn't force a password prompt); after 5 s, dismissing — or any other
  # exit path — always locks the session.
  #
  #   screensaver          start it on every output (no-op if locked or running)
  #   screensaver --stop   close every screensaver window (locking after 5 s)
  #
  # Triggered by Noctalia's idle manager ([idle.behavior.screensaver], 5 min,
  # half the lock timeout like Omarchy's 2.5/5). Its resume_command runs
  # `--stop` on the first input after idle, and screensaver-run also enables
  # terminal any-event mouse tracking (DECSET 1003) once placed, so mouse
  # movement dismisses it (unlock-free within 5 s, locking after) whether
  # launched from idle or from the system menu. When the 10 min idle lock
  # comes up over a running screensaver, it takes focus, so the windows see
  # focus leave and close behind the lock screen; unlocking never reveals a
  # stale screensaver.
  #
  # Windows are found by app-id (ghostty `--class`, which must be a valid GTK
  # application id, hence the dots). The window rule that makes them
  # fullscreen is in wayland.windowManager.niri.settings.window-rule.
  screensaverAppId = "dev.sjr.screensaver";

  # Unlock-free grace window after the screensaver finishes placing its
  # windows (ms). Within this window, dismissing returns straight to the
  # desktop; after it elapses, every exit path locks the session.
  screensaverGraceMs = 5000;

  # Shared monotonic-clock helpers (pure bash against /proc/uptime — immune to
  # NTP steps and fork-free) for the grace window. Fails closed (returns 1 =>
  # lock) if the timestamp file is missing or malformed.
  screensaverNowMsFn = ''
    now_ms() {
      local up sec frac frac3
      read -r up _ < /proc/uptime
      case "$up" in
        *.*)
          sec=''${up%%.*}
          frac=''${up#*.}000
          ;;
        *)
          sec=$up
          frac=000
          ;;
      esac
      frac3=''${frac:0:3}
      printf '%d\n' $((10#$sec * 1000 + 10#$frac3))
    }
  '';

  screensaverGraceFn = ''
    ${screensaverNowMsFn}
    in_grace() {
      local d=$1 started now
      if [ -r "$d/ready" ]; then
        read -r started < "$d/ready" || return 1
      elif [ -r "$d/started" ]; then
        read -r started < "$d/started" || return 1
      else
        return 1
      fi
      case "$started" in
        "" | *[!0-9]*) return 1 ;;
      esac
      now=$(now_ms)
      [ "$((now - started))" -lt ${toString screensaverGraceMs} ]
    }
  '';

  # The one way a screensaver ends: during the 5 s grace window, mark the
  # dismiss in $dir/grace-dismiss (so closing windows' EXIT traps agree) and
  # close the windows without locking. Once grace has elapsed, lock first,
  # wait for the lock screen to be up, then close the windows. Noctalia's lock
  # is a session lock, which draws above every window, so the desktop is never
  # visible in between. The windows close only after the lock is confirmed. If
  # it never comes up (5 s), they stay open, so a lock failure leaves the
  # screensaver on screen rather than revealing the desktop unlocked; a
  # keypress then retries. A no-op when no screensaver is open, so the idle
  # manager's resume_command cannot lock a session whose screensaver never
  # started (e.g. input during the pre-action fade).
  screensaverDismiss = pkgs.writeShellApplication {
    name = "screensaver-dismiss";
    runtimeInputs = [
      config.programs.noctalia.package
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      ${compositorDetectFn}
      ${screensaverGraceFn}

      app_id=${lib.escapeShellArg screensaverAppId}
      dir="''${XDG_RUNTIME_DIR:-/tmp}/screensaver"
      comp=$(active_compositor)

      case "$comp" in
        niri)
          mapfile -t windows < <(niri msg -j windows \
            | jq -r --arg a "$app_id" '.[] | select(.app_id == $a) | .id')
          ;;
        umbriel)
          mapfile -t windows < <(umbriel windows --json \
            | jq -r --arg a "$app_id" '.[] | select(.app_id == $a) | .id')
          ;;
        *)
          exit 0
          ;;
      esac
      [ "''${#windows[@]}" -gt 0 ] || exit 0

      if [ -d "$dir" ] && { [ -e "$dir/grace-dismiss" ] || in_grace "$dir"; }; then
        touch "$dir/grace-dismiss"
      else
        locked() {
          noctalia msg status 2>/dev/null | jq -e '.locked' >/dev/null
        }
        locked || noctalia msg session lock >/dev/null 2>&1 || true
        for _ in $(seq 50); do
          locked && break
          sleep 0.1
        done
        if ! locked; then
          echo "screensaver-dismiss: session did not lock; leaving the screensaver up" >&2
          exit 1
        fi
      fi

      case "$comp" in
        niri)
          for id in "''${windows[@]}"; do niri msg action close-window --id "$id" || true; done
          ;;
        umbriel)
          for id in "''${windows[@]}"; do umbriel msg window-close "$id" || true; done
          ;;
      esac
    '';
  };

  screensaverQuotes = import ./screensaver-quotes.nix { inherit lib pkgs; };

  # The loop inside each window: `screensaver-run <state-dir> <index>`.
  #
  # Every output shows the same thing at the same moment. Window 0 leads:
  # before each pass it waits until every window has reported in for that
  # pass, holds the previous quote long enough to read, then publishes the
  # pass in $dir/pass ("N SEED COLS LINES QUOTE", written atomically). Every
  # window, the leader included, then plays it. Mirroring rests on
  # `tte --seed`, which seeds Python's global `random`, so it fixes both the
  # effect choice and the effect's own randomness: with the same seed and the
  # same canvas, every window renders the same frames. The canvas is the
  # smallest terminal grid across the windows (each reports its size as it
  # checks in), centred on the larger screens.
  #
  # Each window polls for a key (0.1 s read timeout) the whole time, and for
  # focus leaving the screensaver once $dir/ready exists, i.e. once the
  # launcher has finished moving windows between outputs. A window that
  # never reports in only delays a pass by the 30 s check-in timeout.
  screensaverRun = pkgs.writeShellApplication {
    name = "screensaver-run";
    runtimeInputs = [
      pkgs.terminaltexteffects
      pkgs.ncurses # tput
      pkgs.coreutils # shuf, sort
      pkgs.findutils
      pkgs.gnugrep
      pkgs.gawk
      pkgs.gnused
      pkgs.jq
      config.programs.noctalia.package # on_exit's lock
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
    ];
    text = ''
      ${compositorDetectFn}
      ${screensaverGraceFn}

      app_id=${lib.escapeShellArg screensaverAppId}
      dir=$1
      index=$2
      comp=$(active_compositor)

      stop_tte() {
        if [ -n "''${tte_pid:-}" ]; then kill "$tte_pid" 2>/dev/null || true; fi
        tte_pid=
      }

      # This script exiting closes its window (ghostty -e), so once the 5 s
      # unlock-free grace window has elapsed, EVERY exit path must leave the
      # session locked, not just quit_all. Without this, a failing command
      # under writeShellApplication's errexit, a crash in a helper, or the
      # window being closed from the compositor (HUP) would reveal the desktop
      # unlocked; with one output there is no other window to notice focus
      # leave, so it stayed that way until the idle lock. Lock directly first
      # (the dismiss helper is a no-op once this window is already gone from
      # the window list), then let it close any other screensaver windows.
      # Already locked (dismissed from another window, or --stop) makes both
      # steps no-ops; during grace (or after a grace dismiss) we skip locking
      # and still close any other screensaver windows. quit_all sets
      # $dismissed after its own dismiss, so a clean dismiss skips the lot.
      # Focus-watch state (see start_focus_watch below), set up before the
      # EXIT trap so on_exit can always stop the stream.
      ev=
      ev_pid=
      polls=0
      stop_focus_watch() {
        if [ -n "$ev_pid" ]; then kill "$ev_pid" 2>/dev/null || true; fi
        ev_pid=
      }

      dismissed=
      on_exit() {
        printf '\033[?1003l\033[?1006l' 2>/dev/null || true
        stty echo icanon 2>/dev/null || true
        stop_tte
        stop_focus_watch || true
        [ -z "$dismissed" ] || return 0
        if [ -e "$dir/grace-dismiss" ] || in_grace "$dir"; then
          [ -d "$dir" ] && touch "$dir/grace-dismiss"
        elif ! noctalia msg status 2>/dev/null | jq -e '.locked' >/dev/null; then
          noctalia msg session lock >/dev/null 2>&1 || true
        fi
        ${lib.getExe screensaverDismiss} >/dev/null 2>&1 || true
      }
      trap on_exit EXIT
      # The window is being closed (dismissed from another window, by
      # --stop, or from the compositor): exit, and on_exit locks if needed.
      trap 'exit 0' INT TERM HUP

      # A key or a focus change here: lock, then close every window. If the
      # lock fails, the screensaver keeps running and the next key retries.
      quit_all() {
        if ${lib.getExe screensaverDismiss}; then
          dismissed=1
          exit 0
        fi
      }

      is_screensaver_focused() {
        case "$comp" in
          niri)
            niri msg -j focused-window | jq -e --arg a "$app_id" '.app_id == $a' >/dev/null
            ;;
          umbriel)
            umbriel focused-window --json 2>/dev/null | jq -e --arg a "$app_id" '.app_id == $a' >/dev/null
            ;;
          *)
            return 0
            ;;
        esac
      }

      # Focus watching is event-driven. Asking the compositor on every tick
      # meant a `niri msg`/`umbriel` call plus `jq` every 0.1 s, about 20
      # processes a second per output for the whole idle period. Instead,
      # each window holds the compositor's event stream open on fd $ev
      # (niri's event-stream; Umbriel's subscribe, whose windows family
      # reports focus changes) and runs is_screensaver_focused only after an
      # event arrives. `read -t 0` is a builtin, so an idle tick forks
      # nothing. A slow fallback check every ~2 s (20 ticks) covers anything
      # no event reports, such as the session lock taking the keyboard, and
      # carries on alone if the stream dies (EOF).
      start_focus_watch() {
        case "$comp" in
          niri) exec {ev}< <(exec niri msg -j event-stream 2>/dev/null) ;;
          umbriel) exec {ev}< <(exec umbriel subscribe windows,workspaces,layers 2>/dev/null) ;;
          *) return 0 ;;
        esac
        ev_pid=$!
      }
      # Succeeds when focus is worth checking: an event arrived, or the
      # fallback interval elapsed.
      focus_due() {
        polls=$((polls + 1))
        if [ -n "$ev" ] && read -r -t 0 -u "$ev"; then
          local rc=0
          read -r -t 0.01 -u "$ev" _ || rc=$?
          if [ "$rc" -eq 1 ]; then
            # EOF: the stream is gone; keep the fallback check only.
            exec {ev}<&-
            ev=
          else
            # Drain the burst (full snapshots, so only the newest matters).
            while read -r -t 0.01 -u "$ev" _; do :; done
          fi
          polls=0
          return 0
        fi
        if [ "$polls" -ge 20 ]; then
          polls=0
          return 0
        fi
        return 1
      }

      # One poll step: exit everything on a key or mouse event, or on focus
      # leaving the screensaver windows once placement is done.
      tick() {
        if read -rsn1 -t 0.1; then
          # Drain the rest of any multi-byte escape sequence (mouse report,
          # arrow key) so one event never re-triggers quit_all if a lock
          # attempt fails and the screensaver stays up.
          while read -rsn1 -t 0.01; do :; done
          quit_all
        fi
        if [ -e "$dir/ready" ] && focus_due && ! is_screensaver_focused; then
          quit_all
        fi
      }

      # layout QUOTE COLS > text — wrap the quote to fill the shared grid and
      # centre it. The wrap width is the grid minus a margin, then narrowed
      # as far as it goes without adding a line, so the lines come out even
      # (no single word stranded on the last one). A one-speaker quote has
      # each line centred in the block; an exchange stays left-aligned so the
      # speaker names line up. The attribution sits right-aligned under it.
      # tte then centres the whole block on the canvas.
      layout() {
        local body attr width lines narrower
        body=$(sed '/^@@$/,$d' "$1")
        attr=$(sed '1,/^@@$/d' "$1")
        width=$(($2 - 8))
        [ "$width" -ge 20 ] || width=20
        lines=$(printf '%s\n' "$body" | fold -s -w "$width" | wc -l)
        while [ "$width" -gt 12 ]; do
          narrower=$(printf '%s\n' "$body" | fold -s -w $((width - 1)) | wc -l)
          [ "$narrower" -eq "$lines" ] || break
          width=$((width - 1))
        done
        {
          printf '%s\n' "$body" | fold -s -w "$width" | sed 's/[[:space:]]*$//'
          echo "@@"
          printf '%s\n' "$attr"
        } | LC_ALL=C.UTF-8 gawk '
          /^@@$/ { sep = 1; next }
          { if (sep) a[++na] = $0; else b[++nb] = $0
            if (length($0) > w) w = length($0) }
          END {
            # A dialogue exchange (its only attribution line is the film)
            # stays left-aligned so the speaker names line up.
            for (i = 1; i <= nb; i++)
              printf "%*s%s\n", (na == 1 ? 0 : int((w - length(b[i])) / 2)), "", b[i]
            print ""
            for (i = 1; i <= na; i++) printf "%*s\n", w, a[i]
          }'
      }

      # The pass number currently published in $dir/pass (0 if none yet).
      published() {
        if [ -e "$dir/pass" ]; then awk '{ print $1; exit }' "$dir/pass"; else echo 0; fi
      }

      # Disable tty echo and canonical mode for the whole run: `read -s` only
      # suppresses echo while `read` itself is active, so mouse-tracking escape
      # sequences arriving between `tick` calls (or while dismissing) would
      # otherwise echo onto the terminal at the cursor. Also clear ICANON so
      # Ghostty sees TUI mode (!ECHO && !ICANON) rather than a password prompt
      # (!ECHO && ICANON), which otherwise draws its padlock indicator in the
      # lower-right corner.
      stty -echo -icanon 2>/dev/null || true
      printf '\033[?25l' # hide the terminal cursor
      # Open the event stream before placement ends, so the first check at
      # $dir/ready runs on the initial snapshot.
      start_focus_watch
      while [ ! -e "$dir/ready" ]; do tick; done
      # Enable terminal any-event mouse tracking (DECSET 1003 + SGR 1006)
      # once placement finishes so moving or clicking the mouse dismisses the
      # screensaver even when launched manually (outside an idle period, where
      # Noctalia's resume_command never fires). Enabled after $dir/ready so
      # window mapping/placement under the cursor can't emit a spurious event.
      printf '\033[?1003h\033[?1006h'
      total=$(cat "$dir/count")

      n=0
      last=
      while true; do
        n=$((n + 1))
        # Check in for pass n with this window's current grid.
        printf '%s %s %s\n' "$n" "$(tput cols)" "$(tput lines)" > "$dir/at-$index.tmp"
        mv "$dir/at-$index.tmp" "$dir/at-$index"

        if [ "$index" -eq 0 ]; then
          waited=0
          while [ "$(cat "$dir"/at-* 2>/dev/null | awk -v n="$n" '$1 == n' | wc -l)" -lt "$total" ] \
            && [ "$waited" -lt 300 ]; do
            tick
            waited=$((waited + 1))
          done
          # Hold the finished quote long enough to read (6 s).
          if [ "$n" -gt 1 ]; then for _ in $(seq 60); do tick; done; fi
          read -r cols lines < <(cat "$dir"/at-* | awk -v n="$n" '
            $1 == n { if (!c || $2 < c) c = $2; if (!l || $3 < l) l = $3 }
            END { print c, l }')
          # A random quote, never the same one twice in a row, laid out once
          # for the shared grid so every window plays identical text.
          quote=$(find ${screensaverQuotes} -name '*.txt' | grep -vxF -- "$last" | shuf -n1)
          last=$quote
          layout "$quote" "$cols" > "$dir/text-$n"
          rm -f "$dir/text-$((n - 2))"
          # Canvas height: two rows under the smallest grid, so even that
          # window has a spare row to shift the canvas into for centring.
          printf '%s %s %s %s %s\n' "$n" "$(shuf -i 1-2147483647 -n1)" "$cols" "$((lines - 2))" "$dir/text-$n" \
            > "$dir/pass.tmp"
          mv "$dir/pass.tmp" "$dir/pass"
        fi

        while [ "$(published)" -lt "$n" ]; do tick; done
        read -r _ seed cols lines quote < "$dir/pass"

        # tte draws its canvas downward from the cursor, and its vertical
        # canvas anchor counts from the terminal's bottom, so on a window
        # taller than the shared canvas `--anchor-canvas c` leaves the
        # padding all below the text. Centre vertically here instead, and let
        # tte centre only horizontally (`s`: column offset, no row offset).
        #
        # Inside the canvas, tte centres the text with integer maths that can
        # leave it a row high (rows count up from the bottom: the text's
        # bottom row is 1 + delta, delta = canvas centre row - h/2). Redo that
        # sum, then move the cursor so the TEXT, not the canvas, lands
        # centred in this window. Clamped so the canvas stays on screen and
        # tte's row-per-line prep never scrolls it.
        rows=$(tput lines)
        h=$(wc -l < "$quote")
        delta=$((1 + (lines - 1) / 2 - h / 2))
        above=$((lines - h - delta)) # canvas rows above the text
        top=$(((rows - h) / 2 - above))
        [ "$top" -le $((rows - lines - 1)) ] || top=$((rows - lines - 1))
        [ "$top" -ge 0 ] || top=0
        clear
        tput cup "$top" 0
        # print is excluded: it is a plain typewriter, not a screensaver.
        # --no-restore-cursor/--no-eol: by default tte re-shows the cursor
        # and prints a newline when an effect ends, leaving a cursor on
        # screen through the hold between quotes.
        # --frame-rate 60 is tte's default and the rate its effects are
        # tuned for. tte paces effects in frames, not seconds, so the rate is
        # also the playback speed: 120 ran every effect at double speed and
        # made ghostty and Umbriel's scanline window effect redraw 120 times
        # a second on every output for the whole idle period, on battery.
        tte --input-file "$quote" \
          --seed "$seed" \
          --frame-rate 60 \
          --canvas-width "$cols" --canvas-height "$lines" \
          --anchor-canvas s --anchor-text c \
          --no-restore-cursor --no-eol \
          --random-effect --exclude-effects print </dev/null &
        tte_pid=$!
        while kill -0 "$tte_pid" 2>/dev/null; do tick; done
        tte_pid=
      done
    '';
  };

  screensaver = pkgs.writeShellApplication {
    name = "screensaver";
    runtimeInputs = [
      config.programs.noctalia.package
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      ${compositorDetectFn}
      ${shQuoteCmdFn}
      ${screensaverNowMsFn}

      app_id=${lib.escapeShellArg screensaverAppId}
      dir="''${XDG_RUNTIME_DIR:-/tmp}/screensaver"
      comp=$(active_compositor)

      ids() {
        case "$comp" in
          niri)
            niri msg -j windows | jq -r --arg a "$app_id" '[.[] | select(.app_id == $a) | .id] | sort[]'
            ;;
          umbriel)
            umbriel windows --json | jq -r --arg a "$app_id" '[.[] | select(.app_id == $a) | .id] | sort[]'
            ;;
        esac
      }

      if [ "''${1:-}" = "--stop" ]; then
        exec ${lib.getExe screensaverDismiss}
      fi

      case "$comp" in
        niri | umbriel) ;;
        *) exit 0 ;;
      esac

      # Under the lock screen nobody would see it, and it would still be
      # there after unlock.
      if noctalia msg status 2>/dev/null | jq -e '.locked' >/dev/null; then exit 0; fi
      [ -z "$(ids)" ] || exit 0

      rm -rf "$dir"
      mkdir -p "$dir"
      now_ms > "$dir/started"
      # Whatever happens below, release the windows: they wait for this file
      # before they start (and before they watch focus). Writing the monotonic
      # timestamp atomically also anchors the 5 s unlock-free grace window to
      # the moment placement finishes and the screensaver is visible.
      mark_ready() {
        now_ms > "$dir/ready.tmp"
        mv "$dir/ready.tmp" "$dir/ready"
      }
      trap mark_ready EXIT

      # Each output's font size is set from its logical size so every screen
      # gets about the same character grid, ~64 columns by 18+ rows: the
      # quote then fills a laptop panel and a 27" monitor alike. JetBrains
      # Mono's cell is 0.6 em wide and ~1.32 em tall, and ghostty renders a
      # point as 4/3 logical px, so a cell is ~0.8 pt wide and ~1.76 pt tall.
      # The windows still share the smallest grid, so a miss here only costs
      # a little margin, never alignment.
      # Names and sizes come from ONE query, sorted by name so indices stay
      # paired across the spawn and placement loops.
      outputs=()
      sizes=()
      case "$comp" in
        niri)
          while read -r name size; do
            outputs+=("$name")
            sizes+=("$size")
          done < <(niri msg -j outputs \
            | jq -r 'to_entries | sort_by(.key)[]
                | select(.value.current_mode != null and .value.logical != null)
                | "\(.key) \([(.value.logical.width / (0.8 * 64)), (.value.logical.height / (1.76 * 18))]
                    | [min, 12] | max | floor)"')
          home=$(niri msg -j focused-output | jq -r '.name')
          ;;
        umbriel)
          while read -r name size; do
            outputs+=("$name")
            sizes+=("$size")
          done < <(umbriel outputs --json \
            | jq -r 'sort_by(.name)[]
                | select(.enabled and .logical_size.width > 0 and .logical_size.height > 0)
                | "\(.name) \([(.logical_size.width / (0.8 * 64)), (.logical_size.height / (1.76 * 18))]
                    | [min, 12] | max | floor)"')
          home=$(umbriel outputs --json | jq -r 'first(.[] | select(.focused) | .name) // empty')
          ;;
      esac

      # Spawn every window up front, through the compositor so they are its
      # children, not ours. They all open on the focused output, however slowly
      # ghostty starts; placement happens once they exist, so it never depends
      # on start-up timing. Window i is sized for output i and titled
      # "screensaver i" (a fixed --title, which the program can't change),
      # which is how placement finds it.
      for i in "''${!outputs[@]}"; do
        cmd=(
          ${lib.getExe config.programs.ghostty.package}
          --class="$app_id"
          --title="screensaver $i"
          --gtk-single-instance=false
          --background=#000000
          --font-size="''${sizes[$i]}"
          --window-padding-x=0 --window-padding-y=0
          --window-decoration=none
          --confirm-close-surface=false
          --mouse-hide-while-typing=true
          -e ${lib.getExe screensaverRun} "$dir" "$i"
        )
        case "$comp" in
          niri) niri msg action spawn -- "''${cmd[@]}" ;;
          umbriel) umbriel msg spawn "$(sh_quote_cmd "''${cmd[@]}")" ;;
        esac
      done

      # Up to 30 s for all of them to map.
      mapfile -t windows < <(ids)
      for _ in $(seq 300); do
        [ "''${#windows[@]}" -ge "''${#outputs[@]}" ] && break
        sleep 0.1
        mapfile -t windows < <(ids)
      done

      # Move window i to output i, found by its title: each was sized for
      # its own output. A window that is already there gets a no-op move.
      placed=()
      home_id=
      case "$comp" in
        niri)
          for i in "''${!outputs[@]}"; do
            id=$(niri msg -j windows | jq -r --arg a "$app_id" --arg t "screensaver $i" \
              'first(.[] | select(.app_id == $a and .title == $t) | .id) // empty')
            [ -n "$id" ] || continue
            niri msg action move-window-to-monitor --id "$id" "''${outputs[$i]}"
            placed+=("$id")
            [ "''${outputs[$i]}" != "$home" ] || home_id=$id
          done
          # A window moved by --id lands as a new column beside that output's
          # active one, and niri does not scroll the view to it: it sits off to
          # the side, partly off-screen, with the desktop still showing. Focusing
          # each one makes it its workspace's active column and scrolls it into
          # view. Then leave focus on the home output's window, so dismissing
          # lands you back where you were.
          for id in "''${placed[@]}"; do niri msg action focus-window --id "$id"; done
          if [ -n "$home_id" ]; then
            niri msg action focus-window --id "$home_id"
          else
            niri msg action focus-monitor "$home"
          fi
          ;;
        umbriel)
          for i in "''${!outputs[@]}"; do
            id=$(umbriel windows --json | jq -r --arg a "$app_id" --arg t "screensaver $i" \
              'first(.[] | select(.app_id == $a and .title == $t) | .id) // empty')
            [ -n "$id" ] || continue
            ws_idx=$(umbriel workspaces --json | jq -r --arg o "''${outputs[$i]}" \
              'first(.[] | select(.output == $o and .active) | .index) // 1')
            umbriel msg window-focus "$id"
            umbriel msg window-move-to-workspace --index "$ws_idx" --output "''${outputs[$i]}"
            placed+=("$id")
            [ "''${outputs[$i]}" != "$home" ] || home_id=$id
          done
          if [ -n "$home_id" ]; then
            umbriel msg window-focus "$home_id"
          fi
          ;;
      esac

      echo "''${#windows[@]}" > "$dir/count"
    '';
  };
in
{
  my.screensaverAppId = screensaverAppId;
  my.scripts = {
    inherit screensaver screensaverRun screensaverDismiss;
  };
}
