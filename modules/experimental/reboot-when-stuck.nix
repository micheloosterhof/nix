# ABOUTME: Trial of a way out of a stuck boot without a console visit:
# ABOUTME: a deadline on reaching multi-user.target, then a forced reboot.
{ ... }:
{
  flake.modules.nixos.rebootWhenStuck = {
    # A boot that has not reached multi-user.target after fifteen minutes is
    # waiting on a unit that will not finish. Reboot instead of waiting.
    systemd.targets.multi-user.unitConfig = {
      JobTimeoutSec = "15min";
      JobTimeoutAction = "reboot-force";
    };
  };
}
