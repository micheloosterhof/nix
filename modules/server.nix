# ABOUTME: Base for bare-metal and cloud NixOS servers (non-VM): UTC time,
# ABOUTME: per-host networking. Composed by the helium/nitrogen hosts.
# ssh/podman/locale/kernel/accounts are shared feature files; tailscale is
# on the shared base.
{ ... }:
{
  flake.modules.nixos.server =
    { pkgs, lib, ... }:
    {
      # Servers keep UTC; localize in the log/app layer.
      time.timeZone = "UTC";

      # Weekly fstrim returns freed blocks to the provider's thin-provisioned
      # storage (nitrogen's virtio disk advertises discard). Not on the
      # Fusion/UTM VMs: their virtual NVMe offers no discard, so trim there
      # is a no-op — vmdk reclaim goes through vmware-toolbox-cmd disk shrink.
      services.fstrim.enable = true;

      # DHCP is configured per host on the real interface, so don't let the
      # global switch bring up podman0/tailscale0 etc.
      networking.useDHCP = lib.mkDefault false;

      # Cap journal growth: the disks are small and the default cap is 10%
      # of the filesystem. mkDefault so a host can keep more (nitrogen does).
      services.journald.settings.Journal.SystemMaxUse = lib.mkDefault "1G";

      # Nothing on a headless server renders text outside the console, so
      # skip fontconfig's /etc/fonts and its cache. No font packages are
      # installed here either (fonts.packages is empty by default).
      fonts.fontconfig.enable = false;

      # A kernel panic halts the machine by default, and nobody watches a
      # headless server's console. Reboot ten seconds after a panic instead.
      boot.kernel.sysctl."kernel.panic" = 10;

      # systemd resets the hardware watchdog timer as long as it runs. When it
      # stops for a minute (kernel hang, frozen init), the hardware resets the
      # machine. A machine without a watchdog device ignores the setting.
      systemd.settings.Manager.RuntimeWatchdogSec = "60s";

      # /tmp lives on the root disk (no tmpfs: RAM is scarce on these boxes),
      # so empty it at boot instead of letting files outlive reboots.
      boot.tmp.cleanOnBoot = true;

      environment.systemPackages = with pkgs; [
        # Minimal: full git drags a perl environment (send-email, gitweb)
        # onto every server; mich's own git comes from home.packages.
        gitMinimal
        vim
        curl
        gnumake
        killall
      ];

      # First-install release for this server family.
      system.stateVersion = "26.05";
    };
}
