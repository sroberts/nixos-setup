# Launch LocalSend with on-demand firewall access: opens TCP/UDP 53317 via
# `localsend-firewall.service` (nftables `@temp-ports`, Polkit-authorized for
# the active local session) while LocalSend is running and closes it on exit.
cleanup() {
  # If a second invocation handed off to an already-running LocalSend
  # instance and exited immediately, keep the port open until the last
  # localsend_app process closes.
  if ! pgrep -u "$UID" -x localsend_app >/dev/null 2>&1; then
    systemctl stop localsend-firewall.service >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT INT TERM

systemctl start localsend-firewall.service
localsend_app "$@"
