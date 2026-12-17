# ABOUTME: Trial of two ways out of a stuck machine without a console visit:
# ABOUTME: the hardware watchdog, and a deadline on reaching multi-user.target.
{ ... }:
{
  flake.modules.nixos.rebootWhenStuck = {
    # systemd resets the hardware watchdog timer as long as it runs. When it
    # stops for a minute (kernel hang, frozen init), the hardware resets the
    # machine. A machine without a watchdog device ignores the setting.
    systemd.settings.Manager.RuntimeWatchdogSec = "60s";

    # A boot that has not reached multi-user.target after fifteen minutes is
    # waiting on a unit that will not finish. Reboot instead of waiting.
    systemd.targets.multi-user.unitConfig = {
      JobTimeoutSec = "15min";
      JobTimeoutAction = "reboot-force";
    };
  };
}
