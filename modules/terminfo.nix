# ABOUTME: Installs ghostty and rex terminfo entries on every host (NixOS,
# ABOUTME: containers, and nix-darwin) so TERM=xterm-ghostty and TERM=xterm-rex
# ABOUTME: resolve locally and over ssh.
{ ... }:
let
  terminfoPackages = pkgs: [
    # Terminfo output only, so TERM=xterm-ghostty resolves locally and over ssh.
    # On darwin, pkgs.ghostty is Linux-only; ghostty-bin carries the same terminfo.
    (if pkgs.stdenv.hostPlatform.isDarwin then pkgs.ghostty-bin.terminfo else pkgs.ghostty.terminfo)
    # Compiled from `rex terminfo show` so TERM=xterm-rex resolves everywhere.
    (pkgs.callPackage ../packages/rex-terminfo.nix { })
  ];

  shared =
    { pkgs, ... }:
    {
      environment.systemPackages = terminfoPackages pkgs;
    };

  # macOS's /bin/zsh links against /usr/lib/libncurses.5.4.dylib, which does
  # not pick up TERMINFO_DIRS changes made after process startup (e.g. from
  # nix-darwin's set-environment or home-manager's hm-session-vars.sh).
  # Linking the entries into ~/.terminfo makes them visible before any shell
  # rc runs, without requiring terminals like Rex to pre-set TERMINFO_DIRS.
  darwinHomeTerminfo =
    { pkgs, ... }:
    let
      merged = pkgs.symlinkJoin {
        name = "user-terminfo";
        paths = terminfoPackages pkgs;
      };
    in
    {
      home-manager.users.mich.home.file.".terminfo" = {
        source = "${merged}/share/terminfo";
        recursive = true;
      };
    };
in
{
  flake.modules.nixos.base = shared;
  flake.modules.nixos.container = shared;
  flake.modules.darwin.base.imports = [
    shared
    darwinHomeTerminfo
  ];
}
