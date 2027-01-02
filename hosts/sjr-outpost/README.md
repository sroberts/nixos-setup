# sjr-outpost — Raspberry Pi 4 Outpost Server

Headless Raspberry Pi 4 (`aarch64-linux`) running [Outpost](https://github.com/sroberts/outpost)
as a declarative systemd service (`outpost.service`), with scheduled daily
service backups (`outpost-backup.timer`), Tailscale, key-only SSH, and a
lightweight CLI shell (`profiles/server.nix` + `profiles/home-server.nix`).

## 1. Flash a base NixOS image (headless)

Use the NixOS **aarch64 SD-card image**
(`nixos-image-sd-card-...-aarch64-linux.img.zst`) from
[hydra.nixos.org](https://hydra.nixos.org/job/nixos/release-26.05/nixos.sd_image.aarch64-linux)
(the build page lists its SHA-256). **Not** the `nixos-minimal-...-aarch64-linux.iso`:
that installer ISO is UEFI-only and the Pi 4 does not boot it without extra
firmware, and it lacks the `NIXOS_SD` label this host's config expects.

On `sjr-fw13`, with the card at `/dev/sdX` (check with `lsblk`; this erases it):

```bash
zstd -dc nixos-image-sd-card-*-aarch64-linux.img.zst \
  | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
sudo blockdev --rereadpt /dev/sdX   # partprobe is not installed
```

Then preload SSH keys for a headless first boot. The image runs sshd by default
and permits root login by key, so a key in root's `authorized_keys` is all it
needs:

```bash
sudo mount /dev/disk/by-label/NIXOS_SD /mnt
sudo install -d -m 700 /mnt/root/.ssh
curl -fsSL https://raw.githubusercontent.com/sroberts/sshpubkeys/refs/heads/main/pubkeys.txt \
  | grep -vE '^\s*(#|$)' | sudo tee /mnt/root/.ssh/authorized_keys >/dev/null
sudo chmod 600 /mnt/root/.ssh/authorized_keys
sudo umount /mnt
```

> [!NOTE]
> The official SD image labels its root partition `NIXOS_SD`, which matches
> `hardware-configuration.nix` here for both SD cards and USB SSDs. If you
> re-partition or change labels, run `nixos-generate-config --show-hardware-config`
> on the Pi and update `hosts/sjr-outpost/hardware-configuration.nix`.

## 2. First boot & apply this flake

Boot the Pi 4 on Ethernet (Wi-Fi needs keyboard + HDMI and `nmtui`). Find its
IP on the router and SSH in as root (`ssh root@<ip>`), then:

```bash
# Clone straight to sroberts's home so the checkout never needs moving
mkdir -p /home/sroberts
nix-shell -p git --run 'git clone https://github.com/sroberts/quartermaster.git /home/sroberts/quartermaster'
rm -rf /etc/nixos && ln -s /home/sroberts/quartermaster /etc/nixos

# Switch to sjr-outpost (uses binary-cached mainline 6.18 LTS kernel — no kernel compile)
nixos-rebuild switch --flake /home/sroberts/quartermaster#sjr-outpost
```

> [!IMPORTANT]
> The switch applies `profiles/base.nix`'s SSH policy: **root login is
> disabled** and only the keys in `users.users.sroberts.openssh.authorizedKeys`
> can log in. Finish these steps in the same root session before you
> disconnect, because root cannot SSH back in:

1. Set a sudo password for `sroberts` (wheel needs one) and hand over the home:
   ```bash
   passwd sroberts
   chown -R sroberts:users /home/sroberts
   ```
2. From `sjr-fw13`, check you can get back in: `ssh sroberts@sjr-outpost.local`.
3. Reboot once so the Pi boots on the new generation + kernel cleanly:
   ```bash
   sudo reboot
   ```

## 3. Join Tailscale & configure Outpost

Once back over SSH (`ssh sroberts@sjr-outpost.local`):

```bash
# Join the host itself to your tailnet
sudo tailscale up

# Check that Outpost is running
systemctl status outpost
journalctl -u outpost -f
```

Configure Outpost (lives under `~/.outpost`, outside Nix by design so secrets,
databases, and `outpost add` / `outpost update` work naturally):

```bash
# Initialize starter config (~/.outpost/config.toml, mode 0600)
outpost config --init

# Enable per-service Tailscale identities (and optionally save an auth key)
outpost config --tailscale on
outpost config --authkey

# Authenticate gh if you will install private repos via `outpost add`
gh auth login

# Edit ~/.outpost/config.toml to enable [gateway] (public_url + tailscale_name = "outpost")
# then restart the daemon through its NixOS systemd unit:
outpost daemon restart

# Create the first admin user (or use the one-time setup link in `journalctl -u outpost`)
outpost user add scott --admin

# Add your Outpost apps
outpost add sroberts/yarr
outpost add sroberts/sous
```

## Updating & push-deploying from `sjr-fw13`

* **Apps managed by Outpost** (`~/.outpost/bin/`): update via `outpost update --all`
  or from the Outpost portal's `/updates` page.
* **Outpost itself & NixOS**: Outpost's binary is pinned in
  [modules/outpost.nix](../../modules/outpost.nix) (`outpost update --self`
  intentionally refuses to overwrite `/nix/store`).
* **Recommended — push-deploy from `sjr-fw13` (`#180`):** `sjr-fw13` enables
  `boot.binfmt.emulatedSystems = [ "aarch64-linux" ]` and `sjr-outpost` trusts
  `@wheel` in `nix.settings.trusted-users`, so builds run on the laptop instead
  of wearing the Pi's SD card.

  With **`deploy-rs`** (automatic `magicRollback` if SSH/Tailscale drops after
  activation):
  ```bash
  # Over Tailscale MagicDNS (or pass `--hostname sjr-outpost.local` on LAN)
  deploy .#sjr-outpost
  ```

  Or with **`nh`** (shows `nom` progress + `nvd` package diff before switching):
  ```bash
  nh os switch -H sjr-outpost --target-host sroberts@sjr-outpost
  ```

  *(First-time note: `sjr-outpost` must already have `trusted-users = [ "root" "@wheel" ]`
  activated once locally via `nh os switch` on the Pi before accepting unsigned
  locally-built closures pushed from `sjr-fw13`.)*

### Optional personal binary cache (`follows = "nixpkgs"`)

Because `flake.nix` keeps `inputs.nixpkgs.follows = "nixpkgs"` on `niri`,
`umbriel`, and `luciole` for glibc/mesa lockstep, those packages build from
source whenever `nixpkgs` moves. If you later want to share those builds across
machines/rebuilds without dropping `follows`, two clean options fit this fleet:

- **Self-hosted [Attic](https://github.com/zhaofengli/attic)** running on
  `sjr-outpost` (or a small VPS) over Tailscale (`extra-substituters` in
  `profiles/base.nix`, pushed from `sjr-fw13` via `attic push`). Zero external
  account limits; watch SD-card space on the Pi (best paired with a USB SSD).
- **Personal [Cachix](https://www.cachix.org/) cache** pushed from `sjr-fw13`
  (or CI) via `cachix push`, keeping the Pi disk untouched.

## Optional hardening

Once Tailscale is up and verified, if you want SSH restricted to `tailscale0`
only (matching `sjr-fw13`), add `services.openssh.openFirewall = false;` to
`hosts/sjr-outpost/default.nix` and rebuild.
