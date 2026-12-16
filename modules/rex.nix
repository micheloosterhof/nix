# ABOUTME: Personal Rex server for mich on every server host and on dev, over
# ABOUTME: SSH only (local 0600 Unix socket, no direct network or Tailscale listeners).
# ABOUTME: On the Mac, the rex command only.
{ inputs, ... }:
let
  # modules/terminfo.nix installs xterm-rex on every host and
  # users/mich/home-manager.nix already sets the TERM=xterm-256color
  # fallback for non-fleet hosts, so skip the module's duplicates.
  home = {
    imports = [ inputs.rex.homeManagerModules.default ];
    programs.rex.terminfo = false;
    programs.rex.sshGuard = false;
  };

  shared = {
    # Keep mich's systemd user manager (and therefore the personal rex server)
    # running at boot and across SSH disconnects/logouts.
    users.users.mich.linger = true;

    home-manager.users.mich = {
      imports = [ home ];

      # Personal Rex server as a systemd user unit; clients connect over SSH
      # (ssh://mich@<host>) using normal SSH keys. No extraListen / Tailscale.
      services.rex.enable = true;
    };
  };
in
{
  flake.modules.nixos.server = shared;

  # Composed into a single host that is not a server (dev).
  flake.modules.nixos.rex = shared;

  # Rex.app runs the server on macOS; this puts the rex command on PATH.
  flake.modules.darwin.base.home-manager.users.mich = {
    imports = [ home ];
    programs.rex.enable = true;
  };
}
