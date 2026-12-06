# ABOUTME: Keep macOS file indexers out of /nix and external volumes: Spotlight
# ABOUTME: indexes neither, fseventsd ignores /nix completely, Finder skips /nix.
{ ... }:
{
  flake.modules.darwin.base = {
    # Spotlight leaves external volumes (USB disks, SD cards, disk images)
    # unindexed instead of crawling each one on mount.
    system.defaults.CustomSystemPreferences."/Library/Preferences/com.apple.SpotlightServer".ExternalVolumesIgnore =
      true;

    # Finder otherwise caches a node per /nix/store entry (~700k objects, ~1GB
    # RSS) and burns a full core rescanning on every build/GC once it has ever
    # resolved a symlink into /nix/store. fseventsd checks `no_log` before
    # `ignore` (and `no_log` still delivers live events), so remove `no_log`
    # and use the undocumented `ignore` marker instead (takes effect on reboot).
    # https://sandydoo.me/writing/2026-12-finder-on-macos-is-slowing-down-your-nix-builds/
    system.activationScripts.extraActivation.text = ''
      mkdir -p /nix/.fseventsd
      rm -f /nix/.fseventsd/no_log
      test -e /nix/.fseventsd/ignore || touch /nix/.fseventsd/ignore
      test -e /nix/.metadata_never_index || touch /nix/.metadata_never_index
      chflags hidden /nix
    '';
  };
}
