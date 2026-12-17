# ABOUTME: Trial of a post-boot self-test: a new generation boots once on trial
# ABOUTME: and stays the default only if no unit failed and the access daemons run.
#
# systemd-boot chooses the entry to boot in this order: the one-shot EFI
# variable, the default EFI variable, the `default` line in loader.conf. NixOS
# writes the newest generation into loader.conf. Installing a boot loader here
# also pins the running entry in the default variable and names the newest
# entry in the one-shot variable, so the newest generation boots once. When the
# self-test passes on it, the test removes the pin and loader.conf decides
# again. When the test fails, or the boot never reaches it, the next boot
# starts the pinned entry.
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

      systemd = config.systemd.package;
      loaderConf = "${config.boot.loader.efi.efiSysMountPoint}/loader/loader.conf";
    in
    {
      boot.loader.systemd-boot.extraInstallCommands = ''
        # Without a running system (nixos-install) there is no entry to pin.
        if [ -d /run/systemd/system ]; then
          # A running system that failed its own test is not one to fall back on.
          if ! ${systemd}/bin/systemctl is-failed --quiet boot-self-test.service; then
            ${systemd}/bin/bootctl set-default @current
          fi
          while read -r key value; do
            if [ "$key" = default ]; then
              ${systemd}/bin/bootctl set-oneshot "$value"
            fi
          done < ${loaderConf}
        fi
      '';

      systemd.services.boot-self-test = {
        description = "Post-boot self-test";
        wantedBy = [ "multi-user.target" ];
        after = [
          "multi-user.target"
          "graphical.target"
        ];
        # The unit runs after the target that pulls it in. A target orders
        # itself after the units it wants unless they opt out of the default
        # dependencies, and that would be an ordering cycle here.
        unitConfig.DefaultDependencies = false;
        conflicts = [ "shutdown.target" ];
        before = [ "shutdown.target" ];
        # The test judges a boot; a switch must not run it again.
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          # Keeps the verdict readable for the boot loader install above.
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

          # Remove the pin only on the generation loader.conf names: the
          # newest one, which the system profile points at. A boot of any
          # other entry leaves the pin alone.
          if [ "$result" -eq 0 ] &&
            [ "$(readlink -f /run/booted-system)" = "$(readlink -f /nix/var/nix/profiles/system)" ]; then
            bootctl set-default ""
          fi

          exit "$result"
        '';
      };
    };
}
