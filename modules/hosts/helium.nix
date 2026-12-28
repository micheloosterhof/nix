# ABOUTME: helium — bare-metal x86_64 headless server (Intel i5-8500T, 32 GB,
# ABOUTME: UEFI, nvme/LVM). Converted in-place from Debian; keeps existing LVM layout.
{ config, inputs, ... }:
{
  flake.nixosConfigurations.helium = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      config.flake.modules.nixos.base
      config.flake.modules.nixos.server
      config.flake.modules.nixos.plex
      config.flake.modules.nixos.openhab

      ../../users/mich/nixos.nix

      (
        { config, ... }:
        {
          my.profile = "server";
          networking.hostName = "helium";
          my.hostnameGuard = true;
          # Onboard NIC.
          networking.interfaces.eno2.useDHCP = true;

          # openHAB discovers devices over multicast (mDNS 5353, SSDP/UPnP 1900)
          # and binds many random UDP ports that can't be enumerated for rules.
          # helium is a home-automation hub on the trusted home LAN, so trust that
          # interface wholesale; the kernel hardening still applies.
          networking.firewall.trustedInterfaces = [ "eno2" ];

          # An always-on machine for agy work from the web and phone.
          home-manager.users.mich.my.antigravity.daemons = true;

          # This host's sops secrets, decrypted with /var/lib/sops-nix/key.txt
          # (native PQ age1pq1...). Replaces the committed console password hash
          # in users/mich/nixos.nix.
          sops.defaultSopsFile = ../../secrets/helium.yaml;
          sops.secrets.canary = { };
          sops.secrets."mich/hashedPassword".neededForUsers = true;
          users.users.mich.hashedPasswordFile = config.sops.secrets."mich/hashedPassword".path;
          users.users.mich.hashedPassword = null;

          # NixOS's plex unit sets ProtectHome=true, hiding /home. Mount /home as
          # a tmpfs and expose only the media directories read-only so plex never
          # sees ~/.ssh or other dotfiles.
          systemd.services.plex.serviceConfig = {
            ProtectHome = inputs.nixpkgs.lib.mkForce "tmpfs";
            BindReadOnlyPaths = [
              "/home/mich/Movies"
              "/home/mich/TV"
            ];
          };
        }
      )

      # Hardware (bare-metal Coffee Lake, nvme + LVM, UEFI).
      (
        { pkgs, ... }:
        {
          boot.initrd.availableKernelModules = [
            "xhci_pci"
            "ahci"
            "nvme"
            "usbhid"
            "sd_mod"
          ];
          boot.initrd.kernelModules = [ "dm-snapshot" ];
          boot.kernelModules = [ "kvm-intel" ];
          hardware.cpu.intel.updateMicrocode = true;
          hardware.enableRedistributableFirmware = true;

          # Coffee Lake iGPU (UHD Graphics 630, i915): VA-API / QuickSync ready
          # for any future hardware-accelerated workloads.
          hardware.graphics = {
            enable = true;
            extraPackages = [ pkgs.intel-media-driver ];
          };

          # Compact Dell OptiPlex 5060 with Intel PCH thermal sensors and an NVMe
          # root disk: run Intel's thermal daemon and SMART health monitoring.
          services.thermald.enable = true;
          services.smartd.enable = true;

          # GRUB UEFI keeps the existing /boot (ext2) + /boot/efi (vfat) layout.
          # efiInstallAsRemovable writes \EFI\BOOT\BOOTX64.EFI so Dell's UEFI
          # still boots automatically even if CMOS/NVRAM is ever cleared.
          boot.loader.grub = {
            enable = true;
            efiSupport = true;
            efiInstallAsRemovable = true;
            configurationLimit = 5;
            # A Memtest86+ entry in the boot menu, to test RAM from the
            # console without a USB stick.
            memtest86.enable = true;
            device = "nodev";
          };
          boot.loader.efi = {
            canTouchEfiVariables = false;
            efiSysMountPoint = "/boot/efi";
          };

          fileSystems."/" = {
            device = "/dev/disk/by-uuid/26cc91f9-8774-4c5a-aafe-95f8bfa78bac";
            fsType = "ext4";
          };
          fileSystems."/boot" = {
            device = "/dev/disk/by-uuid/1f1ecdbe-db01-4c81-ba34-a93810b0a86a";
            fsType = "ext2";
          };
          fileSystems."/boot/efi" = {
            device = "/dev/disk/by-uuid/6849-F476";
            fsType = "vfat";
            options = [
              "fmask=0077"
              "dmask=0077"
            ];
          };
          swapDevices = [ ];
        }
      )

      { config._module.args = { inherit inputs; }; }
    ];
  };
}
