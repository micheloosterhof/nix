# ABOUTME: Tailscale on every NixOS host (VMs and servers). macOS gets it from
# ABOUTME: the tailscale-app homebrew cask instead. Authenticate with `tailscale up`.
{ ... }:
{
  flake.modules.nixos.base = {
    services.tailscale.enable = true;
    # Don't ship tailscaled's logs to Tailscale's log service.
    services.tailscale.disableUpstreamLogging = true;

    # tailscaled faces the network and only runs store binaries (ip, nft),
    # so everything outside the store is noexec for it. Tailscale SSH would
    # need login shells via /run/wrappers; it is off on every host.
    systemd.services.tailscaled.serviceConfig = {
      NoExecPaths = [ "/" ];
      ExecPaths = [ builtins.storeDir ];

      # tailscaled runs as root and needs the network, /dev/net/tun, kernel
      # modules (tun, nftables) and a writable /etc for DNS, so those stay.
      # It never needs home directories, the clock, the hostname or the
      # kernel log, so those are taken away.
      ProtectHome = true;
      PrivateTmp = true;
      ProtectClock = true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectControlGroups = true;
      LockPersonality = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
      SystemCallArchitectures = "native";
    };

    # Trust the tailnet: our own authenticated devices reach any service over
    # tailscale without per-port firewall holes, while the public/LAN side stays
    # firewalled. (No-op on the VMs, whose firewall is off.)
    networking.firewall.trustedInterfaces = [ "tailscale0" ];
  };
}
