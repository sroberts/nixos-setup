# Declarative fleet & network topology diagram (`nix build .#topology`; #296).
#
# Public-repo safe: uses only generic RFC 6598 Tailscale CGNAT metadata and
# hostnames already committed under hosts/ — never private tailnet DNS names
# or LAN IP addresses.
{ config, ... }:
let
  inherit (config.lib.topology) mkConnection mkDevice;
in
{
  networks = {
    tailnet = {
      name = "Tailscale Mesh";
      cidrv4 = "100.64.0.0/10";
      style = {
        primaryColor = "#4f8ef7";
        secondaryColor = "#1e293b";
        pattern = "solid";
      };
    };
    lan = {
      name = "Local Network";
      style = {
        primaryColor = "#64748b";
        secondaryColor = "#1e293b";
        pattern = "dashed";
      };
    };
  };

  nodes = {
    sjr-fw13 = {
      deviceType = "nixos";
      hardware.info = "Framework 13 AMD · Ryzen AI 5 340 · Umbriel + Noctalia v5";
      interfaces = {
        tailscale0 = {
          network = "tailnet";
          type = "wireguard";
          physicalConnections = [ (mkConnection "sjr-outpost" "tailscale0") ];
        };
        wlp192s0 = {
          network = "lan";
          type = "wifi";
          physicalConnections = [ (mkConnection "sjr-outpost" "end0") ];
        };
        usb-backup = {
          type = "ethernet";
          physicalConnections = [ (mkConnection "timemachine" "usb0") ];
        };
      };
      services = {
        ollama = {
          name = "Ollama (ROCm 840M)";
          info = "qwen3.6 · nemotron-3.5-bolt · gemma4";
        };
        tally = {
          name = "tally + herdr-core";
          info = "tailscale0:47824-47825";
          icon = "services.code-server";
        };
        security = {
          name = "USBGuard + Canarytokens";
          info = "Default-block USB + honeyfiles";
          icon = "services.crowdsec";
        };
      };
    };

    sjr-outpost = {
      deviceType = "nixos";
      hardware.info = "Raspberry Pi 4 · aarch64-linux · Headless";
      interfaces = {
        tailscale0 = {
          network = "tailnet";
          type = "wireguard";
        };
        end0 = {
          network = "lan";
          type = "ethernet";
        };
      };
      services = {
        outpost = {
          name = "Outpost Supervisor";
          info = "Self-hosted apps + login gateway";
          icon = "services.authelia";
        };
        restic-sftp = {
          name = "Restic SFTP Target";
          info = "Daily encrypted workstation backups";
          icon = "services.restic";
        };
        canary = {
          name = "Canarytokens + PAM";
          info = "SSH/sudo tripwires + auditd";
          icon = "services.crowdsec";
        };
      };
    };

    timemachine = mkDevice "USB Backup Drive (timemachine)" {
      deviceType = "device";
      deviceIcon = "devices.cloud-server";
      hardware.info = "External ext4 · Hourly encrypted restic repo";
      interfaces.usb0 = {
        type = "ethernet";
      };
    };
  };
}
