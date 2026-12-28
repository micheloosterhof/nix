# Pure-eval regression tests for the host composition glue (modules/hosts/
# and the base aggregates in modules/). Each test
# forces a slice of an evaluated host config and compares it to what the
# wiring is supposed to produce: machine/user/home-manager modules imported,
# _module.args propagated, overlays applied. Run via the `eval-tests` flake
# check (nothing is built; failures throw at evaluation time).
{
  self,
  lib,
  inputs,
}:

let
  fusion = self.nixosConfigurations.vm-aarch64-fusion.config;
  utm = self.nixosConfigurations.vm-aarch64-utm.config;
  apple = self.nixosConfigurations.vm-aarch64-apple.config;
  helium = self.nixosConfigurations.helium.config;
  nitrogen = self.nixosConfigurations.nitrogen.config;
  mac = self.darwinConfigurations.neon.config;

  gce = (self.lib.gceSystem "x86_64-linux").config;
  container = (self.lib.containerSystem "aarch64-linux").config;
  containerDev = (self.lib.containerDevSystem "aarch64-linux").config;

  homePackageNames = cfg: map (p: p.pname or p.name) cfg.home-manager.users.mich.home.packages;

  # Same import the flake overlay does, so the overlay tests compare the
  # final pkgs against the source of truth rather than a hardcoded version.
  unstable =
    system:
    import inputs.nixpkgs-unstable {
      inherit system;
      config.allowUnfree = true;
    };
in
lib.runTests {
  # Identity is per-singleton (host file), not in the vm aggregate: distinct
  # hostnames are what let the guard catch a wrong-substrate deploy between
  # the three VMs. Fusion keeps the historical "dev" (ssh alias, dev.vmx).
  testFusionHostname = {
    expr = fusion.networking.hostName;
    expected = "dev";
  };
  testUtmHostname = {
    expr = utm.networking.hostName;
    expected = "dev-utm";
  };
  testAppleHostname = {
    expr = apple.networking.hostName;
    expected = "dev-apple";
  };
  # keys.nix throws when keys/ holds no *.pub files (a key-only host without
  # keys is unreachable); both nixos.nix and the installer ISO consume this
  # list, so the guard must stay on the shared lib, not on one consumer.
  testAuthorizedKeyFilesNonEmpty = {
    expr = self.lib.authorizedKeyFiles != [ ];
    expected = true;
  };

  # `nix flake check` evaluates every nixosConfiguration's toplevel but skips
  # darwinConfigurations (not a standard flake output), so without this the
  # mac config is only ever fully evaluated by a build on the mac itself.
  # Forcing the drvPath instantiates the whole configuration; any eval
  # breakage (renamed nix-darwin option, broken module wiring) throws here.
  testDarwinToplevelEvaluates = {
    expr = lib.isString mac.system.build.toplevel.drvPath;
    expected = true;
  };

  # modules/hostname-guard.nix: singleton configs (my.hostnameGuard beside
  # their hostname) refuse to activate on a machine with a different one.
  testHostnameGuardServer = {
    expr = lib.hasInfix "nitrogen" (nitrogen.system.preSwitchChecks.hostnameGuard or "");
    expected = true;
  };
  # Anchored on the assignment: a bare "dev" would also match /dev paths.
  testHostnameGuardVm = {
    expr = lib.hasInfix "expected=dev" (fusion.system.preSwitchChecks.hostnameGuard or "");
    expected = true;
  };
  # The GCE image is a template: instances get their hostname from metadata,
  # so the image must not pin one.
  testHostnameGuardSkipsGce = {
    expr = gce.system.preSwitchChecks ? hostnameGuard;
    expected = false;
  };
  testHostnameGuardDarwin = {
    expr =
      mac.networking.hostName == "neon"
      && lib.hasInfix "hostname guard" mac.system.activationScripts.preActivation.text;
    expected = true;
  };

  # users/mich/nixos.nix is composed into every NixOS host.
  testUserAccount = {
    expr = fusion.users.users.mich.isNormalUser;
    expected = true;
  };

  # The empty-keys/ guard lives on flake.lib.authorizedKeyFiles (keys.nix
  # throws; ssh is key-only, so an empty list is an unreachable system). The
  # hosts must actually consume that list, or the guard guards nothing.
  testKeysListWired = {
    expr = nitrogen.users.users.mich.openssh.authorizedKeys.keyFiles == self.lib.authorizedKeyFiles;
    expected = true;
  };
  # No RSA < 3072 anywhere in ssh authentication (NSA/CNSA stopgap floor;
  # RSA-3072+ is permitted as a transitional anchor while moving to ML-DSA).
  # In OpenSSH wire format, a 3072-bit RSA public key's base64 blob is >= 540
  # chars (~372 for 2048-bit, ~544 for 3072-bit, ~724 for 4096-bit).
  testNoWeakRsaAuthorizedKeys = {
    expr = lib.filter (
      f:
      let
        lines = lib.filter (l: lib.hasPrefix "ssh-rsa " l) (lib.splitString "\n" (builtins.readFile f));
        isWeak = l: builtins.stringLength (builtins.elemAt (lib.splitString " " l) 1) < 540;
      in
      lib.any isWeak lines
    ) self.lib.authorizedKeyFiles;
    expected = [ ];
  };
  testNoP256InKeysDir = {
    expr = lib.filter (f: lib.hasInfix "nistp256" (builtins.readFile f)) self.lib.authorizedKeyFiles;
    expected = [ ];
  };
  testNoWeakRsaHostKeys = {
    expr = lib.filter (k: k.type == "rsa" && (k.bits or 0) < 3072) (
      nitrogen.services.openssh.hostKeys
      ++ helium.services.openssh.hostKeys
      ++ fusion.services.openssh.hostKeys
    );
    expected = [ ];
  };
  testFleetPqHostKeys = {
    expr =
      lib.all
        (
          cfg:
          let
            types = map (k: k.type) cfg.services.openssh.hostKeys;
          in
          builtins.elem "mldsa44-ed25519" types && builtins.elem "rsa" types
        )
        [
          nitrogen
          helium
          fusion
        ];
    expected = true;
  };
  testFleetPqKexOnly = {
    expr =
      lib.all
        (
          cfg:
          lib.all (
            alg: lib.hasPrefix "mlkem" alg || lib.hasPrefix "sntrup" alg
          ) cfg.services.openssh.settings.KexAlgorithms
        )
        [
          nitrogen
          helium
          fusion
        ];
    expected = true;
  };
  # Host dev inherits the fleet block's PQ key on neon rather than pinning
  # classical id_ed25519 ahead of it.
  testDevUsesPqKeyOnDarwin = {
    expr =
      let
        sshCfg = mac.home-manager.users.mich.home.file.".ssh/config".text;
      in
      !lib.hasInfix "IdentityFile ~/.ssh/id_ed25519" sshCfg
      && lib.hasInfix "IdentityFile ~/.ssh/id_mldsa44_ed25519" sshCfg;
    expected = true;
  };
  # The fusion disko labels must match the mounted filesystems. Only the
  # wiring is asserted here; the assertion itself is enforced when CI builds
  # the toplevels.
  testDiskoLabelAssertionWired = {
    expr = lib.any (a: lib.hasInfix "disko partition labels" a.message) fusion.assertions;
    expected = true;
  };

  # The HM package set is tiered by my.tools.full: interactive hosts —
  # workstations and pet servers alike — carry the full toolkit; appliance
  # images (GCE) carry only the lean CLI set.
  testApplianceHomeLacksFullToolkit = {
    expr = lib.filter (n: lib.elem n (homePackageNames gce)) [
      "claude-code"
      "ffmpeg-headless"
    ];
    expected = [ ];
  };
  testApplianceHomeKeepsLeanTools = {
    expr = lib.all (n: lib.elem n (homePackageNames gce)) [
      "ripgrep"
      "htop"
      "jq"
    ];
    expected = true;
  };
  testPetServerKeepsFullToolkit = {
    expr = lib.all (n: lib.elem n (homePackageNames helium)) [
      "ffmpeg-headless"
      "ast-grep"
    ];
    expected = true;
  };
  testWorkstationHomeKeepsFullToolkit = {
    expr = lib.any (
      p: (p.pname or p.name) == "ffmpeg-headless"
    ) fusion.home-manager.users.mich.home.packages;
    expected = true;
  };
  # The Mac answers the same question the VMs do: my.* is declared on every
  # class, so home-manager reads one signal with no platform test. The Mac is a
  # workstation and carries the full toolkit, while my.gui.enable stays off —
  # the darwin base sets it at normal priority (100), beating the profile's
  # mkDefault (1000) because macOS's own GUI isn't managed here.
  testDarwinProfileWiring = {
    expr = {
      profile = mac.my.profile;
      gui = mac.my.gui.enable;
      fullToolkit = lib.any (
        p: (p.pname or p.name) == "ffmpeg-headless"
      ) mac.home-manager.users.mich.home.packages;
    };
    expected = {
      profile = "workstation";
      gui = false;
      fullToolkit = true;
    };
  };

  # The GCE image boots a single signed UKI from the removable EFI path;
  # no bootloader is installed and the image is assembled with repart.
  testGceNoBootloader = {
    expr = {
      systemdBoot = gce.boot.loader.systemd-boot.enable;
      grub = gce.boot.loader.grub.enable;
    };
    expected = {
      systemdBoot = false;
      grub = false;
    };
  };
  # BOOTX64.EFI is the x86_64 removable path; correct while `gce` above is
  # the x86_64 composition only. An aarch64 assertion would need BOOTAA64.EFI
  # (the image derives it from hostPlatform.efiArch).
  testGceEspCarriesUki = {
    expr = builtins.hasAttr "/EFI/BOOT/BOOTX64.EFI" gce.image.repart.partitions."10-esp".contents;
    expected = true;
  };
  testGceRootPartitionFromClosure = {
    expr =
      gce.image.repart.partitions."20-root".storePaths == [ gce.system.build.toplevel ]
      && gce.image.repart.partitions."20-root".repartConfig.Format == "ext4";
    expected = true;
  };
  testGceImageOutputsExist = {
    expr = (gce.system.build ? signedUki) && (gce.system.build ? gceImage);
    expected = true;
  };
  # OS Login is the image's admin path (PAM denies local users while it is
  # enabled), so IAM admins must be able to execute sudo: the wheel-only
  # sudo binary from hardening.nix is relaxed on this image.
  testGceOsLoginSudo = {
    expr = {
      osLogin = gce.security.googleOsLogin.enable;
      wheelOnly = gce.security.sudo.execWheelOnly;
    };
    expected = {
      osLogin = true;
      wheelOnly = false;
    };
  };

  # The image's DHCP config binds to eth0, which is only the NIC's name
  # while kernel-style interface names are in force (set by the upstream
  # GCE profile — a nixpkgs bump could silently change that). The gve
  # module must be loaded so gVNIC instances get a NIC driver at all.
  testGceNicNamingAndDrivers = {
    expr = {
      predictableNames = gce.networking.usePredictableInterfaceNames;
      eth0Dhcp = gce.networking.interfaces.eth0.useDHCP;
      gveLoaded = lib.elem "gve" gce.boot.kernelModules;
    };
    expected = {
      predictableNames = false;
      eth0Dhcp = true;
      gveLoaded = true;
    };
  };

  # The image must carry the closure's store-db registration and load it on
  # first boot; without it every nix operation on the instance sees an
  # unregistered store (HM activation is the first casualty).
  testGceStoreDbRegistration = {
    expr =
      (builtins.hasAttr "/nix-path-registration" gce.image.repart.partitions."20-root".contents)
      && (lib.hasInfix "nix-path-registration" gce.boot.postBootCommands);
    expected = true;
  };

  # Settings shared by the vm and server aggregates (ssh.nix, locale.nix,
  # accounts.nix): asserted on a VM here, on a server below.
  testVmSshKeyOnly = {
    expr = fusion.services.openssh.settings.PasswordAuthentication;
    expected = false;
  };
  # The built locale set stays exactly the two locales the settings
  # reference (nixpkgs computes it from defaultLocale + extraLocaleSettings);
  # growth here means some module bloated the glibcLocales build.
  testVmLocale = {
    expr = fusion.i18n.supportedLocales;
    expected = [
      "C.UTF-8/UTF-8"
      "en_US.UTF-8/UTF-8"
    ];
  };
  # LC_TIME diverges from the en_US default so timestamps render 24-hour.
  testVmLcTime24h = {
    expr = fusion.i18n.extraLocaleSettings.LC_TIME;
    expected = "C.UTF-8";
  };
  # LC_ALL overrides every LC_* category (defeating the LC_TIME setting
  # above), so the HM environment must not export it.
  testHmNoLcAll = {
    expr = fusion.home-manager.users.mich.home.sessionVariables ? LC_ALL;
    expected = false;
  };
  # The dotfiles are leading for session env vars (sourced after HM's), so
  # a stray LC_ALL export there would defeat LC_TIME the same way. Lists the
  # offending files on failure. Function-local `local LC_ALL=...` is fine.
  testDotfilesNoLcAll = {
    expr =
      lib.filter
        (
          f:
          let
            text = builtins.readFile (../users/mich + "/${f}");
          in
          lib.hasInfix "export LC_ALL" text || lib.hasInfix "\nLC_ALL=" text
        )
        [
          "bash_env"
          "bash_profile"
          "bashrc"
          "zshenv"
          "zprofile"
          "zshrc"
        ];
    expected = [ ];
  };
  testVmDeclarativeUsers = {
    expr = fusion.users.mutableUsers;
    expected = false;
  };
  # accounts.nix: sudo can authenticate against a forwarded ssh-agent
  # (pam_rssh). Inert while wheelNeedsPassword = false skips PAM, but staged
  # so flipping that policy is a one-line change.
  testVmSudoRssh = {
    expr = fusion.security.pam.services.sudo.rssh && fusion.security.pam.rssh.enable;
    expected = true;
  };
  testServerSudoRssh = {
    expr = nitrogen.security.pam.services.sudo.rssh && nitrogen.security.pam.rssh.enable;
    expected = true;
  };
  # The trusted-keys file must stay the root-owned sshd path; a nixpkgs
  # default change toward $HOME/.ssh/authorized_keys would let a user
  # process edit its own sudo credential.
  testSudoRsshKeyFile = {
    expr = nitrogen.security.pam.rssh.settings.auth_key_file;
    expected = "/etc/ssh/authorized_keys.d/$ruser";
  };
  # The server hosts: headless, with the kernel hardening applied via the
  # server aggregate and key-only ssh.
  testNitrogenGuiOff = {
    expr = nitrogen.my.gui.enable;
    expected = false;
  };
  testServerHardeningApplied = {
    expr = nitrogen.boot.kernel.sysctl."kernel.kptr_restrict";
    expected = 2;
  };
  testServerSshKeyOnly = {
    expr = nitrogen.services.openssh.settings.PasswordAuthentication;
    expected = false;
  };
  testServerSshNoRootLogin = {
    expr = nitrogen.services.openssh.settings.PermitRootLogin;
    expected = "no";
  };

  # nitrogen is internet-facing: bogon sources dropped, sshd only on the
  # non-standard port (openFirewall follows ports, so 22 is closed), and
  # nothing trusted beyond the tailnet.
  testNitrogenBogonsWired = {
    expr = builtins.hasAttr "bogons" nitrogen.networking.nftables.tables;
    expected = true;
  };
  # modules/bogons.nix: the fullbogons lists contain loopback (127/8), CGNAT
  # (100.64/10 — the tailnet), and RFC1918 (the docker bridge) space, so the
  # drop chain must accept local/overlay interfaces first or it silences the
  # resolved stub, all tailnet traffic, and container-to-host traffic.
  testBogonsExemptLocalInterfaces = {
    expr =
      let
        content = nitrogen.networking.nftables.tables.bogons.content;
      in
      lib.hasInfix ''iif "lo" accept'' content
      && lib.hasInfix ''iifname "tailscale0" accept'' content
      && lib.hasInfix ''iifname "podman0" accept'' content;
    expected = true;
  };
  testNitrogenSshPort = {
    expr = nitrogen.services.openssh.ports;
    expected = [ 3333 ];
  };
  testNitrogenSshPort22Closed = {
    expr = builtins.elem 22 nitrogen.networking.firewall.allowedTCPPorts;
    expected = false;
  };
  # (the firewall module itself trusts loopback)
  testNitrogenTrustsOnlyTailnet = {
    expr = lib.subtractLists [
      "lo"
      "tailscale0"
    ] nitrogen.networking.firewall.trustedInterfaces;
    expected = [ ];
  };
  # nitrogen runs no relay/public service: sshd's port is the only inbound
  # opening (via openFirewall); the dropped Tor relay's 9001 is gone.
  testNitrogenNoExtraPorts = {
    expr = nitrogen.networking.firewall.allowedTCPPorts;
    expected = [ 3333 ];
  };
  # Servers resolve over Quad9 DoT via systemd-resolved (modules/dns.nix), so
  # name resolution works without a DHCP-provided or tailscale-forwarded
  # resolver (the datacenter DHCP registered nothing on one boot, and the
  # tailscale 1.98.10 MagicDNS forwarder stopped answering).
  testServerNameservers = {
    expr = nitrogen.networking.nameservers;
    expected = [
      "9.9.9.9#dns.quad9.net"
      "149.112.112.112#dns.quad9.net"
    ];
  };

  # nitrogen is a tailscale exit node: kernel forwarding on (via
  # useRoutingFeatures = "server").
  testNitrogenExitNodeForwarding4 = {
    expr = nitrogen.boot.kernel.sysctl."net.ipv4.conf.all.forwarding";
    expected = true;
  };
  testNitrogenExitNodeForwarding6 = {
    expr = nitrogen.boot.kernel.sysctl."net.ipv6.conf.all.forwarding";
    expected = true;
  };

  # sops-nix rides in base on every platform; hosts decrypt with their native
  # PQ age key file (age1pq1...), not ssh-to-age (non-PQ X25519).
  testNitrogenSopsUsesPqKeyFile = {
    expr = {
      keyFile = nitrogen.sops.age.keyFile;
      sshKeyPaths = nitrogen.sops.age.sshKeyPaths;
    };
    expected = {
      keyFile = "/var/lib/sops-nix/key.txt";
      sshKeyPaths = [ ];
    };
  };
  testDarwinSopsUsesPqKeyFile = {
    expr = {
      keyFile = mac.sops.age.keyFile;
      sshKeyPaths = mac.sops.age.sshKeyPaths;
    };
    expected = {
      keyFile = "/var/lib/sops-nix/key.txt";
      sshKeyPaths = [ ];
    };
  };
  testNitrogenCanarySecret = {
    expr = nitrogen.sops.secrets ? canary;
    expected = true;
  };
  # nitrogen's login password comes from sops (decrypted before user
  # creation), replacing the shared hashedPassword. The VMs keep the
  # committed hash until their host keys are enrolled as recipients.
  testNitrogenPasswordFromSops = {
    expr =
      nitrogen.users.users.mich.hashedPasswordFile == nitrogen.sops.secrets."mich/hashedPassword".path;
    expected = true;
  };
  testNitrogenPasswordSecretForUsers = {
    expr = nitrogen.sops.secrets."mich/hashedPassword".neededForUsers;
    expected = true;
  };
  testFusionPasswordStaysCommitted = {
    expr = fusion.users.users.mich.hashedPasswordFile;
    expected = null;
  };
  # A host that takes the password from sops must also drop the shared
  # hash: NixOS warns when both are set, and the winner then depends on
  # mutableUsers. Lists the offending host.user pairs.
  testNoUserHasHashAndHashFile = {
    expr = lib.concatLists (
      lib.mapAttrsToList (
        host: sys:
        lib.mapAttrsToList (user: _: "${host}.${user}") (
          lib.filterAttrs (
            _: u: u.hashedPassword != null && u.hashedPasswordFile != null
          ) sys.config.users.users
        )
      ) self.nixosConfigurations
    );
    expected = [ ];
  };
  # The repo is public: a plaintext file under secrets/ is published the
  # moment it's pushed, and git history makes that permanent. Every file
  # there must carry sops's ENC[...] ciphertext markers.
  testSecretsAreEncrypted = {
    expr = lib.filterAttrs (
      name: _: !lib.hasInfix "ENC[" (builtins.readFile (../secrets + "/${name}"))
    ) (builtins.readDir ../secrets);
    expected = { };
  };

  # golink is a feature aggregate nitrogen composes. The service joins the
  # tailnet as its own node (tsnet), so there is no vhost or firewall hole;
  # the wiring that can silently break is the aggregate and its state dir.
  testGolinkAggregate = {
    expr = self.modules.nixos ? golink;
    expected = true;
  };
  testNitrogenGolinkStateDir = {
    expr = nitrogen.systemd.services.golink.serviceConfig.StateDirectory;
    expected = "golink";
  };

  # modules/nix-settings.nix: keep-outputs/keep-derivations retain every
  # generation's build-time closure, which only a machine that builds for a
  # human benefits from. Every host rebuilds itself in place, so moving these
  # back onto the shared base would quietly grow the servers' stores past what
  # the scheduled GC can reclaim — nitrogen has 2 GB of RAM and a small disk.
  testKeepBuildClosureByRole = {
    expr = {
      workstationVm = fusion.nix.settings.keep-outputs or false;
      mac = mac.nix.settings.keep-outputs or false;
      petServer = helium.nix.settings.keep-outputs or false;
      exposedServer = nitrogen.nix.settings.keep-derivations or false;
      appliance = gce.nix.settings.keep-outputs or false;
    };
    expected = {
      workstationVm = true;
      mac = true;
      petServer = false;
      exposedServer = false;
      appliance = false;
    };
  };

  # helium sits behind NAT on the trusted home LAN: no bogon filtering (a
  # distant change composing bogons into the server aggregate would drop the
  # RFC1918 home LAN).
  testHeliumNoBogons = {
    expr = builtins.hasAttr "bogons" helium.networking.nftables.tables;
    expected = false;
  };
  # The home-automation services are feature aggregates helium composes.
  testPlexAggregate = {
    expr = self.modules.nixos ? plex;
    expected = true;
  };
  testOpenhabAggregate = {
    expr = self.modules.nixos ? openhab;
    expected = true;
  };

  # The GUI capability. A workstation gets it by default...
  testFusionGuiEnabled = {
    expr = fusion.my.gui.enable;
    expected = true;
  };
  testFusionXserverEnabled = {
    expr = fusion.services.xserver.enable;
    expected = true;
  };
  # ...but the apple-vm platform overrides it off even though the profile is
  # workstation (plain assignment beats the profile's mkDefault), and with it Xorg.
  testAppleGuiForcedOff = {
    expr = apple.my.gui.enable;
    expected = false;
  };
  testAppleXserverDisabled = {
    expr = apple.services.xserver.enable;
    expected = false;
  };

  # home-manager is wired up for the right user on both platforms.
  testHmUserLinux = {
    expr = fusion.home-manager.users.mich.home.username;
    expected = "mich";
  };
  testHmUserDarwin = {
    expr = mac.home-manager.users.mich.home.username;
    expected = "mich";
  };

  # The GUI capability reaches home-manager via osConfig: i3 follows my.gui.enable.
  testFusionHmI3Enabled = {
    expr = fusion.home-manager.users.mich.xsession.windowManager.i3.enable;
    expected = true;
  };
  testAppleHmI3Disabled = {
    expr = apple.home-manager.users.mich.xsession.windowManager.i3.enable;
    expected = false;
  };

  # The flake overlay cherry-picks zed-editor from nixpkgs-unstable; if the
  # overlay is dropped these revert to the stable versions and (usually)
  # diverge.
  testOverlayZedLinux = {
    expr = self.nixosConfigurations.vm-aarch64-fusion.pkgs.zed-editor.version;
    expected = (unstable "aarch64-linux").zed-editor.version;
  };
  testOverlayZedDarwin = {
    expr = self.darwinConfigurations.neon.pkgs.zed-editor.version;
    expected = (unstable "aarch64-darwin").zed-editor.version;
  };

  # The OCI-image output family: the container packages evaluate to buildable
  # derivations. The -oci variant is the archive Apple's `container` loads;
  # the plain one is the rootfs tarball docker and podman import.
  testContainerImageIsDrv = {
    expr = lib.isDerivation self.packages.aarch64-linux.container-server;
    expected = true;
  };
  testContainerImageOciIsDrv = {
    expr = lib.isDerivation self.packages.aarch64-linux.container-server-oci;
    expected = true;
  };

  # The host runtime owns the network and /etc/resolv.conf, and the channel
  # the docker-container profile registers is outside the image, so all three
  # units fail in a container. Each is on by default where it comes from --
  # nixpkgs for the first two, the docker-container profile for the third --
  # so these guard the container aggregate's override of that default.
  testContainerFirewallOff = {
    expr = container.networking.firewall.enable;
    expected = false;
  };
  testContainerResolvconfOff = {
    expr = container.networking.resolvconf.enable;
    expected = false;
  };
  testContainerChannelInitOff = {
    expr = container.systemd.services.nix-channel-init.enable;
    expected = false;
  };

  # The production image is replaced, never rebuilt from inside, so it carries
  # no nix: nixpkgs turns nix on by default and the docker-container profile
  # adds a unit that loads the store database with it. The -dev variant keeps
  # both for debugging.
  testContainerNixOff = {
    expr = container.nix.enable;
    expected = false;
  };
  testContainerRegisterNixPathsOff = {
    expr = container.systemd.services.register-nix-paths.enable;
    expected = false;
  };
  testContainerDevNixOn = {
    expr = containerDev.nix.enable;
    expected = true;
  };
  testContainerDevImageOciIsDrv = {
    expr = lib.isDerivation self.packages.aarch64-linux.container-server-dev-oci;
    expected = true;
  };

  # The GCE image output family: a headless server image builds on both the
  # cloud-default x86_64 and aarch64 (Graviton/Axion).
  testGceImageX86IsDrv = {
    expr = lib.isDerivation self.packages.x86_64-linux.gce-image;
    expected = true;
  };
  testGceImageArmIsDrv = {
    expr = lib.isDerivation self.packages.aarch64-linux.gce-image;
    expected = true;
  };

  # modules/nix-settings.nix: the personal cachix cache is a substituter on
  # every host (CI substitutes the linux-builder image from it for neon).
  testCachixSubstituterNixos = {
    expr = builtins.elem "https://micheloosterhof.cachix.org" fusion.nix.settings.extra-substituters;
    expected = true;
  };
  testCachixSubstituterDarwin = {
    expr = builtins.elem "https://micheloosterhof.cachix.org" mac.nix.settings.extra-substituters;
    expected = true;
  };

  # vm.nix/server.nix: journald is capped at 1G (the default cap is 10% of
  # the filesystem — a lot of disk for logs nobody reads on a ~40 GiB VM).
  testVmJournaldCapped = {
    expr = fusion.services.journald.settings.Journal.SystemMaxUse;
    expected = "1G";
  };
  testServerJournaldCapped = {
    expr = helium.services.journald.settings.Journal.SystemMaxUse;
    expected = "1G";
  };
  # nitrogen keeps more logs: its host file overrides the server aggregate's
  # mkDefault.
  testNitrogenJournaldLargerCap = {
    expr = nitrogen.services.journald.settings.Journal.SystemMaxUse;
    expected = "4G";
  };

  # modules/dns.nix: VM DNS is strict DoT to Quad9 with no plaintext fallback
  # (fails closed rather than leaking to the NAT gateway's resolver).
  testVmDnsOverTls = {
    expr = fusion.services.resolved.settings.Resolve.DNSOverTLS;
    expected = "true";
  };
  testVmDnsNoFallback = {
    expr = fusion.services.resolved.settings.Resolve.FallbackDNS;
    expected = [ ];
  };

  # modules/diff.nix: every host prints a closure diff during activation.
  testDiffActivationNixos = {
    expr = lib.hasInfix "diff-closures" fusion.system.activationScripts.diff.text;
    expected = true;
  };
  testDiffActivationDryActivate = {
    expr = fusion.system.activationScripts.diff.supportsDryActivation;
    expected = true;
  };
  testDiffActivationDarwin = {
    expr = lib.hasInfix "diff-closures" mac.system.activationScripts.preActivation.text;
    expected = true;
  };

  # modules/spotlight.nix: macOS indexers are kept out of /nix.
  testSpotlightNixSuppression = {
    expr = lib.hasInfix "metadata_never_index" mac.system.activationScripts.extraActivation.text;
    expected = true;
  };

  # hosts/neon.nix: the Linux builder advertises nixos-test in
  # /etc/nix/machines so VM tests (checks.aarch64-linux.*) are accepted
  # without a per-invocation feature override.
  testLinuxBuilderNixosTest = {
    expr = builtins.elem "nixos-test" (lib.head mac.nix.buildMachines).supportedFeatures;
    expected = true;
  };

  # modules/needs-reboot.nix: switching to a new kernel stack prints advice.
  testNeedsRebootNixos = {
    expr = lib.hasInfix "booted-system" fusion.system.activationScripts.needsReboot.text;
    expected = true;
  };

  # modules/nix-settings.nix pins every flake input into the registry, so
  # `nix run <input>#…` resolves to the locked rev instead of upstream.
  # nixpkgs-unstable is the exception on every host: its 205 MiB source would
  # be held alive per generation to serve a name nothing resolves by hand.
  testRegistryPinsInputs = {
    expr = lib.all (name: nitrogen.nix.registry ? ${name}) [
      "nixpkgs"
      "home-manager"
      "disko"
      "sops-nix"
    ];
    expected = true;
  };
  testRegistryOmitsUnstable = {
    expr =
      nitrogen.nix.registry ? nixpkgs-unstable
      || gce.nix.registry ? nixpkgs-unstable
      || mac.nix.registry ? nixpkgs-unstable;
    expected = false;
  };

  # dns.nix resolves over strict DNS-over-TLS, which fails closed rather than
  # fall back to plaintext, so the uplink must not pass the DHCP lease's
  # plain-53 resolvers to resolved. The two settings live in different modules
  # (dns.nix and vm.nix), so state the pairing rather than either half.
  testVmDhcpDnsStaysOutOfStrictDot = {
    expr =
      fusion.services.resolved.settings.Resolve.DNSOverTLS == "true"
      -> fusion.systemd.network.networks."10-uplink".dhcpV4Config.UseDNS == false;
    expected = true;
  };

  # modules/experimental/boot-self-test.nix: fusion uses systemd-boot's
  # Automatic Boot Assessment, with boot-self-test gating boot-complete.target.
  testFusionBootSelfTestUsesBootCounting = {
    expr = {
      bootCounting = fusion.boot.loader.systemd-boot.bootCounting.enable;
      tries = fusion.boot.loader.systemd-boot.bootCounting.tries;
      requiredBy = builtins.elem "boot-complete.target" fusion.systemd.services.boot-self-test.requiredBy;
      before = builtins.elem "boot-complete.target" fusion.systemd.services.boot-self-test.before;
    };
    expected = {
      bootCounting = true;
      tries = 1;
      requiredBy = true;
      before = true;
    };
  };

  # Antigravity CLI: global rules fan out alongside Claude/Pi and settings
  # merge keeps Nix sandbox read paths on both platforms (plus Homebrew on mac).
  testAntigravityWired = {
    expr = {
      darwinRules = mac.home-manager.users.mich.home.file ? ".gemini/config/GEMINI.md";
      linuxRules = fusion.home-manager.users.mich.home.file ? ".gemini/config/GEMINI.md";
      darwinSettings = mac.home-manager.users.mich.home.activation ? antigravitySettings;
      linuxSettings = fusion.home-manager.users.mich.home.activation ? antigravitySettings;
    };
    expected = {
      darwinRules = true;
      linuxRules = true;
      darwinSettings = true;
      linuxSettings = true;
    };
  };

  # Antigravity's read_file rules take bare absolute directory paths (already
  # recursive, no glob syntax like /* or **), and command(regex:...) evaluates
  # per whitespace-separated token so cross-pipe regexes are no-ops.
  testAntigravityPermissionRules =
    let
      darwinPerms = mac.home-manager.users.mich.my.antigravity.settings.permissions;
      linuxPerms = fusion.home-manager.users.mich.my.antigravity.settings.permissions;
      allRules = darwinPerms.allow ++ darwinPerms.deny ++ linuxPerms.allow ++ linuxPerms.deny;
      readFileRules = builtins.filter (lib.hasPrefix "read_file(") allRules;
      isBareAbsolutePath =
        rule:
        let
          target = lib.removeSuffix ")" (lib.removePrefix "read_file(" rule);
        in
        lib.hasPrefix "/" target
        && !(lib.hasInfix "*" target)
        && !(lib.hasInfix "?" target)
        && !(lib.hasInfix "[" target);
      commandRegexRules = builtins.filter (lib.hasPrefix "command(regex:") allRules;
    in
    {
      expr = {
        allReadFileBareAbsolute = builtins.all isBareAbsolutePath readFileRules;
        noPipeRegex = builtins.all (r: !(lib.hasInfix "|" r)) commandRegexRules;
        darwinAllow =
          builtins.elem "read_file(/nix/store)" darwinPerms.allow
          && builtins.elem "read_file(/run/current-system)" darwinPerms.allow
          && builtins.elem "read_file(/opt/homebrew)" darwinPerms.allow;
        linuxAllow =
          builtins.elem "read_file(/nix/store)" linuxPerms.allow
          && builtins.elem "read_file(/run/current-system)" linuxPerms.allow
          && !(builtins.elem "read_file(/opt/homebrew)" linuxPerms.allow);
        darwinDeny =
          builtins.elem "read_file(/Users/mich/.ssh)" darwinPerms.deny
          && builtins.elem "read_file(/Users/mich/.aws)" darwinPerms.deny
          && builtins.elem "read_file(/Users/mich/.gnupg)" darwinPerms.deny
          && builtins.elem "command(nc)" darwinPerms.deny;
        linuxDeny =
          builtins.elem "read_file(/home/mich/.ssh)" linuxPerms.deny
          && builtins.elem "read_file(/home/mich/.aws)" linuxPerms.deny
          && builtins.elem "read_file(/home/mich/.gnupg)" linuxPerms.deny
          && builtins.elem "command(nc)" linuxPerms.deny;
      };
      expected = {
        allReadFileBareAbsolute = true;
        noPipeRegex = true;
        darwinAllow = true;
        linuxAllow = true;
        darwinDeny = true;
        linuxDeny = true;
      };
    };

  # Global git ignores must not hide .gemini so repositories can track
  # project-level .gemini/config.json (e.g. personal_customization_dir).
  testGitIgnoresAllowProjectGemini = {
    expr = {
      darwin = builtins.elem ".gemini" mac.home-manager.users.mich.programs.git.ignores;
      linux = builtins.elem ".gemini" fusion.home-manager.users.mich.programs.git.ignores;
    };
    expected = {
      darwin = false;
      linux = false;
    };
  };

  # Antigravity sessions attach to the shared server ("attach") exactly where
  # my.antigravity.daemons runs that server (neon, helium): attach with no
  # server running fails every session; other hosts stay standalone.
  testAntigravitySharedServerWithDaemons =
    let
      agy = cfg: {
        sharedServer = cfg.home-manager.users.mich.my.antigravity.settings.sharedServer or null;
        daemons = cfg.home-manager.users.mich.my.antigravity.daemons;
      };
    in
    {
      expr = lib.mapAttrs (_: agy) {
        neon = mac;
        inherit fusion helium nitrogen;
      };
      expected = {
        neon = {
          sharedServer = "attach";
          daemons = true;
        };
        helium = {
          sharedServer = "attach";
          daemons = true;
        };
        fusion = {
          sharedServer = null;
          daemons = false;
        };
        nitrogen = {
          sharedServer = null;
          daemons = false;
        };
      };
    };

  # Antigravity's terminal sandbox is on outside auto mode too, on every
  # platform; the permission rules above assume it.
  testAntigravityTerminalSandboxOn = {
    expr = {
      darwin = mac.home-manager.users.mich.my.antigravity.settings.enableTerminalSandbox or null;
      linux = fusion.home-manager.users.mich.my.antigravity.settings.enableTerminalSandbox or null;
    };
    expected = {
      darwin = true;
      linux = true;
    };
  };

  # Every agent reads one skills tree (my.agents.skills; its contents are
  # pinned by the agent-skills check), so Claude and the ~/.agents readers
  # (Pi, Antigravity) see the same set.
  testAgentsShareOneSkillsTree =
    let
      files = cfg: cfg.home-manager.users.mich.home.file;
      skills = cfg: cfg.home-manager.users.mich.my.agents.skills;
      check = cfg: {
        claudeSame = (files cfg).".claude/skills".source == (files cfg).".agents/skills".source;
        agentsIsTree = (files cfg).".agents/skills".source == skills cfg;
      };
      ok = {
        claudeSame = true;
        agentsIsTree = true;
      };
    in
    {
      expr = {
        darwin = check mac;
        linux = check fusion;
      };
      expected = {
        darwin = ok;
        linux = ok;
      };
    };

  # Network-facing daemons that only ever run store binaries mount everything
  # else noexec, so a compromised daemon cannot run a file it dropped.
  testNetworkDaemonsExecOnlyFromStore =
    let
      execPaths = cfg: unit: {
        inherit (cfg.systemd.services.${unit}.serviceConfig) NoExecPaths ExecPaths;
      };
      storeOnly = {
        NoExecPaths = [ "/" ];
        ExecPaths = [ builtins.storeDir ];
      };
    in
    {
      expr = {
        nitrogenTailscaled = execPaths nitrogen "tailscaled";
        nitrogenGolink = execPaths nitrogen "golink";
        nitrogenTor = execPaths nitrogen "tor";
        heliumTailscaled = execPaths helium "tailscaled";
        fusionTailscaled = execPaths fusion "tailscaled";
      };
      expected = {
        nitrogenTailscaled = storeOnly;
        nitrogenGolink = storeOnly;
        nitrogenTor = storeOnly;
        heliumTailscaled = storeOnly;
        fusionTailscaled = storeOnly;
      };
    };

  # modules/pki.nix: distrusted root CAs stay blacklisted across NixOS,
  # containers, and Darwin.
  testPkiCaBlacklist = {
    expr =
      lib.all (cfg: builtins.elem "Comodo AAA Services root" cfg.security.pki.caCertificateBlacklist)
        [
          fusion
          nitrogen
          mac
          container
        ];
    expected = true;
  };

  # modules/overlays.nix: fail evaluation on deprecated nixpkgs aliases instead
  # of resolving them silently across bumps.
  testAllowAliasesDisabled = {
    expr = lib.all (cfg: (cfg.nixpkgs.config.allowAliases or true) == false) [
      fusion
      nitrogen
      mac
      container
    ];
    expected = true;
  };
}
