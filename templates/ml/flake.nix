{
  description = "Machine learning dev shell (Python with JAX)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      devShells = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              pyright
              (python3.withPackages (
                ps: with ps; [
                  # flax's tests need keras, whose tf2onnx dependency is
                  # Linux-only, so with its tests on flax does not evaluate
                  # on aarch64-darwin.
                  (flax.overridePythonAttrs { doCheck = false; })
                  grain
                  jax
                  jaxlib
                  jupyter
                  optax
                  orbax-checkpoint
                ]
              ))
              ruff
            ];
          };
        }
      );
    };
}
