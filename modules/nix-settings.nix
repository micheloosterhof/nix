# ABOUTME: Shared Nix daemon settings (flakes, registry pin, gc), merged into
# ABOUTME: the base aggregate of every NixOS and nix-darwin host.
{ ... }:
let
  shared =
    {
      inputs,
      pkgs,
      lib,
      ...
    }:
    let
      # The inputs the registry can resolve. `self` is left out — a host works
      # from its checkout, not from a store copy of the config — and so is
      # nixpkgs-unstable: overlays.nix imports it at eval time anyway, so
      # pinning downloads nothing new, it only holds another 205 MiB source
      # tree alive per generation. Nothing resolves that name by hand
      # (comma runs against the `nixpkgs` entry below), and a pinned tree
      # would not make an uninstalled package runnable offline regardless:
      # its binaries still come from the cache.
      pinnedInputs = lib.filterAttrs (
        name: input: name != "self" && name != "nixpkgs-unstable" && lib.isType "flake" input
      ) inputs;
    in
    {
      nix = {
        package = pkgs.nixVersions.latest;

        extraOptions = ''
          experimental-features = nix-command flakes
        '';

        settings = {
          # 256 MiB — default 64 MiB fills up during big closure fetches.
          download-buffer-size = 256 * 1024 * 1024;
          # Build derivations in parallel; "auto" = number of logical cores.
          max-jobs = "auto";
          # Use XDG dirs (~/.local/state/nix, ~/.config/nix) instead of the
          # ~/.nix-profile / ~/.nix-defexpr dotfiles.
          use-xdg-base-directories = true;
          # The repo is worked on dirty most of the time; the warning on every
          # build is noise.
          warn-dirty = false;

          # Remote builders substitute from the caches themselves instead of
          # receiving every dependency over ssh from the client.
          builders-use-substitutes = true;

          # Substituters are best-effort: an unreachable cache costs 5
          # seconds (not a hang), and a failed substitution falls back to a
          # local build (not an error). Keeps the cachix cache and roaming
          # network conditions optional for every operation.
          fallback = true;
          connect-timeout = 5;

          # Personal binary cache, holding artifacts cache.nixos.org lacks —
          # notably the customized linux-builder image, which a fresh Mac
          # substitutes during bootstrap (it cannot build the image before it
          # has a working builder). Seed with `make cachix/seed`. The extra-*
          # forms append to the defaults instead of replacing them.
          extra-substituters = [ "https://micheloosterhof.cachix.org" ];
          extra-trusted-public-keys = [
            "micheloosterhof.cachix.org-1:A80V0fr3ruUDRZtyNLGQLNCi9pL5aYyr4r9IfA590xA="
          ];
        };

        # Periodically hard-link identical store paths. On macOS this is the
        # safe alternative to inline auto-optimise-store (workarounds.nix); on
        # Linux it complements it by catching paths added out-of-band.
        optimise.automatic = true;

        # Resolve <name> and name#... to the flake's locked inputs so no
        # channels are needed and every host builds against the same sources.
        registry = lib.mapAttrs (_: flake: { inherit flake; }) pinnedInputs;
        nixPath = lib.mapAttrsToList (name: _: "${name}=flake:${name}") pinnedInputs;
        channel.enable = false;

        # Collect garbage weekly, keeping the last 30 days of generations.
        # Scheduling differs by platform: darwin (launchd) uses `interval`,
        # NixOS (systemd) uses `dates`.
        gc = {
          automatic = true;
          options = "--delete-older-than 30d";
        }
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
          interval = {
            Weekday = 0;
            Hour = 3;
            Minute = 0;
          };
        }
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          dates = "weekly";
        };
      }
      # Run daemon builds at background/idle CPU and IO priority so long
      # compiles (the Linux builder, from-source packages) never compete with
      # interactive work. The option names differ per platform: launchd
      # process type on darwin, CPU/IO scheduling classes on systemd.
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
        daemonProcessType = "Background";
        daemonIOLowPriority = true;
      }
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        daemonCPUSchedPolicy = "idle";
        daemonIOSchedClass = "idle";
        daemonIOSchedPriority = 7;
      };
    };

  # Retain the build-time closure of everything installed, so a nix-shell or a
  # rebuild re-enters offline instead of re-fetching compilers and sources.
  # Worth its disk on a machine that builds; a machine whose role is to run
  # services pays the disk and uses none of it, and since every host rebuilds
  # itself in place (`nixos-rebuild switch` on the box, not a closure copy),
  # those retained build inputs accumulate per generation and the scheduled
  # `--delete-older-than` cannot reclaim them while the .drvs stay reachable.
  keepBuildClosure = {
    nix.settings = {
      keep-outputs = true;
      keep-derivations = true;
    };
  };

  # Servers have small disks and nobody watching them: when free space drops
  # below 2 GiB during a build or download, the daemon collects garbage until
  # 8 GiB are free, instead of failing with ENOSPC until the weekly gc.
  gcOnLowDisk = {
    nix.settings = {
      min-free = 2 * 1024 * 1024 * 1024;
      max-free = 8 * 1024 * 1024 * 1024;
    };
  };

  # Only root and admins may connect to the nix daemon (the default is "*",
  # every local account, service users included). NixOS only: on darwin mich
  # is in admin, not wheel.
  adminOnlyDaemon = {
    nix.settings.allowed-users = [
      "root"
      "@wheel"
    ];
  };

  # Delete build logs in /nix/var/log/nix/drvs after two weeks; a log is read
  # right after its build fails or not at all. NixOS only: nix-darwin has no
  # such option.
  expireBuildLogs = {
    nix.buildLogRetention = "14d";
  };

  # The gc deletes old system generations but leaves their entries in the
  # boot menu, where picking one fails. Rewriting the menu from the profile
  # after each gc drops them.
  pruneBootEntries = {
    systemd.services.nix-gc.serviceConfig.ExecStartPost =
      "/nix/var/nix/profiles/system/bin/switch-to-configuration boot";
  };
in
{
  flake.modules.nixos.base.imports = [
    shared
    adminOnlyDaemon
    expireBuildLogs
    pruneBootEntries
  ];
  flake.modules.nixos.containerDev.imports = [
    shared
    adminOnlyDaemon
    expireBuildLogs
  ];
  flake.modules.nixos.server = gcOnLowDisk;

  # Workstations only: the VM guests are worked in and the Mac is worked on.
  # Not on nixos.server (helium, nitrogen, the GCE image) or nixos.container.
  flake.modules.nixos.vm = keepBuildClosure;
  flake.modules.darwin.base.imports = [
    shared
    keepBuildClosure
  ];
}
