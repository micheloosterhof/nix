# ABOUTME: Personal Rex server for mich on every server host, over SSH only
# ABOUTME: (local 0600 Unix socket, no direct network or Tailscale listeners).
{ inputs, ... }:
{
  flake.modules.nixos.server = {
    # Keep mich's systemd user manager (and therefore the personal rex server)
    # running at boot and across SSH disconnects/logouts.
    users.users.mich.linger = true;

    home-manager.users.mich = {
      imports = [ inputs.rex.homeManagerModules.default ];

      # Personal Rex server as a systemd user unit; clients connect over SSH
      # (ssh://mich@<host>) using normal SSH keys. No extraListen / Tailscale.
      services.rex.enable = true;

      # modules/terminfo.nix installs xterm-rex system-wide and
      # users/mich/home-manager.nix already sets the TERM=xterm-256color
      # fallback for non-fleet hosts, so skip the module's duplicates.
      programs.rex.terminfo = false;
      programs.rex.sshGuard = false;
    };
  };
}
