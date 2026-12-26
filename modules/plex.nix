# ABOUTME: Plex media server: the service with its firewall ports opened,
# ABOUTME: exposed as the flake.modules.nixos.plex aggregate for hosts to compose.
{ ... }:
{
  flake.modules.nixos.plex =
    { lib, ... }:
    {
      # Plex is unfree.
      nixpkgs.config.allowUnfree = true;

      services.plex = {
        enable = true;
        openFirewall = true;
      };

      # Plex faces the LAN and is a closed-source binary, so it gets more
      # sandboxing than the NixOS module sets. It runs its downloaded codecs
      # from /var/lib/plex, so exec stays allowed outside the store, and it
      # reads /proc/cpuinfo and /proc/meminfo, so /proc keeps its full subset.
      systemd.services.plex.serviceConfig = {
        # Without Plex Pass there is no hardware transcoding, so no devices.
        PrivateDevices = lib.mkForce true;
        CapabilityBoundingSet = "";
        AmbientCapabilities = "";
        ProtectClock = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectProc = "invisible";
        # nixpkgs runs Plex inside bubblewrap (an FHS environment), which
        # builds Plex's file view in its own user and mount namespace with
        # mount and pivot_root; every other namespace stays blocked.
        RestrictNamespaces = "user mnt";
        RemoveIPC = true;
        SystemCallArchitectures = "native";
        # EPERM rather than a kill, so an unexpected call fails in Plex's
        # own error handling instead of crashing the server.
        SystemCallFilter = [
          "@system-service"
          "@mount"
        ];
        SystemCallErrorNumber = "EPERM";
        UMask = "0077";
      };
    };
}
