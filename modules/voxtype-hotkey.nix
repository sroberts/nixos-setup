# Isolated push-to-talk hotkey relay for voxtype.
#
# Why this exists (#227):
#   voxtype's built-in evdev listener requires the interactive user to belong
#   to the `input` group, which grants EVERY process running as that user
#   (including AI coding agents and third-party apps) raw keystroke read access
#   across every `/dev/input/event*` device.
#
# Architecture:
#   - `voxtype-hotkey.service` runs as a tightly sandboxed dynamic system user
#     with `SupplementaryGroups = [ "input" ]` and `DevicePolicy = "closed"` +
#     `DeviceAllow = [ "char-input r" ]`.
#   - It watches keyboards supporting the configured keycode (default:
#     KEY_RIGHTCTRL = 97), discards every other event in-process, and
#     broadcasts ONLY `"start\n"` (press) / `"stop\n"` (release) lines over
#     `/run/voxtype-hotkey/events.sock` (0660, group `cfg.clientGroup`).
#   - In the user session, `voxtype-hotkey-bridge.service` (home/ai.nix) reads
#     those two events and invokes `voxtype record start` / `voxtype record stop`,
#     while `voxtype` itself runs with `hotkey.enabled = false` and `sroberts`
#     has no `input` group membership at all.
#   - Hotplug-safe: rescans `/dev/input/event*` every 2s so external USB and
#     Bluetooth keyboards work automatically with zero per-device udev rules.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.voxtype-hotkey;

  voxtypeHotkeyDaemon =
    pkgs.writers.writePython3Bin "voxtype-hotkey-daemon"
      {
        flakeIgnore = [ "E501" ];
      }
      ''
        import errno
        import fcntl
        import glob
        import os
        import select
        import signal
        import socket
        import struct
        import sys
        import time

        # linux/input-event-codes.h
        EV_KEY = 1
        EVIOCGBIT_KEY = (2 << 30) | (96 << 16) | (ord("E") << 8) | (0x20 + EV_KEY)
        INPUT_EVENT = struct.Struct("llHHi")

        KEY_CODE = int(os.environ.get("VOXTYPE_HOTKEY_CODE", "97"))
        SOCK_PATH = os.environ.get("VOXTYPE_HOTKEY_SOCK", "/run/voxtype-hotkey/events.sock")
        RESCAN_SECS = 2.0


        def has_key(fd: int, key_code: int) -> bool:
            buf = bytearray(96)
            fcntl.ioctl(fd, EVIOCGBIT_KEY, buf)
            byte_idx = key_code // 8
            bit_mask = 1 << (key_code % 8)
            return byte_idx < len(buf) and bool(buf[byte_idx] & bit_mask)


        def main() -> int:
            running = True

            def handle_signal(_signum, _frame):
                nonlocal running
                running = False

            signal.signal(signal.SIGTERM, handle_signal)
            signal.signal(signal.SIGINT, handle_signal)

            sock_dir = os.path.dirname(SOCK_PATH)
            if sock_dir:
                os.makedirs(sock_dir, mode=0o755, exist_ok=True)
            try:
                os.unlink(SOCK_PATH)
            except FileNotFoundError:
                pass

            server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            server.setblocking(False)
            server.bind(SOCK_PATH)
            os.chmod(SOCK_PATH, 0o660)
            server.listen(8)

            # path -> fd, fd -> path, fd -> currently pressed on that device
            path_to_fd: dict[str, int] = {}
            fd_to_path: dict[int, str] = {}
            held_by_fd: dict[int, bool] = {}
            clients: list[socket.socket] = []

            def broadcast(msg: bytes) -> None:
                dead = []
                for client in clients:
                    try:
                        client.sendall(msg)
                    except OSError:
                        dead.append(client)
                for client in dead:
                    try:
                        client.close()
                    except OSError:
                        pass
                    if client in clients:
                        clients.remove(client)

            def close_dev(fd: int) -> None:
                was_held_any = any(held_by_fd.values())
                path = fd_to_path.pop(fd, None)
                if path is not None:
                    path_to_fd.pop(path, None)
                held_by_fd.pop(fd, None)
                try:
                    os.close(fd)
                except OSError:
                    pass
                if was_held_any and not any(held_by_fd.values()):
                    broadcast(b"stop\n")

            def scan_devices() -> None:
                for path in sorted(glob.glob("/dev/input/event*")):
                    if path in path_to_fd:
                        continue
                    try:
                        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
                    except OSError:
                        continue
                    try:
                        if has_key(fd, KEY_CODE):
                            path_to_fd[path] = fd
                            fd_to_path[fd] = path
                            held_by_fd[fd] = False
                        else:
                            os.close(fd)
                    except OSError:
                        try:
                            os.close(fd)
                        except OSError:
                            pass

            scan_devices()
            last_scan = time.monotonic()

            try:
                while running:
                    now = time.monotonic()
                    if now - last_scan >= RESCAN_SECS:
                        scan_devices()
                        last_scan = now

                    rlist = [server] + list(fd_to_path.keys()) + clients
                    try:
                        readable, _, _ = select.select(rlist, [], [], 0.5)
                    except InterruptedError:
                        continue

                    for item in readable:
                        if item is server:
                            try:
                                conn, _ = server.accept()
                                conn.setblocking(False)
                                clients.append(conn)
                            except OSError:
                                pass
                        elif isinstance(item, socket.socket):
                            # Clients never send data; readability means EOF/disconnect.
                            try:
                                data = item.recv(64)
                            except OSError:
                                data = b""
                            if not data:
                                try:
                                    item.close()
                                except OSError:
                                    pass
                                if item in clients:
                                    clients.remove(item)
                        else:
                            fd = item
                            while True:
                                try:
                                    chunk = os.read(fd, INPUT_EVENT.size * 16)
                                except OSError as exc:
                                    if exc.errno in (errno.EAGAIN, errno.EWOULDBLOCK):
                                        break
                                    close_dev(fd)
                                    break
                                if not chunk:
                                    close_dev(fd)
                                    break
                                offset = 0
                                while offset + INPUT_EVENT.size <= len(chunk):
                                    _sec, _usec, ev_type, ev_code, ev_val = INPUT_EVENT.unpack_from(
                                        chunk, offset
                                    )
                                    offset += INPUT_EVENT.size
                                    if ev_type != EV_KEY or ev_code != KEY_CODE:
                                        continue
                                    if ev_val not in (0, 1):
                                        continue
                                    was_held_any = any(held_by_fd.values())
                                    held_by_fd[fd] = ev_val == 1
                                    is_held_any = any(held_by_fd.values())
                                    if not was_held_any and is_held_any:
                                        broadcast(b"start\n")
                                    elif was_held_any and not is_held_any:
                                        broadcast(b"stop\n")
            finally:
                for fd in list(fd_to_path.keys()):
                    close_dev(fd)
                for client in clients:
                    try:
                        client.close()
                    except OSError:
                        pass
                try:
                    server.close()
                except OSError:
                    pass
                try:
                    os.unlink(SOCK_PATH)
                except OSError:
                    pass
            return 0


        if __name__ == "__main__":
            sys.exit(main())
      '';
in
{
  options.services.voxtype-hotkey = {
    enable = lib.mkEnableOption "isolated evdev hotkey relay for voxtype (avoids input group on user account)";

    keyCode = lib.mkOption {
      type = lib.types.int;
      default = 97; # KEY_RIGHTCTRL in linux/input-event-codes.h
      description = "Linux evdev key code to relay (default: 97 / KEY_RIGHTCTRL).";
    };

    clientGroup = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = "Group allowed to connect to /run/voxtype-hotkey/events.sock.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.voxtype-hotkey = {
      description = "Isolated evdev push-to-talk hotkey relay for voxtype";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-udevd.service" ];
      environment = {
        VOXTYPE_HOTKEY_CODE = toString cfg.keyCode;
        VOXTYPE_HOTKEY_SOCK = "/run/voxtype-hotkey/events.sock";
      };
      serviceConfig = {
        Type = "simple";
        DynamicUser = true;
        Group = cfg.clientGroup;
        SupplementaryGroups = [ "input" ];
        RuntimeDirectory = "voxtype-hotkey";
        RuntimeDirectoryMode = "0755";
        ExecStart = lib.getExe voxtypeHotkeyDaemon;
        Restart = "always";
        RestartSec = 2;
        SyslogIdentifier = "voxtype-hotkey";
        # Tight sandboxing: read-only access to char-input devices only, no
        # network, no home access, no capabilities, no /dev/uinput write.
        DevicePolicy = "closed";
        DeviceAllow = [ "char-input r" ];
        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        PrivateNetwork = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        LockPersonality = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        RestrictAddressFamilies = [ "AF_UNIX" ];
      };
    };
  };
}
