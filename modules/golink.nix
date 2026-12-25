# ABOUTME: golink (go/name short links, tailscale/golink): joins the tailnet as
# ABOUTME: its own node via tsnet, exposed as flake.modules.nixos.golink.
{ ... }:
{
  flake.modules.nixos.golink =
    { pkgs, ... }:
    {
      # No vhost, cert, or firewall hole: tsnet dials out to the tailnet and
      # serves only on the node's tailscale address (as hostname "go").
      systemd.services.golink = {
        description = "golink tailnet short-link service";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          ExecStart = "${pkgs.golink}/bin/golink --sqlitedb /var/lib/golink/golink.db --config-dir /var/lib/golink/tsnet";
          DynamicUser = true;
          StateDirectory = "golink";
          # always, not on-failure: a clean exit (tsnet giving up) also restarts.
          Restart = "always";
          RestartSec = 15;
          # First start only: TS_AUTHKEY joins the tailnet non-interactively.
          # Optional (-) because after that the tsnet state dir carries the node
          # identity; without the file the first start logs a login URL instead.
          EnvironmentFile = "-/etc/golink/tailscale-authkey.env";
          # Faces the tailnet and runs nothing but its own store binary.
          NoExecPaths = [ "/" ];
          ExecPaths = [ builtins.storeDir ];

          # golink needs only the network (tsnet is a userspace tailscale
          # node, no tun device) and its state directory, so everything else
          # is taken away: no capabilities, devices, kernel or /proc access,
          # and only ordinary service system calls.
          CapabilityBoundingSet = "";
          AmbientCapabilities = "";
          PrivateDevices = true;
          PrivateUsers = true;
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectHome = true;
          ProtectHostname = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectProc = "invisible";
          ProcSubset = "pid";
          LockPersonality = true;
          MemoryDenyWriteExecute = true;
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
            "AF_NETLINK"
          ];
          SystemCallArchitectures = "native";
          SystemCallFilter = [
            "@system-service"
            "~@privileged @resources"
          ];
          UMask = "0077";
        };
      };
    };
}
