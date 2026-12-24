# ABOUTME: Weekly cleanup of stale Nix GC roots: stale temproots and broken
# ABOUTME: root links.
{ ... }:
let
  # per-user and live auto roots (result symlinks, nix-direnv envs) are left
  # alone: only crashed temproots and broken root symlinks are removed.
  cleanupScript =
    pkgs:
    pkgs.writeShellScript "nix-cleanup-gcroots" ''
      # Stale temproots left behind by crashed nix processes.
      ${pkgs.findutils}/bin/find /nix/var/nix/temproots -type f -mtime +10 -delete
      # Roots whose target is already gone.
      ${pkgs.findutils}/bin/find /nix/var/nix/gcroots -xtype l -delete
    '';
in
{
  flake.modules.nixos.base =
    { pkgs, ... }:
    {
      systemd.timers.nix-cleanup-gcroots = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "weekly";
          Persistent = true;
        };
      };
      systemd.services.nix-cleanup-gcroots = {
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${cleanupScript pkgs}";
        };
      };
    };

  # Sunday 02:30, half an hour before the scheduled GC (nix-settings.nix), so
  # the roots freed here are collected in the same window.
  flake.modules.darwin.base =
    { pkgs, ... }:
    {
      launchd.daemons.nix-cleanup-gcroots = {
        serviceConfig = {
          ProgramArguments = [ "${cleanupScript pkgs}" ];
          StartCalendarInterval = [
            {
              Weekday = 0;
              Hour = 2;
              Minute = 30;
            }
          ];
        };
      };
    };
}
