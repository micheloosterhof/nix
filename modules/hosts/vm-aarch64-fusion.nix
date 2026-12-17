# ABOUTME: The VMware Fusion development VM: a workstation on the fusion
# ABOUTME: platform, plus this instance's disks and filesystems.
{ config, inputs, ... }:
let
  # Partition labels: written by disko when provisioning, referenced by the
  # mounted filesystems (the vmware-image module defines the fstab entries).
  # The assertion below keeps the two sides in agreement.
  espLabel = "ESP";
  rootLabel = "nixos";
in
{
  flake.nixosConfigurations.vm-aarch64-fusion = inputs.nixpkgs.lib.nixosSystem {
    system = "aarch64-linux";
    modules = [
      config.flake.modules.nixos.base
      config.flake.modules.nixos.vm
      config.flake.modules.nixos.fusion
      config.flake.modules.nixos.rex

      # Trials (modules/experimental/).
      config.flake.modules.nixos.nts
      config.flake.modules.nixos.rebootWhenStuck
      config.flake.modules.nixos.mountFlags

      # Exposes system.build.vmwareImage. Upstreamed into nixpkgs in 25.05;
      # was previously imported via nixos-generators.
      "${inputs.nixpkgs}/nixos/modules/virtualisation/vmware-image.nix"

      ../../users/mich/nixos.nix

      { my.profile = "workstation"; }

      # Identity: the historical "dev" (the ssh alias, dev.vmx bundle and
      # docs all mean this VM).
      {
        networking.hostName = "dev";
        my.hostnameGuard = true;
      }

      # Declarative disk layout, consumed by nixos-anywhere when provisioning
      # a fresh VM (make remote/provision). enableConfig = false: the running
      # system keeps mounting by the labels below (the vmware-image module
      # defines the fstab entries); disko only partitions and formats, with
      # matching labels, so a disko-provisioned disk and an image-stamped
      # disk are interchangeable.
      inputs.disko.nixosModules.disko
      {
        disko.enableConfig = false;
        disko.devices.disk.main = {
          type = "disk";
          device = "/dev/nvme0n1";
          content = {
            type = "gpt";
            partitions = {
              ESP = {
                # 1 GiB: the default 256 MiB ESP only holds two aarch64
                # generations' kernel + initrd (~90 MiB each).
                size = "1G";
                type = "EF00";
                content = {
                  type = "filesystem";
                  format = "vfat";
                  extraArgs = [
                    "-n"
                    espLabel
                  ];
                  mountpoint = "/boot";
                };
              };
              root = {
                size = "100%";
                content = {
                  type = "filesystem";
                  format = "ext4";
                  extraArgs = [
                    "-L"
                    rootLabel
                  ];
                  mountpoint = "/";
                };
              };
            };
          };
        };
      }

      # Instance hardware (originally nixos-generate-config output). The
      # fileSystems come from the vmware-image module, which mounts by the
      # same labels disko writes.
      {
        boot.initrd.availableKernelModules = [
          "uhci_hcd"
          "ahci"
          "xhci_pci"
          "nvme"
          "usbhid"
          "sr_mod"
        ];
        boot.initrd.kernelModules = [ ];
        boot.kernelModules = [ ];
        boot.extraModulePackages = [ ];

        swapDevices = [ ];

        # No atime writes: nix builds read huge numbers of store files, and
        # even relatime's once-a-day updates are journal traffic the vmdk
        # (and its stall-prone virtual NVMe) doesn't need. Nothing reads atime.
        fileSystems."/".options = [ "noatime" ];
      }

      # A disko-provisioned disk carries the labels above, so the running
      # system must mount by exactly those labels — otherwise a provisioned
      # VM boots with /boot (or /) unmounted and rebuilds write kernels
      # nowhere.
      (
        { config, ... }:
        {
          assertions = [
            {
              assertion =
                config.fileSystems."/".device == "/dev/disk/by-label/${rootLabel}"
                && config.fileSystems."/boot".device == "/dev/disk/by-label/${espLabel}";
              message = "vm-aarch64-fusion: fileSystems mount labels diverge from the disko partition labels (${rootLabel}/${espLabel}).";
            }
          ];
        }
      )

      { config._module.args = { inherit inputs; }; }
    ];
  };
}
