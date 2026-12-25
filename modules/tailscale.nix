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
    };

    # Trust the tailnet: our own authenticated devices reach any service over
    # tailscale without per-port firewall holes, while the public/LAN side stays
    # firewalled. (No-op on the VMs, whose firewall is off.)
    networking.firewall.trustedInterfaces = [ "tailscale0" ];
  };
}
