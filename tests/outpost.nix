# NixOS VM test for modules/outpost.nix (#221).
#
# Verifies that:
#   - `outpost` is installed on PATH and its home directory is created 0700
#     owned by the configured user.
#   - `outpost.service` starts cleanly and reaches `active`, exposing its
#     Unix control socket (`outpost.sock`) so `outpost list` succeeds.
#   - `outpost-backup.timer` is active and `outpost-backup.service` runs and
#     succeeds.
{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "outpost";

  nodes.machine = {
    imports = [ ../modules/outpost.nix ];

    users.users.sroberts = {
      isNormalUser = true;
      group = "users";
      createHome = true;
    };

    services.outpost = {
      enable = true;
      backup.enable = true;
    };
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("outpost.service")
    machine.wait_for_unit("outpost-backup.timer")

    # Home directory permissions and CLI on PATH.
    assert machine.succeed("stat -c '%a %U:%G' /home/sroberts/.outpost").strip() == "700 sroberts:users"
    machine.succeed("command -v outpost")

    # Wait for the daemon to open its control socket and answer CLI queries.
    machine.wait_until_succeeds("test -S /home/sroberts/.outpost/outpost.sock", timeout=30)
    machine.succeed("su - sroberts -c 'outpost --home /home/sroberts/.outpost list'")

    # Verify the oneshot backup service runs cleanly against the running daemon.
    machine.succeed("systemctl start outpost-backup.service")
    result = machine.succeed("systemctl show -p Result --value outpost-backup.service").strip()
    assert result == "success", f"expected outpost-backup Result=success, got {result!r}"
  '';
}
