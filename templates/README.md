# Project dev-shell templates

Scaffold a new project directory with a ready-to-use Nix dev shell. Each
template drops a `flake.nix` (the dev shell) into the current directory.
`biotools`, `cowrie`, `ml` and `security` also drop a `.envrc` (`use flake`),
so direnv loads the shell on `cd`; for the others, run `echo "use flake" >
.envrc` or use `nix develop`.

## Usage

```sh
mkdir ~/work/myproject && cd ~/work/myproject
nix flake init -t github:micheloosterhof/nix#security
direnv allow          # if using direnv; otherwise: nix develop
```

From a local checkout of this repo you can also use `.#security`, etc.

## Available templates

| Template   | Tools |
|------------|-------|
| `security` | ghidra, jadx, hashcat, unicorn |
| `biotools` | bwa, minimap2, samtools, bcftools, htslib, fastp, fastqc |
| `cowrie`   | inetutils (telnet/ftp/tftp clients for testing listeners), mypy |
| `rust`     | cargo, rustc, clippy, rustfmt, rust-analyzer |
| `go`       | go, gopls, golangci-lint |
| `python`   | python3, pip, mypy, pyright, ruff |
| `typescript` | nodejs, typescript, typescript-language-server |
| `ml`       | python3 with jax, jaxlib (CPU), flax, optax, orbax-checkpoint, grain, jupyter; pyright, ruff |

The templates follow `nixpkgs-unstable` and ship no `flake.lock`. The first
`nix develop` in the new project writes one, so from then on the project pins
its own `nixpkgs` and evolves independently of this config.

The `ml` shell is CPU-only. Pallas kernels run there only with
`interpret=True`. flax is built with its tests off, because its test inputs
(keras → tf2onnx) do not evaluate on aarch64-darwin.
