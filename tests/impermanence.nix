# NixOS VM test for modules/impermanence.nix and disko/*.nix schemas (#211).
#
# Verifies that:
#   1. Both reusable disko templates (`disko/desktop-luks-btrfs.nix` and
#      `disko/server-btrfs.nix`) evaluate cleanly against `inputs.disko`.
#   2. A booted NixOS VM with `fleet.impermanence.enable = true` binds the
#      shared persist allowlist (`/etc/canary`, `/var/lib/tailscale`,
#      `extraDirectories`) cleanly to `/persist`.
{ pkgs, inputs }:
let
  evalDisko =
    diskoModule:
    inputs.nixpkgs.lib.nixosSystem {
      system = pkgs.stdenv.hostPlatform.system;
      specialArgs = { inherit inputs; };
      modules = [
        inputs.disko.nixosModules.disko
        diskoModule
        {
          system.stateVersion = "26.05";
          boot.loader.systemd-boot.enable = true;
        }
      ];
    };

  desktopDiskoOk =
    (evalDisko ../disko/desktop-luks-btrfs.nix).config.disko.devices.disk.main.device == "/dev/nvme0n1";
  serverDiskoOk =
    (evalDisko ../disko/server-btrfs.nix).config.disko.devices.disk.main.device == "/dev/sda";
in
assert desktopDiskoOk;
assert serverDiskoOk;
pkgs.testers.runNixOSTest {
  name = "impermanence";

  node.specialArgs = { inherit inputs; };

  nodes.machine = {
    imports = [ ../modules/impermanence.nix ];

    # Backing `/persist` mount for the VM test (rollback is disabled here since
    # the NixOS VM runner uses a non-Btrfs test root).
    fileSystems."/persist" = {
      device = "tmpfs";
      fsType = "tmpfs";
      neededForBoot = true;
    };

    fleet.impermanence = {
      enable = true;
      rollback.enable = false;
      extraDirectories = [ "/var/lib/custom-test-state" ];
    };
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")

    # Verify shared persist directories and extraDirectories bind-mount into /persist.
    machine.succeed("printf 'hello-canary\n' > /etc/canary/smoke.txt")
    assert machine.succeed("cat /persist/etc/canary/smoke.txt").strip() == "hello-canary"

    machine.succeed("printf 'ts-state\n' > /var/lib/tailscale/smoke.txt")
    assert machine.succeed("cat /persist/var/lib/tailscale/smoke.txt").strip() == "ts-state"

    machine.succeed("printf 'custom-state\n' > /var/lib/custom-test-state/smoke.txt")
    assert machine.succeed("cat /persist/var/lib/custom-test-state/smoke.txt").strip() == "custom-state"

    # Verify /etc/canary and /etc/restic keep restrictive 0700 permissions.
    assert machine.succeed("stat -c '%a' /persist/etc/canary").strip() == "700"
    assert machine.succeed("stat -c '%a' /persist/etc/restic").strip() == "700"
  '';
}
