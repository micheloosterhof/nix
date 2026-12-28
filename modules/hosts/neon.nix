# ABOUTME: neon — the MacBook Pro M1 nix-darwin system: Touch ID sudo, the
# ABOUTME: Linux builder, and macOS shell integration.
{ config, inputs, ... }:
{
  flake.darwinConfigurations.neon = inputs.darwin.lib.darwinSystem {
    system = "aarch64-darwin";
    modules = [
      config.flake.modules.darwin.base

      ../../users/mich/darwin.nix

      (
        { lib, pkgs, ... }:
        {
          # Set in Sept 2024 as part of the macOS Sequoia release.
          system.stateVersion = 5;

          # The laptop this repo is worked on. my.gui.enable stays off (the
          # darwin base forces it: macOS's own GUI isn't managed here), so the
          # profile's effect is the full interactive toolkit in home-manager.
          my.profile = "workstation";

          # The machine's name, enforced by nix-darwin and checked by the
          # hostname guard (modules/hostname-guard.nix).
          networking.hostName = "neon";
          my.hostnameGuard = true;

          # Block unsolicited incoming connections. Signed apps are still
          # auto-allowed (the default), so this stays prompt-free for normal
          # software; only unsigned/ad-hoc binaries that listen will prompt.
          networking.applicationFirewall.enable = true;

          # Match the nixbld gid used by the upstream nixos.org installer (30000).
          # nix-darwin's default is 350, which would trip its gid-mismatch assertion.
          ids.gids.nixbld = 30000;

          # We use proprietary software on this machine
          nixpkgs.config.allowUnfree = true;

          # Authenticate sudo with TouchID (falls back to password if no finger).
          # reattach=true wires in pam_reattach so Touch ID also prompts when sudo
          # is run from inside tmux/screen (those detach from the GUI bootstrap).
          security.pam.services.sudo_local = {
            touchIdAuth = true;
            reattach = true;
          };

          # Shared Nix settings (package, flakes, registry pin) live in
          # modules/nix-settings.nix. Below are the darwin-only bits.
          nix = {
            enable = true;

            # Enable the Linux builder so we can run Linux builds on our Mac.
            # This can be debugged by running `sudo ssh linux-builder`.
            #
            # The customizations below make the builder cache-miss against
            # cache.nixos.org, so the first activation must use the default
            # (un-customized) variant; only after a working builder exists can
            # this customized image be built.
            linux-builder = {
              enable = true;
              ephemeral = true;
              maxJobs = 8;
              # The defaults plus nixos-test, so NixOS VM tests
              # (checks.aarch64-linux.*) are accepted without a per-invocation
              # feature override. The M1 has no nested virtualization, so
              # those tests run under qemu TCG: correct, just slow.
              supportedFeatures = [
                "kvm"
                "benchmark"
                "big-parallel"
                "nixos-test"
              ];
              config =
                { pkgs, ... }:
                {
                  virtualisation = {
                    cores = 8;
                    darwin-builder = {
                      diskSize = 100 * 1024; # 100GB
                      memorySize = 32 * 1024; # 32GB
                    };
                  };
                  environment.systemPackages = [
                    pkgs.htop
                  ];
                };
            };

            settings = {
              # Required for the linux builder
              trusted-users = [ "@admin" ];
            };
          };

          # zsh is the default shell on Mac and we want to make sure that we're
          # configuring the rc correctly with nix-darwin paths.
          programs.zsh.enable = true;
          # The user zshrc runs compinit itself; a second run in /etc/zshrc
          # only slows shell startup.
          programs.zsh.enableGlobalCompInit = false;
          programs.zsh.shellInit = ''
            # Nix
            if [ -e '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh' ]; then
              . '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh'
            fi
            # End Nix

            # nix-darwin does not add the per-user Nix profile to PATH; do it here
            # only when absent so nix develop / nix shell PATH prefixes stay first.
            if [ -d "/etc/profiles/per-user/$USER/bin" ]; then
              case ":$PATH:" in
                *":/etc/profiles/per-user/$USER/bin:"*) ;;
                *) export PATH="/etc/profiles/per-user/$USER/bin:$PATH" ;;
              esac
            fi
          '';

          # Attach interactive `agy` sessions to the shared CLI server that
          # the agy-server agent below starts at login, so conversations
          # outlive the terminal they started in. "attach" rather than
          # "auto-start" so only launchd starts the server.
          home-manager.users.mich =
            { config, ... }:
            {
              my.antigravity.settings.sharedServer = "attach";

              # Runs through a login zsh so agent shell commands get the same
              # PATH as a terminal; launchd's own PATH lacks the nix profiles.
              # KeepAlive restarts it only after a non-zero exit, so a clean
              # stop stays stopped.
              launchd.agents.agy-server = {
                enable = true;
                config = {
                  ProgramArguments = [
                    "/bin/zsh"
                    "-lc"
                    "exec ${lib.getExe' pkgs.antigravity-cli "agy"} --log-file=${config.home.homeDirectory}/.gemini/antigravity-cli/daemon/cli-server.log server run"
                  ];
                  RunAtLoad = true;
                  KeepAlive.SuccessfulExit = false;
                  StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/agy-server.log";
                };
              };

              # Remote Control from the web and phone. `agy remote-control
              # start` registers neon (once, by hand) and writes its own
              # LaunchAgent with a fixed store path; this agent runs the same
              # daemon from the current package and a login zsh instead.
              launchd.agents.agy-remote-control = {
                enable = true;
                config = {
                  ProgramArguments = [
                    "/bin/zsh"
                    "-lc"
                    "exec ${lib.getExe' pkgs.antigravity-cli "agy"} remote-control serve"
                  ];
                  RunAtLoad = true;
                  KeepAlive.SuccessfulExit = false;
                  StandardOutPath = "${config.home.homeDirectory}/Library/Logs/antigravity-cli-daemon.log";
                  StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/antigravity-cli-daemon.log";
                };
              };
            };

          environment.shells = with pkgs; [
            bashInteractive
            zsh
          ];
        }
      )

      { config._module.args = { inherit inputs; }; }
    ];
  };
}
