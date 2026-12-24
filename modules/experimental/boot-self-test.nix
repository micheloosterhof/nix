# ABOUTME: Trial of a post-boot self-test: gates systemd-boot's Automatic Boot
# ABOUTME: Assessment (bootCounting) so a new generation is blessed only if no
# ABOUTME: unit failed and the access daemons run.
#
# On systemd-boot hosts, bootCounting writes each new entry with a try counter
# in its filename. systemd-boot decrements the counter on boot; once
# boot-complete.target is reached, systemd-bless-boot.service clears the
# counter and marks the entry good. Because boot-self-test.service is
# RequiredBy and ordered Before boot-complete.target, a failed self-test (or a
# boot that never reaches it) leaves the entry unblessed and the next boot
# falls back to the previous generation. On GRUB hosts bootCounting stays off
# and the service still runs as a boot-time health check.
#
# The checks are local to the machine. A check that needs the uplink would
# count a boot without network as a bad generation.
{ ... }:
{
  flake.modules.nixos.bootSelfTest =
    { config, lib, ... }:
    let
      # The daemons a repair session comes in through.
      accessUnits =
        lib.optional config.services.openssh.enable "sshd.service"
        ++ lib.optional config.services.tailscale.enable "tailscaled.service";
    in
    {
      boot.loader.systemd-boot.bootCounting = lib.mkIf config.boot.loader.systemd-boot.enable {
        enable = true;
        # One trial boot per new generation: paired with reboot-when-stuck
        # (15min), a wedged boot falls back after one timeout rather than three.
        tries = 1;
      };

      systemd.services.boot-self-test = {
        description = "Post-boot self-test";
        wantedBy = [ "multi-user.target" ];
        requiredBy = [ "boot-complete.target" ];
        after = [
          "multi-user.target"
          "graphical.target"
        ];
        before = [
          "boot-complete.target"
          "shutdown.target"
        ];
        # The unit runs after the targets that pull it in. A target orders
        # itself after the units it wants unless they opt out of the default
        # dependencies, and that would be an ordering cycle here.
        unitConfig.DefaultDependencies = false;
        conflicts = [ "shutdown.target" ];
        # The test judges a boot; a switch must not run it again.
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          result=0

          failed=$(systemctl list-units --state=failed --plain --no-legend)
          if [ -n "$failed" ]; then
            echo "failed units:"
            echo "$failed"
            result=1
          fi

          for unit in ${lib.escapeShellArgs accessUnits}; do
            if ! systemctl is-active --quiet "$unit"; then
              echo "not running: $unit"
              result=1
            fi
          done

          exit "$result"
        '';
      };
    };
}
