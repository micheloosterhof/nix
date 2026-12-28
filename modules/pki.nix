# ABOUTME: Drops distrusted root CAs from the system trust store on every
# ABOUTME: NixOS host, container, and nix-darwin system.
{ ... }:
let
  shared = {
    security.pki.caCertificateBlacklist = [
      # CVE-2026-111943
      "Comodo AAA Services root"
    ];
  };
in
{
  flake.modules.nixos.base = shared;
  flake.modules.nixos.container = shared;
  flake.modules.darwin.base = shared;
}
