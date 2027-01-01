# Declarative Disks, Impermanence & `nixos-anywhere` Provisioning

Opt-in runbook for provisioning new hosts (or migrating existing hosts after a
full backup) using [`disko`](https://github.com/nix-community/disko),
[`impermanence`](https://github.com/nix-community/impermanence), and
[`nixos-anywhere`](https://github.com/nix-community/nixos-anywhere) (`#211`).

> [!WARNING]
> **Existing hosts (`sjr-fw13`, `sjr-outpost`) are NOT modified automatically.**
> Switching an existing ext4 host to `disko` reformats its disk. Back up first
> (`backup.md` for `sjr-fw13`, `outpost backup` for `sjr-outpost`) and verify
> the backup is readable before re-provisioning.

## Building blocks in this repo

| Path | Purpose |
|---|---|
| [`disko/desktop-luks-btrfs.nix`](disko/desktop-luks-btrfs.nix) | GPT ESP (`/boot`, `fmask/dmask=0077`) + LUKS2 (`cryptroot`) + Btrfs subvolumes `@root`, `@root-blank`, `@nix`, `@persist`, `@home`, `@swap` (hibernation swapfile). |
| [`disko/server-btrfs.nix`](disko/server-btrfs.nix) | GPT ESP (`/boot`) + Btrfs subvolumes `@root`, `@root-blank`, `@nix`, `@persist`, `@home` for headless servers. |
| [`modules/impermanence.nix`](modules/impermanence.nix) | Opt-in (`fleet.impermanence.enable = true`): initrd Btrfs rollback (`@root` → `@old_roots/<timestamp>`, 30-day retention, snapshot from `@root-blank`) + generous shared `/persist` allowlist. |

`/home` stays on its own persistent `@home` subvolume by default so user data,
dotfiles, and repos survive reboots out of the box. You can later tighten to an
ephemeral `/home` with an allowlist once the system persist list is proven.

## 1. Define the new host in `hosts/<hostname>/default.nix`

Example desktop/laptop host:

```nix
{ inputs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    inputs.disko.nixosModules.disko
    ../../disko/desktop-luks-btrfs.nix
    ../../modules/impermanence.nix
    ../../profiles/desktop.nix
    inputs.nixos-hardware.nixosModules.framework-amd-ai-300-series
  ];

  networking.hostName = "my-laptop";

  fleet.disko = {
    device = "/dev/disk/by-id/nvme-...";
    swapSize = "96G"; # >= RAM for hibernation
  };

  fleet.impermanence = {
    enable = true;
    rollback.device = "/dev/mapper/cryptroot";
    # Add host-specific state here:
    extraDirectories = [ ];
    extraFiles = [ ];
  };
}
```

For a headless server using `disko/server-btrfs.nix`, set
`fleet.impermanence.rollback.device = "/dev/disk/by-partlabel/disk-main-root";`.

Remember to `git add hosts/<hostname>/` so Nix flakes can evaluate it.

## 2. Pre-generate host SSH / secret keys (for sops / agenix)

If the host decrypts secrets via `sops-nix` or `agenix`, generate its SSH host
key before provisioning, add its public key to your secrets recipients, and
stage the private key into `/persist/etc/ssh/` via `--extra-files`:

```bash
extra=$(mktemp -d)
install -d -m 755 "$extra/persist/etc/ssh"
ssh-keygen -t ed25519 -N "" -f "$extra/persist/etc/ssh/ssh_host_ed25519_key"
chmod 600 "$extra/persist/etc/ssh/ssh_host_ed25519_key"
# Add "$extra/persist/etc/ssh/ssh_host_ed25519_key.pub" to .sops.yaml / agenix recipients
```

## 3. Provision remotely from `sjr-fw13` with `nixos-anywhere`

Boot the target machine from a NixOS minimal ISO, set a temporary root password
(or add your SSH key to `/root/.ssh/authorized_keys`), then run from `sjr-fw13`:

```bash
nix run github:nix-community/nixos-anywhere -- \
  --flake .#<hostname> \
  --extra-files "$extra" \
  --generate-hardware-config nixos-generate-config ./hosts/<hostname>/hardware-configuration.nix \
  root@<target-ip>
```

For LUKS2 hosts (`disko/desktop-luks-btrfs.nix`), `nixos-anywhere` will prompt
interactively for the disk encryption passphrase (or pass
`--disk-encryption-keys /tmp/secret.key <local-keyfile>`).

## 4. Auditing ephemeral `/` before pruning

Because `modules/impermanence.nix` keeps previous roots under `@old_roots/` for
30 days, nothing is lost immediately if a service writes outside `/persist`.
To inspect what was written to `/` during the current boot:

```bash
sudo mount -o subvol=/ /dev/mapper/cryptroot /mnt
sudo btrfs subvolume diff /mnt/@root-blank /mnt/@root
sudo umount /mnt
```

Add anything worth keeping to `fleet.impermanence.extraDirectories` /
`extraFiles` (or `modules/impermanence.nix` if shared across hosts).
