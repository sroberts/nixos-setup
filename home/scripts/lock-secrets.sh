# shellcheck shell=bash
# Scrub cached session secrets before suspend/hibernate (#291) or on demand:
#   lock-secrets        — clear cached SSH agent keys + active Wayland clipboard
#                         (called automatically by swayidle before-sleep)
#   lock-secrets --all  — also lock the GNOME login keyring (manual travel mode;
#                         kept off automatic sleep because fingerprint unlock
#                         does not re-unlock pam_gnome_keyring on wake)

lock_keyring=0
case "${1:-}" in
  "") ;;
  --all) lock_keyring=1 ;;
  -h | --help)
    echo "usage: lock-secrets [--all]"
    exit 0
    ;;
  *)
    echo "usage: lock-secrets [--all]" >&2
    exit 2
    ;;
esac

runtime_dir=${XDG_RUNTIME_DIR:-/run/user/$UID}

# Clear cached SSH keys (gcr-ssh-agent / ssh-agent). swayidle runs under
# app.slice with a minimal environment, so fall back to gcr's socket path.
auth_sock=${SSH_AUTH_SOCK:-$runtime_dir/gcr/ssh}
if [ -S "$auth_sock" ]; then
  SSH_AUTH_SOCK="$auth_sock" ssh-add -D >/dev/null 2>&1 || true
fi

# Clear the active Wayland clipboard selection so copied tokens don't survive sleep.
if [ -n "${WAYLAND_DISPLAY:-}" ]; then
  wl-copy --clear >/dev/null 2>&1 || true
fi

if [ "$lock_keyring" -eq 1 ]; then
  secret-tool lock --collection=login >/dev/null 2>&1 || true
  secret-tool lock >/dev/null 2>&1 || true
  noctalia msg notification-show "Security" "Cleared SSH keys, clipboard, and locked login keyring" >/dev/null 2>&1 || true
fi
