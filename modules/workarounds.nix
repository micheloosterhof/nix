# ABOUTME: Every workaround the fleet carries for a defect or gap outside this
# ABOUTME: repo, in one file so the ones that outlive their cause stay visible.
# Each workaround carries an `@upstream-issue` line: the upstream issue whose
# fix retires it, or `none` when nothing upstream tracks it. Grepping for the
# tag lists them for review on an input bump.
{ ... }:
let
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

  # openHAB's HTTPS port ends each TLS 1.3 handshake with a NewSessionTicket
  # whose ticket is empty, which Chrome and OpenSSL reject as a decode
  # error. Turning off the JDK's stateless session tickets stops the server
  # sending it. Retire when `openssl s_client -connect helium:8443` completes
  # without this option.
  # @upstream-issue none
  openhabSessionTickets = {
    virtualisation.oci-containers.containers.openhab.environment.EXTRA_JAVA_OPTS =
      "-Djdk.tls.server.enableSessionTicketExtension=false";
  };

  # The vmware-guest module mounts vmblock (drag-and-drop, copy-and-paste)
  # with type `fuse`, which needs a `mount.fuse` helper, and NixOS ships only
  # `mount.fuse3`. Without the helper the mount fails on every boot. Retire
  # when `run-vmblock\x2dfuse.mount` mounts without this package.
  # @upstream-issue none
  vmblockMountHelper =
    { lib, pkgs, ... }:
    {
      environment.systemPackages = [
        (pkgs.runCommand "mount-fuse-helper" { } ''
          mkdir -p $out/bin
          ln -s ${lib.getBin pkgs.fuse3}/bin/mount.fuse3 $out/bin/mount.fuse
        '')
      ];
    };
in
{
  flake.modules.nixos.openhab.imports = [ openhabSessionTickets ];

  flake.modules.nixos.fusion.imports = [ vmblockMountHelper ];

  flake.modules.nixos.base.imports = [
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
  flake.modules.nixos.containerDev.imports = [
    autoOptimiseStore
  ];

  flake.modules.darwin.base.imports = [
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
