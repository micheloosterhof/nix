# ABOUTME: Installs ghostty and rex terminfo entries on every host (NixOS,
# ABOUTME: containers, and nix-darwin) so TERM=xterm-ghostty and TERM=xterm-rex
# ABOUTME: resolve locally and over ssh.
{ ... }:
let
  shared =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        # Terminfo output only, so TERM=xterm-ghostty resolves locally and over ssh.
        # On darwin, pkgs.ghostty is Linux-only; ghostty-bin carries the same terminfo.
        (if pkgs.stdenv.isDarwin then pkgs.ghostty-bin.terminfo else pkgs.ghostty.terminfo)
        # Compiled from `rex terminfo show` so TERM=xterm-rex resolves everywhere.
        (pkgs.callPackage ../packages/rex-terminfo.nix { })
      ];
    };
in
{
  flake.modules.nixos.base = shared;
  flake.modules.nixos.container = shared;
  flake.modules.darwin.base = shared;
}
