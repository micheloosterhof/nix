# ABOUTME: NixOS as a container image: a root-filesystem tarball and an OCI
# ABOUTME: archive, built from the same profile axis as the hosts.
#
# Two outputs from one system. container-server is
# config.system.build.tarball from upstream's docker-container profile:
# import it with `docker import result/tarball/*.tar.xz <name>` (or `podman
# import`), then run/orchestrate with `/init` as the command.
# container-server-oci is an OCI-layout archive with `/init` already baked in
# as the command, for runtimes that load images rather than import root
# filesystems: `container image load -i result` then `container run`.
#
# container-server is deliberately a bare base: no user account, no ssh, no
# services. Workloads and user config get layered on next. It is replaced by
# a newer image, never rebuilt from inside, so it carries no nix and no
# rebuild tools. container-server-dev is the same system with those added,
# for looking around inside a running container.
#
# The OCI archive boots under Apple's `container` to a running system with no
# failed units, given `--cap-add SYS_ADMIN`. The tarball builds to a correct
# rootfs (verified: contains /init, activate and the nix store), but is not
# validated under docker or podman: systemd as PID 1 there needs cgroup and
# privilege setup that can't be exercised from the Mac.
{ config, inputs, ... }:
let
  containerSystemWith =
    system: extraModules:
    inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        # Upstream's container base: boot.isContainer, minimal profile, /init
        # symlink handling and system.build.tarball.
        "${inputs.nixpkgs}/nixos/modules/profiles/docker-container.nix"
        # No perl: /etc comes from an overlay mount and users from userborn,
        # in place of the two perl scripts in the activation, and the build
        # fails if any store path named perl is left in the system.
        "${inputs.nixpkgs}/nixos/modules/profiles/perlless.nix"
        config.flake.modules.nixos.container
        { my.profile = "server"; }
        { config._module.args = { inherit inputs; }; }
      ]
      ++ extraModules;
    };
in
{
  flake.modules.nixos.container =
    { lib, ... }:
    {
      # A container is headless by definition, whatever the profile default says.
      my.gui.enable = false;

      # No nix in the image: the daemon, the client, and the unit the
      # docker-container profile adds to load the store database at boot.
      # mkDefault so the -dev variant can turn them back on.
      nix.enable = lib.mkDefault false;
      systemd.services.register-nix-paths.enable = lib.mkDefault false;
      # No nixos-rebuild and friends, and no switch-to-configuration: there
      # is no newer generation to switch to inside an image.
      system.disableInstallerTools = lib.mkDefault true;
      system.switch.enable = lib.mkDefault false;

      # The runtime writes resolv.conf into the image's /etc before /init
      # runs, and the /etc overlay mounted during activation would cover it.
      # Carry it into the overlay's writable layer first.
      system.activationScripts.keepRuntimeResolvConf = ''
        if ! mountpoint -q /etc && [ -f /etc/resolv.conf ]; then
          mkdir --parents /.rw-etc/upper
          cp --preserve=mode /etc/resolv.conf /.rw-etc/upper/resolv.conf
        fi
      '';
      system.activationScripts.etc.deps = [ "keepRuntimeResolvConf" ];

      # No stub /etc/nixos/configuration.nix: the image is built from this
      # flake, and the stub describes a channel-based rebuild.
      installer.cloneConfig = false;

      # The host runtime owns the container's network, so netfilter is not
      # this system's to program: iptables gets NOPERMISSION.
      networking.firewall.enable = false;

      # The runtime writes /etc/resolv.conf itself, so nothing here should
      # be managing it.
      networking.resolvconf.enable = false;

      # The channel the docker-container profile registers lives outside the
      # image closure, so registering it at boot cannot succeed.
      systemd.services.nix-channel-init.enable = false;

      # nixpkgs installs the udev units even with services.udev.enable off,
      # leaving it to their ConditionPathIsReadWrite=/sys to keep them idle in
      # a container. Apple's runtime mounts /sys read-write, so udevd starts,
      # has no devices to manage, and logs a failed worker for every event.
      systemd.suppressedSystemUnits = [
        "systemd-udevd.service"
        "systemd-udevd-control.socket"
        "systemd-udevd-kernel.socket"
        "systemd-udevd-varlink.socket"
      ];

      # The release this artifact family first shipped with. New containers have
      # no pre-existing state, so they start at the current release rather than
      # inheriting the VMs' 2020-era install date.
      system.stateVersion = "26.05";
    };

  # What the -dev variant adds: nix with the fleet's settings (merged in by
  # nix-settings.nix and workarounds.nix) and the rebuild tools.
  flake.modules.nixos.containerDev = {
    nix.enable = true;
    systemd.services.register-nix-paths.enable = true;
    system.disableInstallerTools = false;
    system.switch.enable = true;
  };

  # Exposed as flake lib so the eval tests can assert on the composed image
  # config (it is not a nixosConfiguration).
  flake.lib.containerSystem = system: containerSystemWith system [ ];
  flake.lib.containerDevSystem =
    system: containerSystemWith system [ config.flake.modules.nixos.containerDev ];

  perSystem =
    { system, ... }:
    inputs.nixpkgs.lib.optionalAttrs (inputs.nixpkgs.lib.hasSuffix "linux" system) (
      let
        # The three outputs of one container system: the rootfs tarball, the
        # system itself, and the OCI archive.
        images =
          name: containerSystem:
          let
            inherit (containerSystem) pkgs;
            inherit (containerSystem.config.system.build) toplevel;

            # dockerTools has no OCI-layout output, so the image is produced as
            # a Docker archive and converted below. Streaming it keeps that
            # intermediate out of the store: only the OCI archive is written
            # there, rather than two copies of the image per build.
            streamDockerArchive = pkgs.dockerTools.streamLayeredImage {
              inherit name;
              tag = "latest";
              contents = [ toplevel ];
              config.Cmd = [ "${toplevel}/init" ];
              # Where the image has nix, register the closure in its nix
              # database. Without it nix sees every store path as invalid, and
              # the weekly nix-gc would delete the running system.
              includeNixDB = containerSystem.config.nix.enable;
              # The system closure brings /etc in as a store symlink, but the
              # runtime writes resolv.conf there before handing over to /init,
              # and NixOS activation builds the real /etc at boot anyway. Swap
              # it for a directory, along with the mount points a container
              # needs -- the same preparation upstream's tarball does.
              extraCommands = ''
                rm etc
                mkdir -p proc sys dev etc
              '';
            };
          in
          {
            ${name} = containerSystem.config.system.build.tarball;

            # The system inside both images, as a target whose closure is what
            # the images contain: the archives themselves reference no store
            # paths.
            "${name}-system" = toplevel;

            "${name}-oci" = pkgs.runCommand "${name}-oci" { nativeBuildInputs = [ pkgs.skopeo ]; } ''
              ${streamDockerArchive} > image.tar

              # skopeo puts its scratch space in /var/tmp, which the build
              # sandbox does not have, so point it at the build directory.
              skopeo --insecure-policy --tmpdir "$NIX_BUILD_TOP" \
                copy docker-archive:image.tar \
                oci-archive:$out:${name}:latest
            '';
          };
      in
      {
        packages =
          images "container-server" (config.flake.lib.containerSystem system)
          // images "container-server-dev" (config.flake.lib.containerDevSystem system);
      }
    );
}
