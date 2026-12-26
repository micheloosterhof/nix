# ABOUTME: Local validation: `nix flake check` (or `make lint`). Keeps the
# ABOUTME: checks lightweight so they run without the Linux builder.
{ inputs, ... }:
{
  systems = [
    "aarch64-darwin"
    "aarch64-linux"
    "x86_64-linux"
  ];

  perSystem =
    { system, ... }:
    let
      pkgs = inputs.nixpkgs.legacyPackages.${system};

      treefmtEval = inputs.treefmt-nix.lib.evalModule pkgs {
        projectRootFile = "flake.nix";

        programs.nixfmt.enable = true;

        # Flag dead code (unused let bindings, etc). Lambda pattern names
        # are ignored because { config, lib, pkgs, ... } module arguments
        # are idiomatic even when unused.
        programs.deadnix.enable = true;
        programs.deadnix.no-lambda-pattern-names = true;

        # Shell scripts (*.sh only, so the zsh/bash dotfiles under users/
        # are untouched) and GitHub workflow files. The templates' .envrc
        # files are direnv syntax, not shell — shellcheck can't parse them.
        programs.shellcheck.enable = true;
        settings.formatter.shellcheck.excludes = [
          "**/.envrc"
        ];
        programs.shfmt.enable = true;
        programs.shfmt.indent_size = 2;
        programs.shfmt.simplify = true;
        programs.actionlint.enable = true;
      };
    in
    {
      formatter = treefmtEval.config.build.wrapper;

      checks = {
        # Every file must be clean under `nix fmt` (treefmt: nixfmt, deadnix,
        # shellcheck, shfmt, actionlint).
        formatting = treefmtEval.config.build.check inputs.self;

        # Pure-eval regression tests for the host composition wiring (tests/).
        # Failures throw during evaluation, so even `nix flake check
        # --no-build` reports them; the derivation is just a marker.
        eval-tests =
          let
            failures = import ../tests {
              inherit (inputs) self;
              inherit inputs;
              inherit (inputs.nixpkgs) lib;
            };
          in
          if failures == [ ] then
            pkgs.runCommand "eval-tests" { } "touch $out"
          else
            throw "eval-tests failed: ${builtins.toJSON failures}";

        # merge-settings.sh keeps the authored agent settings (Claude Code, Pi,
        # Antigravity) in files the agents also write to; the test pins the
        # merge rules.
        agent-settings-merge =
          pkgs.runCommand "agent-settings-merge" { nativeBuildInputs = [ pkgs.jq ]; }
            ''
              bash ${../users/mich/agents/merge-settings-test.sh} ${../users/mich/agents/merge-settings.sh}
              touch $out
            '';

        # The git diff drivers name the enclosing binding in a *.nix hunk
        # header. A change inside tests.bar must be headed by that line,
        # whole: git's own default would give nothing here.
        git-diff-drivers =
          let
            drivers = import ../users/mich/git-diff-drivers.nix;
          in
          pkgs.runCommand "git-diff-drivers" { nativeBuildInputs = [ pkgs.git ]; } ''
            export HOME=$TMPDIR
            git init -q repo && cd repo
            printf '%s\n' ${pkgs.lib.escapeShellArgs drivers.attributes} > .gitattributes
            git config diff.nix.xfuncname ${pkgs.lib.escapeShellArg drivers.nixFuncname}
            printf '{\n  tests.bar = {\n    a = 1;\n    b = 2;\n    c = 3;\n  };\n}\n' > sample.nix
            git add . && git -c user.name=t -c user.email=t@t commit -qm sample
            printf '{\n  tests.bar = {\n    a = 1;\n    b = 2;\n    c = 4;\n  };\n}\n' > sample.nix
            header=$(git diff -U1 sample.nix | grep '^@@' | sed 's/^@@[^@]*@@ //')
            [ "$header" = "tests.bar = {" ] || { echo "nix hunk header: '$header'"; exit 1; }
            touch $out
          '';

        # Agents find a skill by its folder and its SKILL.md name, which must
        # match (Pi enforces it). DuckDB's three shared skills carry a
        # duckdb- prefix so generic names like query stay free.
        agent-skills =
          let
            tree = import ../users/mich/agents/skills-tree.nix {
              inherit pkgs;
              inherit (inputs) duckdb-skills;
            };
          in
          pkgs.runCommand "agent-skills" { } ''
            cd ${tree}
            for f in */SKILL.md; do
              dir=''${f%/SKILL.md}
              grep -qx "name: $dir" "$f" || { echo "$f: name does not match $dir"; exit 1; }
            done
            [ "$(ls -d duckdb-* | tr '\n' ' ')" = "duckdb-convert-file duckdb-query duckdb-read-file " ] \
              || { echo "duckdb skills: $(ls -d duckdb-* | tr '\n' ' ')"; exit 1; }
            touch $out
          '';

        # guarded-test.sh decides on a remote host whether a config stays;
        # the test pins that a confirm racing the timeout never wins.
        guarded-test = pkgs.runCommand "guarded-test" { } ''
          bash ${../modules/guarded-test-test.sh} ${../modules/guarded-test.sh}
          touch $out
        '';
      };
    };
}
