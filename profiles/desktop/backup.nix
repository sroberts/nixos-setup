# Backups — Time Machine-style, to an attached USB drive labelled `timemachine`.
#
# Shape: plug the drive in and it backs itself up; unplug and nothing
# complains. restic gives versioned, deduplicated, encrypted snapshots, and
# `restic mount` exposes every snapshot as a browsable directory tree — the
# "go back in time" part of the Time Machine experience.
#
# The drive is found by FILESYSTEM LABEL, not device path, so any port or
# enclosure works. Prepare a drive once with (destroys everything on it):
#   sudo mkfs.ext4 -L timemachine /dev/sdX1
#
# The repo itself is encrypted by restic, so a lost or stolen drive leaks
# nothing without the password — which is why the drive's own filesystem
# doesn't need LUKS on top.
{
  config,
  pkgs,
  ...
}:
let
  # Shared excludes between the hourly USB `timemachine` backup and the daily
  # Tailscale SFTP backup to `sjr-outpost`. Measured 2026-09-05: $HOME was 31G,
  # of which ~26G is re-fetchable; what's left (~5G) is irreplaceable
  # (Documents, source, keys, ~/.claude, this flake).
  resticExcludes = [
    # Model weights — large and re-downloadable (keep .lmstudio in case old weights remain on disk).
    "/home/sroberts/.lmstudio"
    "/home/sroberts/.ollama"
    # Caches and FUSE mounts (GVFS is user-owned FUSE that root cannot lstat,
    # which otherwise makes restic exit 3 on every hourly snapshot).
    "/home/sroberts/.cache"
    "/home/sroberts/.gvfs"
    "/home/sroberts/.npm"
    "/home/sroberts/.local/share/Trash"
    "/home/sroberts/.zoom"
    # Chat/browser app state: big, and all of it re-syncs on next sign-in.
    # Signal in particular is re-linked from the phone, not restored.
    "/home/sroberts/.config/Signal"
    "/home/sroberts/.config/chromium"
    "/home/sroberts/.config/Slack"
    "/home/sroberts/.config/discord"
    "/home/sroberts/Downloads"
    # Build artefacts / dependency trees — rebuildable from the source
    # that IS backed up, and by far the worst churn-to-value ratio.
    "**/node_modules"
    "**/.venv"
    "**/__pycache__"
    "**/target"
    "**/.direnv"
    "*.pyc"
  ];
in
{
  # noauto: don't try at boot, since the drive usually isn't there. nofail:
  # never block boot on it. The udev rule below is what actually mounts it,
  # on plug-in.
  fileSystems."/mnt/backup" = {
    device = "/dev/disk/by-label/timemachine";
    fsType = "ext4";
    options = [
      "nofail"
      "noauto"
    ];
  };

  # Plugging the drive in starts the mount unit. systemd translates
  # /mnt/backup into the unit name mnt-backup.mount.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="block", ENV{ID_FS_LABEL}=="timemachine", TAG+="systemd", ENV{SYSTEMD_WANTS}+="mnt-backup.mount"
  '';

  services.restic.backups.home = {
    repository = "/mnt/backup/restic/${config.networking.hostName}";
    passwordFile = "/etc/restic/home-password";
    # Create the repo on first run so there's no manual `restic init` step.
    initialize = true;
    paths = [ "/home/sroberts" ];
    exclude = resticExcludes;

    # Hourly while the drive is attached. Persistent=true means a missed
    # window (laptop asleep, drive unplugged) runs once on the next mount
    # rather than being skipped silently.
    timerConfig = {
      OnCalendar = "hourly";
      Persistent = true;
    };

    # Time Machine-ish thinning: dense recent history, sparse older.
    pruneOpts = [
      "--keep-hourly 24"
      "--keep-daily 14"
      "--keep-weekly 8"
      "--keep-monthly 12"
    ];
  };

  systemd.services.restic-backups-home = {
    # Skip silently when the drive isn't attached. A Condition makes the unit
    # report "condition failed" and exit 0 — unlike RequiresMountsFor, which
    # would mark it failed and generate an alert every hour the drive is out.
    unitConfig.ConditionPathIsMountPoint = "/mnt/backup";
    # Back up as soon as the drive appears, not just on the hourly tick.
    wantedBy = [ "mnt-backup.mount" ];
  };

  # Daily automated 3-2-1 backup over Tailscale to sjr-outpost (SFTP).
  # Uses the same encryption password (/etc/restic/home-password) and a
  # dedicated root-only passphrase-less SSH key at /etc/restic/outpost-ed25519
  # (outside Nix — see backup.md). Inert until that key exists, and skips
  # cleanly whenever sjr-outpost is offline.
  services.restic.backups.outpost = {
    repository = "sftp:sroberts@sjr-outpost:/home/sroberts/backups/restic/${config.networking.hostName}";
    passwordFile = "/etc/restic/home-password";
    initialize = true;
    paths = [ "/home/sroberts" ];
    exclude = resticExcludes;
    extraOptions = [
      "sftp.command='${pkgs.openssh}/bin/ssh sroberts@sjr-outpost -i /etc/restic/outpost-ed25519 -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new -s sftp'"
    ];
    backupPrepareCommand = ''
      ${pkgs.openssh}/bin/ssh sroberts@sjr-outpost \
        -i /etc/restic/outpost-ed25519 \
        -o BatchMode=yes \
        -o ConnectTimeout=10 \
        -o StrictHostKeyChecking=accept-new \
        'mkdir -p /home/sroberts/backups/restic'
    '';
    timerConfig = {
      OnCalendar = "daily";
      RandomizedDelaySec = "1h";
      Persistent = true;
    };
    pruneOpts = [
      "--keep-daily 14"
      "--keep-weekly 8"
      "--keep-monthly 6"
    ];
  };

  systemd.services.restic-backups-outpost = {
    unitConfig.ConditionPathExists = "/etc/restic/outpost-ed25519";
    # Exit 1 (not ssh's 255) when sjr-outpost is unreachable so systemd records
    # a clean condition-skip instead of a unit failure.
    serviceConfig.ExecCondition = pkgs.writeShellScript "check-outpost-backup-reachable" ''
      if ${pkgs.openssh}/bin/ssh sroberts@sjr-outpost \
        -i /etc/restic/outpost-ed25519 \
        -o BatchMode=yes \
        -o ConnectTimeout=5 \
        -o StrictHostKeyChecking=accept-new \
        true 2>/dev/null; then
        exit 0
      fi
      exit 1
    '';
  };

  # The backup service brings its own restic; this is for driving the repo by
  # hand — `restic snapshots`, and `restic mount` to browse snapshots as
  # directories. Both need `--repo /mnt/backup/restic/<host>` and the password
  # file.
  environment.systemPackages = [ pkgs.restic ];
}
