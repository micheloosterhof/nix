# ABOUTME: nitrogen — cloud x86_64 headless server (KVM guest, 1 core, 2 GB,
# ABOUTME: BIOS, virtio). Clean NixOS install; disko owns the disk layout.
{ config, inputs, ... }:
{
  flake.nixosConfigurations.nitrogen = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      config.flake.modules.nixos.base
      config.flake.modules.nixos.server
      config.flake.modules.nixos.golink
      config.flake.modules.nixos.rex

      inputs.disko.nixosModules.disko

      ../../users/mich/nixos.nix

      (
        { config, ... }:
        {
          my.profile = "server";
          # Internet-facing: gates the bogon source-drops (modules/bogons.nix).
          my.exposure = "internet";
          networking.hostName = "nitrogen";
          my.hostnameGuard = true;
          # Kernel-style names make the single virtio NIC always eth0; predictable
          # naming would call it ens3 and tie the config to the VM's PCI layout —
          # a mismatch after a provider-side change would leave the box with no
          # network.
          networking.usePredictableInterfaceNames = false;
          networking.interfaces.eth0.useDHCP = true;

          # KVM guest agent: lets the provider do graceful shutdown / report the IP.
          services.qemuGuest.enable = true;

          # Internet-facing pet server: keep more journal than the server
          # aggregate's 1G default so incidents stay diagnosable.
          services.journald.settings.Journal.SystemMaxUse = "4G";

          # This host's sops secrets, decrypted with its SSH host key at
          # activation. The canary proves the decrypt path end to end; real
          # secrets join this file as services need them.
          sops.defaultSopsFile = ../../secrets/nitrogen.yaml;
          sops.secrets.canary = { };

          # Console-login password from sops rather than the committed hash in
          # users/mich/nixos.nix, which is cleared so only one password source
          # is set. neededForUsers decrypts it before user creation runs.
          sops.secrets."mich/hashedPassword".neededForUsers = true;
          users.users.mich.hashedPasswordFile = config.sops.secrets."mich/hashedPassword".path;
          users.users.mich.hashedPassword = inputs.nixpkgs.lib.mkForce null;

          # Non-standard ssh port (openFirewall follows it, so 22 closes).
          # 3333, not 4444: the home ISP silently drops outbound TCP to 4444
          # (verified by on-box tcpdump), which is why oxygen used 3333 too.
          services.openssh.ports = [ 3333 ];

          # Post-quantum SSH: require hybrid PQ key exchange (no classical
          # 256-bit ECC / DH fallback) and add an ssh-mldsa44-ed25519 host key
          # alongside the existing ed25519 key while clients migrate.
          services.openssh.settings.KexAlgorithms = [
            "mlkem768x25519-sha256"
            "mlkem768nistp256-sha256"
            "sntrup761x25519-sha512"
            "sntrup761x25519-sha512@openssh.com"
          ];
          services.openssh.hostKeys = [
            {
              path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
              type = "mldsa44-ed25519";
            }
            {
              path = "/etc/ssh/ssh_host_rsa_key";
              type = "rsa";
              bits = 4096;
            }
          ];

          # Tailscale exit node: tailnet clients can route their internet
          # traffic out through this box. "server" turns on the kernel
          # forwarding sysctls; the set-flag is re-applied by tailscaled-set
          # on every boot. Needs one-time approval in the admin console.
          services.tailscale.useRoutingFeatures = "server";
          services.tailscale.extraSetFlags = [ "--advertise-exit-node" ];

          # Tor as a client only: a SOCKS proxy on 127.0.0.1:9050 for
          # `torsocks <command>`. No relay, no onion services.
          services.tor.enable = true;
          services.tor.client.enable = true;

          # The same proxy on this host's tailnet address, for other tailnet
          # devices (tailscale0 is a trusted interface, so no firewall hole).
          # Tor exits if it cannot bind, so the unit waits until tailscaled
          # has brought the address up. The "+" runs the wait outside tor's
          # sandbox, which hides tailscaled's socket.
          services.tor.settings.SOCKSPort = [
            {
              addr = "100.89.170.80";
              port = 9050;
            }
          ];
          systemd.services.tor = {
            wants = [ "tailscaled.service" ];
            after = [ "tailscaled.service" ];
            serviceConfig.ExecStartPre = [ "+${config.services.tailscale.package}/bin/tailscale wait" ];
          };
        }
      )

      # Hardware (QEMU/KVM guest, virtio, BIOS). The qemu-guest profile pulls in
      # the virtio initrd modules.
      (
        { modulesPath, ... }:
        {
          imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

          # Kernel console on the VGA tty, which is what the provider's VNC
          # console shows. No console=ttyS0: the VPS has no UART
          # (/sys/class/tty/ttyS0/type is 0), and systemd starts a serial
          # getty for every console= entry, so agetty would fail with
          # "/dev/ttyS0: not a tty" and restart every 10 seconds forever.
          boot.kernelParams = [ "console=tty1" ];

          # Legacy BIOS boot: grub embeds into the disk's BIOS-boot partition.
          # disko wires grub.devices from the EF02 partition, so we only enable it.
          boot.loader.grub = {
            enable = true;
            efiSupport = false;
          };
        }
      )

      # Disk: GPT with a 1 MiB BIOS-boot partition (for grub), 2 GiB swap
      # (only 2 GB RAM), and an ext4 root over the rest.
      {
        disko.devices.disk.main = {
          device = "/dev/vda";
          type = "disk";
          content = {
            type = "gpt";
            partitions = {
              boot = {
                size = "1M";
                type = "EF02";
              };
              swap = {
                size = "2G";
                content = {
                  type = "swap";
                };
              };
              root = {
                size = "100%";
                content = {
                  type = "filesystem";
                  format = "ext4";
                  mountpoint = "/";
                  extraArgs = [
                    "-L"
                    "nixos"
                  ];
                };
              };
            };
          };
        };
      }

      { config._module.args = { inherit inputs; }; }
    ];
  };
}
