# ABOUTME: Headless base for Linux VM guests: boot loader, hostname, DHCP +
# ABOUTME: DoT DNS, open firewall. Carries no graphical stack; gui.nix adds
# that when on. ssh/podman/locale/kernel/accounts are shared feature files.
{ ... }:
{
  flake.modules.nixos.vm =
    { pkgs, ... }:
    {
      # Use the systemd-boot EFI boot loader.
      boot.loader.systemd-boot.enable = true;
      boot.loader.efi.canTouchEfiVariables = true;

      # /boot is only ~249 MiB. Each generation's kernel + initrd is ~90 MiB on
      # aarch64, so at most two generations fit; cap retained generations to keep
      # the ESP from filling.
      boot.loader.systemd-boot.configurationLimit = 2;

      # Identity (hostname + guard) is per-singleton and lives in each host
      # file — the distinct names are what let the guard tell the VMs apart.

      # Set your time zone.
      time.timeZone = "Asia/Singapore";

      # networkd owns the uplink. The match is on link type and kind, not
      # name: every hypervisor names its NIC differently (Fusion, UTM and
      # Apple's VZ all produce their own enpXsY/ethN), while "ether with no
      # kind" is any physical interface and no veth or bridge. The MAC-based
      # DHCP client identifier is what keeps the NAT lease stable across
      # rebuilds — the ssh `dev` alias points at that address.
      networking.useNetworkd = true;
      networking.useDHCP = false;
      systemd.network.networks."10-uplink" = {
        matchConfig = {
          Type = "ether";
          Kind = "!*";
        };
        networkConfig = {
          DHCP = "yes";
          # What the generated default network would have set.
          IPv6PrivacyExtensions = "kernel";
        };
        dhcpV4Config = {
          ClientIdentifier = "mac";
          # dns.nix resolves over strict DNS-over-TLS, which fails closed on a
          # plain-53 server, so the lease's resolvers must not reach resolved.
          # UseNTP stays on: timesyncd carries no static servers and takes the
          # ones DHCP offers.
          UseDNS = false;
        };
      };

      # A switch arriving over ssh must not stop the network it came in on.
      systemd.services.systemd-networkd.stopIfChanged = false;
      systemd.services.systemd-resolved.stopIfChanged = false;

      # Cap journal growth: the default cap is 10% of the filesystem, a lot
      # of a ~40 GiB virtual disk spent on logs nobody reads.
      services.journald.settings.Journal.SystemMaxUse = "1G";

      # Compressed RAM-backed swap: a big nix build in the guest degrades
      # instead of OOM-killing without touching the virtual disk. With zram,
      # swapping is cheap, so swappiness goes high instead of low.
      zramSwap.enable = true;
      boot.kernel.sysctl."vm.swappiness" = 180;

      # List packages installed in system profile. To search, run:
      # $ nix search wget
      # Linux system-level packages only. Cross-platform CLI tools belong in
      # home.packages (users/mich/home-manager.nix); macOS GUI apps and
      # brew-only formulae belong in users/mich/darwin.nix homebrew.
      environment.systemPackages = with pkgs; [
        gcc
        gnumake
        killall
        vim
      ];

      # Disable the firewall since we're in a VM and we want to make it
      # easy to visit stuff in here. We only use NAT networking anyways.
      networking.firewall.enable = false;

      # This value determines the NixOS release from which the default
      # settings for stateful data, like file locations and database versions
      # on your system were taken. It‘s perfectly fine and recommended to leave
      # this value at the release version of the first install of this system.
      # Before changing this value read the documentation for this option
      # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
      system.stateVersion = "20.09"; # Did you read the comment?
    };
}
