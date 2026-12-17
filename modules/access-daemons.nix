# ABOUTME: Keeps sshd and tailscaled alive under memory pressure, because a
# ABOUTME: remote machine without them can only be reached from its console.
{ ... }:
let
  shared =
    { config, lib, ... }:
    let
      # Megabytes the kernel never reclaims from each daemon, however short
      # memory runs. The sizes sit just above the peaks measured on nitrogen
      # (23M for sshd, 59M for tailscaled).
      sshd = config.services.openssh.enable;
      tailscaled = config.services.tailscale.enable;
      sshdMin = if sshd then 32 else 0;
      tailscaledMin = if tailscaled then 64 else 0;
    in
    {
      systemd.services.sshd.serviceConfig = lib.mkIf sshd {
        MemoryMin = "${toString sshdMin}M";
      };
      systemd.services.tailscaled.serviceConfig = lib.mkIf tailscaled {
        MemoryMin = "${toString tailscaledMin}M";
        # Last in line for the OOM killer. sshd sets -1000 on itself.
        OOMScoreAdjust = -900;
      };

      # A cgroup's protection only counts up to what its parent protects, so
      # the slice holds the sum of the two.
      systemd.slices.system.sliceConfig.MemoryMin = "${toString (sshdMin + tailscaledMin)}M";
    };
in
{
  flake.modules.nixos.vm = shared;
  flake.modules.nixos.server = shared;
}
