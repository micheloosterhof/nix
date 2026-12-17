# ABOUTME: Trial of restrictive mount flags on the directories that hold only
# ABOUTME: data: no programs, set-uid files or device nodes in /tmp and /var/log.
{ ... }:
let
  # Both directories live on the root filesystem. Binding one onto itself
  # makes it a mount of its own, which can carry flags the root cannot.
  dataOnly = path: {
    device = path;
    fsType = "none";
    options = [
      "bind"
      "nosuid"
      "nodev"
      "noexec"
    ];
  };
in
{
  flake.modules.nixos.mountFlags.fileSystems = {
    "/tmp" = dataOnly "/tmp";
    "/var/log" = dataOnly "/var/log";
  };
}
