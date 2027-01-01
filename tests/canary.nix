# NixOS VM test for modules/canary.nix (#221).
#
# Verifies both:
#   1. Unseeded/inert boot (ConditionPathExists skips units cleanly, tmpfiles
#      creates root-only /etc/canary, PAM rules are wired, canary-status passes).
#   2. Seeded operation using a synthetic local manifest (no real tokens or
#      network): canary-deploy materializes real 0600 files as sroberts:users,
#      canary-audit-rules registers the auditctl watch, canary-watch reaches
#      active under full systemd sandboxing, and canary-status reports them.
{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "canary";

  nodes.machine = {
    imports = [ ../modules/canary.nix ];

    users.users.sroberts = {
      isNormalUser = true;
      group = "users";
      createHome = true;
    };

    services.openssh.enable = true;

    services.canary = {
      enable = true;
      watchSsh = true;
      watchPrivilegeEscalation = true;
      watchHoneyfiles = true;
    };
  };

  testScript = ''
    import json

    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("auditd.service")

    # 1. Inert/unseeded checks: root-only directories exist, units skipped cleanly.
    assert machine.succeed("stat -c '%a %U:%G' /etc/canary").strip() == "700 root:root"
    assert machine.succeed("stat -c '%a %U:%G' /etc/canary/payloads").strip() == "700 root:root"

    for unit in ("canary-deploy.service", "canary-audit-rules.service", "canary-watch.service"):
      result = machine.succeed(f"systemctl show -p Result --value {unit}").strip()
      assert result == "success", f"expected {unit} Result=success, got {result!r}"

    # PAM session hooks installed for sshd, sudo, and su.
    for pam_svc in ("sshd", "sudo", "su"):
      machine.succeed(f"grep -q canary-pam-hook /etc/pam.d/{pam_svc}")

    status_inert = machine.succeed("canary-status")
    assert "hooks.env: not seeded" in status_inert, status_inert
    assert "manifest.json: not seeded" in status_inert, status_inert

    # 2. Seed a synthetic local manifest (no real tokens, no outbound network).
    machine.succeed(
      "printf 'AUDIT_TOKEN_URL=\"http://127.0.0.1:9/noop\"\n' > /etc/canary/hooks.env && chmod 0600 /etc/canary/hooks.env"
    )
    machine.succeed("printf 'synthetic-decoy-payload\n' > /etc/canary/payloads/decoy.txt")
    machine.succeed("chmod 0600 /etc/canary/payloads/decoy.txt")

    manifest = {
      "version": 1,
      "files": [
        {
          "tag": "testdecoy",
          "tokenType": "Text",
          "source": "/etc/canary/payloads/decoy.txt",
          "target": "/home/sroberts/.cache/test-decoy.txt",
          "auditKey": "fs_deadbeef",
          "watch": True,
        }
      ],
      "env": {
        "target": "/home/sroberts/.config/environment.d/90-storage-test.conf",
        "vars": {
          "BACKUP_TEST_KEY": "AKIAIOSFODNN7EXAMPLE"
        },
      },
    }
    machine.succeed(
      f"cat <<'EOF' > /etc/canary/manifest.json\n{json.dumps(manifest, indent=2)}\nEOF\nchmod 0600 /etc/canary/manifest.json"
    )

    machine.succeed("systemctl start canary-deploy.service")
    machine.succeed("systemctl start canary-audit-rules.service")
    machine.succeed("systemctl start canary-watch.service")
    machine.wait_for_unit("canary-watch.service")

    # Honeyfile and env drop-in must be real 0600 files owned by sroberts:users (never symlinks).
    decoy = "/home/sroberts/.cache/test-decoy.txt"
    env_file = "/home/sroberts/.config/environment.d/90-storage-test.conf"
    machine.succeed(f"test -f {decoy} && test ! -L {decoy}")
    assert machine.succeed(f"stat -c '%a %U:%G' {decoy}").strip() == "600 sroberts:users"
    assert machine.succeed(f"cat {decoy}").strip() == "synthetic-decoy-payload"

    machine.succeed(f"test -f {env_file} && test ! -L {env_file}")
    assert machine.succeed(f"stat -c '%a %U:%G' {env_file}").strip() == "600 sroberts:users"
    machine.succeed(f"grep -q 'BACKUP_TEST_KEY=AKIAIOSFODNN7EXAMPLE' {env_file}")

    # auditctl watch is loaded and canary-status reports everything healthy.
    machine.succeed("auditctl -l | grep -Fq -- '-k fs_deadbeef'")
    status_seeded = machine.succeed("canary-status")
    assert "ok (600 sroberts:users)" in status_seeded, status_seeded
    assert "Active auditctl watches matching manifest: 1" in status_seeded, status_seeded
    assert "canary-watch.service         active" in status_seeded, status_seeded
  '';
}
