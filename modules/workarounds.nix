# ABOUTME: Every workaround the fleet carries for a defect or gap outside this
# ABOUTME: repo, in one file so the ones that outlive their cause stay visible.
# Each workaround carries an `@upstream-issue` line: the upstream issue whose
# fix retires it, or `none` when nothing upstream tracks it. Grepping for the
# tag lists them for review on an input bump.
{ inputs, ... }:
let
  # Packages taken from nixpkgs-unstable because the stable release is
  # unusable, not because the newest version is wanted; each goes away when
  # stable catches up. The deliberate always-latest pins stay in overlays.nix.
  unstablePins =
    { ... }:
    {
      nixpkgs.overlays = [
        (
          _final: prev:
          let
            unstable = import inputs.nixpkgs-unstable {
              system = prev.stdenv.hostPlatform.system;
              config.allowUnfree = true;
            };
          in
          {
            # gh CLI on stable has bugs.
            # @upstream-issue none
            inherit (unstable) gh;

            # Stable's zed is far behind (1.3.x) and old builds fail to launch
            # against current GPU/library stacks.
            # @upstream-issue none
            inherit (unstable) zed-editor;

            # Stable's golink release embeds a 2023-era tsnet client that the
            # tailscale console flags as outdated.
            # @upstream-issue none
            inherit (unstable) golink;
          }
        )
      ];
    };

  # Hard-linking identical store paths as they are added has a history of
  # store corruption on macOS, so the setting is Linux-only and the scheduled
  # nix.optimise.automatic in nix-settings.nix runs `nix store optimise`
  # there instead.
  # @upstream-issue https://github.com/NixOS/nix/issues/7273
  autoOptimiseStore =
    { pkgs, ... }:
    {
      nix.settings.auto-optimise-store = pkgs.stdenv.hostPlatform.isLinux;
    };

  # jj cannot read the experimental reftable format (git 2.45+), so new repos
  # stay on the classic loose-refs layout.
  # @upstream-issue https://github.com/jj-vcs/jj/issues/9358
  gitRefFormat = {
    home-manager.users.mich.programs.git.settings.init.defaultRefFormat = "files";
  };

  # The user should already exist on the Mac; this lets nix-darwin know what
  # the home directory is.
  # Note: nix-darwin only manages the login shell for users listed in
  # users.knownUsers, so don't set `shell` here — it'd be a silent no-op.
  # Change the login shell with chsh instead.
  # @upstream-issue https://github.com/nix-darwin/nix-darwin/issues/423
  darwinHomeDirectory = {
    users.users.mich.home = "/Users/mich";
  };

  # macOS /usr/bin/ssh (10.5p1) only knows the pre-standardization name
  # `ssh-mldsa44-ed25519@openssh.com`, so it cannot talk ML-DSA to the NixOS
  # fleet (OpenSSH 10.6p2, standardized `ssh-mldsa44-ed25519`). Put nixpkgs'
  # OpenSSH ahead of /usr/bin on PATH until macOS ships OpenSSH 10.6+.
  # Retire when `/usr/bin/ssh -Q key` lists `ssh-mldsa44-ed25519` (without
  # the `@openssh.com` suffix).
  # @upstream-issue none
  darwinOpenssh =
    { pkgs, ... }:
    {
      home-manager.users.mich.home.packages = [ pkgs.openssh ];
    };

  # Rex's SSH client does not advertise -etm MACs during KEXINIT even when
  # negotiating AEAD aes256-gcm@openssh.com, so append hmac-sha2-256 after
  # NixOS's ETM defaults so Rex can connect across the fleet.
  # @upstream-issue none
  rexSshMacs = {
    services.openssh.settings.Macs = [
      "hmac-sha2-512-etm@openssh.com"
      "hmac-sha2-256-etm@openssh.com"
      "umac-128-etm@openssh.com"
      "hmac-sha2-256"
    ];
  };

  # Transitional P-256 Apple Secure Enclave key (ssh-auth-neon): Apple's
  # Secure Enclave only supports P-256 (flagged by Dec 2026 NSA advisory).
  # Kept here rather than keys/ so removing this block retires it cleanly
  # across all hosts once Touch ID / hardware ML-DSA is available.
  # @upstream-issue none
  legacyP256AuthorizedKey = {
    users.users.mich.openssh.authorizedKeys.keys = [
      "sk-ecdsa-sha2-nistp256@openssh.com AAAAInNrLWVjZHNhLXNoYTItbmlzdHAyNTZAb3BlbnNzaC5jb20AAAAIbmlzdHAyNTYAAABBBPTCUxf1GlfX0+6cHhQrsG/14ugNMB1GPlt29iyQCiLD1HI6P5OwcMRn+nSToia/XOLAPV7w1PRMYi3cD6xv6PMAAAAEc3NoOg== ssh-auth-neon"
    ];
  };

  # Transitional Ed25519 host key kept alongside mldsa44-ed25519 + rsa-4096
  # while clients update known_hosts; delete this block to drop 256-bit ECC
  # host keys from sshd fleet-wide.
  # @upstream-issue none
  legacyEd25519HostKey = {
    services.openssh.hostKeys = [
      {
        path = "/etc/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];
  };
in
{
  flake.modules.nixos.base.imports = [
    unstablePins
    autoOptimiseStore
    gitRefFormat
  ];

  flake.modules.nixos.vm.imports = [
    rexSshMacs
    legacyP256AuthorizedKey
    legacyEd25519HostKey
  ];
  flake.modules.nixos.server.imports = [
    rexSshMacs
    legacyP256AuthorizedKey
    legacyEd25519HostKey
  ];

  # Containers carry no home-manager, so there is no git config to correct.
  flake.modules.nixos.container.imports = [
    unstablePins
    autoOptimiseStore
  ];

  flake.modules.darwin.base.imports = [
    unstablePins
    autoOptimiseStore
    gitRefFormat
    darwinHomeDirectory
    darwinOpenssh
  ];

  # UTM offers the guest no hardware acceleration, so GL renders in software.
  # @upstream-issue none
  flake.modules.nixos.utm =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.gui.enable {
        environment.variables.LIBGL_ALWAYS_SOFTWARE = "1";
      };
    };

  # The screen lock is not declared here because nix-darwin cannot set it on
  # macOS 27. `system.defaults.screensaver.askForPassword` and
  # `askForPasswordDelay` write `com.apple.screensaver` keys the OS no longer
  # reads — measured on neon 2026-09-24: neither key exists in the domain, yet
  # `sysadminctl -screenLock status` reports a 300s delay set elsewhere. The
  # working interface, `sysadminctl -screenLock <seconds> -password <pw>`,
  # demands the account password, so nothing here can drive it either. Treat
  # both options as deprecated; revisit when nix-darwin tracks the OS.
  # @upstream-issue https://github.com/nix-darwin/nix-darwin/issues/908

  # Apple's `container` runtime has no nix expression here: it is installed
  # from Apple's signed pkg into /usr/local/bin, with update-container.sh and
  # uninstall-container.sh next to the binary, because nixpkgs trails upstream
  # far enough to sit behind its security fixes (2026-09-23: 0.12.3 on 26.05,
  # 1.1.0 on unstable, 1.4.1 upstream). It moves into home.packages once
  # nixpkgs tracks the releases.
  # @upstream-issue none
}
