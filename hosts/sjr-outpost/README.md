# sjr-outpost — Raspberry Pi 4 Outpost Server

Headless Raspberry Pi 4 (`aarch64-linux`) running [Outpost](https://github.com/sroberts/outpost)
as a declarative systemd service (`outpost.service`), with scheduled daily
service backups (`outpost-backup.timer`), Tailscale, key-only SSH, and a
lightweight CLI shell (`profiles/server.nix` + `profiles/home-server.nix`).

## 1. Flash a base NixOS image

Download the latest NixOS **aarch64 SD image** (`nixos-image-sd-card-...-aarch64-linux.img.zst`)
from [hydra.nixos.org](https://hydra.nixos.org/job/nixos/trunk-combined/nixos.sd_image.aarch64-linux)
(or the latest NixOS release page), decompress it, and flash it onto your SD
card or USB SSD (e.g. with `rpi-imager` on `sjr-fw13` or `dd`).

> [!NOTE]
> The official SD image labels its root partition `NIXOS_SD`, which matches
> `hardware-configuration.nix` here for both SD cards and USB SSDs. If you
> re-partition or change labels, run `nixos-generate-config --show-hardware-config`
> on the Pi and update `hosts/sjr-outpost/hardware-configuration.nix`.

## 2. First boot & apply this flake

Boot the Pi 4 (Ethernet recommended for first boot — or attach keyboard + HDMI
to join Wi-Fi with `nmtui`). Log in as `nixos` (blank password on the stock SD
image), then:

```bash
# Clone the repo and link /etc/nixos to it
nix-shell -p git --run 'git clone https://github.com/sroberts/nixos-setup.git ~/nixos-setup'
sudo rm -rf /etc/nixos && sudo ln -s /home/sroberts/nixos-setup /etc/nixos

# Switch to sjr-outpost (uses binary-cached mainline 6.18 LTS kernel — no kernel compile)
sudo nixos-rebuild switch --flake ~/nixos-setup#sjr-outpost
```

After the switch finishes:

1. Move the repo checkout to `/home/sroberts/nixos-setup` if you cloned it under
   `/home/nixos`, then SSH in as `sroberts@sjr-outpost.local` (your GitHub SSH
   key is already installed).
2. Set a sudo password for `sroberts`:
   ```bash
   sudo passwd sroberts
   ```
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

## Updating

* **Apps managed by Outpost** (`~/.outpost/bin/`): update via `outpost update --all`
  or from the Outpost portal's `/updates` page.
* **Outpost itself & NixOS**: Outpost's binary is pinned in
  [modules/outpost.nix](../../modules/outpost.nix) (`outpost update --self`
  intentionally refuses to overwrite `/nix/store`). Bump the version + hashes in
  `modules/outpost.nix`, then apply from the Pi (`nh os switch`) or remotely
  from `sjr-fw13`:
  ```bash
  nixos-rebuild switch --flake .#sjr-outpost \
    --target-host sroberts@sjr-outpost --use-remote-sudo
  ```

## Optional hardening

Once Tailscale is up and verified, if you want SSH restricted to `tailscale0`
only (matching `sjr-fw13`), add `services.openssh.openFirewall = false;` to
`hosts/sjr-outpost/default.nix` and rebuild.
