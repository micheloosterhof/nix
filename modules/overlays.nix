# ABOUTME: Pins selected packages to nixpkgs-unstable via an overlay applied to
# ABOUTME: every NixOS and nix-darwin host.
{ inputs, ... }:
let
  shared = {
    # Fail evaluation on deprecated nixpkgs aliases rather than resolving them
    # silently across input bumps.
    nixpkgs.config.allowAliases = false;

    nixpkgs.overlays = [
      (
        _final: prev:
        let
          unstable = import inputs.nixpkgs-unstable {
            system = prev.stdenv.hostPlatform.system;
            config = {
              allowUnfree = true;
              allowAliases = false;
            };
          };

          # The unstable package, with an evaluation warning once stable
          # carries the same or a newer version and the pin does nothing.
          pin =
            name:
            prev.lib.warnIf
              (prev ? ${name} && prev.lib.versionAtLeast prev.${name}.version unstable.${name}.version)
              "modules/overlays.nix: stable ${name} ${prev.${name}.version} has caught up with unstable; drop the pin"
              unstable.${name};
        in
        {
          # Want the latest version of this.
          claude-code = pin "claude-code";

          # Ships as fast as claude-code does, and stable is as far behind.
          pi-coding-agent = pin "pi-coding-agent";

          # Google Antigravity CLI (`agy`); moves fast, and stable trails it.
          antigravity-cli = pin "antigravity-cli";

          # Releases weekly; want the latest editor.
          zed-editor = pin "zed-editor";

          # Plex can't update itself from the store, and stable trails its
          # releases; the plex FHS wrapper picks this up as its plexRaw.
          plexRaw = pin "plexRaw";
        }
      )
    ];
  };
in
{
  flake.modules.nixos.base = shared;
  flake.modules.nixos.container = shared;
  flake.modules.darwin.base = shared;
}
