# ABOUTME: Wires packages/shurectl.nix into the Mac's package set (the mic is
# ABOUTME: on neon) and exposes it as `nix build .#shurectl` on darwin systems.
{ inputs, ... }:
{
  flake.modules.darwin.base.nixpkgs.overlays = [
    (final: prev: {
      # Warns at evaluation once nixpkgs has its own shurectl and this
      # package can go.
      shurectl =
        prev.lib.warnIf (prev ? shurectl)
          "modules/shurectl.nix: nixpkgs now has shurectl; drop packages/shurectl.nix"
          (final.callPackage ../packages/shurectl.nix { });
    })
  ];

  perSystem =
    { pkgs, system, ... }:
    inputs.nixpkgs.lib.optionalAttrs (inputs.nixpkgs.lib.hasSuffix "darwin" system) {
      packages.shurectl = pkgs.callPackage ../packages/shurectl.nix { };
    };
}
