# ABOUTME: Key-only OpenSSH on VMs and servers: no passwords, no root login.
# ABOUTME: keys/ authorizes mich + root (users/mich/nixos.nix); tailscale
# exposes sshd to the whole tailnet, so key-only matters even where the
# firewall is off (the VMs). hardening.nix adds further sshd restrictions.
{ ... }:
let
  shared = {
    services.openssh = {
      enable = true;
      settings.PasswordAuthentication = false;
      settings.PermitRootLogin = "no";
      # Keys come only from nix (/etc/ssh/authorized_keys.d), so a key
      # dropped into ~/.ssh/authorized_keys by a process running as mich
      # grants no login.
      authorizedKeysInHomedir = false;
      # Post-quantum hybrid key exchange only (no classical 256-bit ECC / DH
      # fallback, per Dec 2026 NSA/CNSA guidance against HNDL).
      settings.KexAlgorithms = [
        "mlkem768x25519-sha256"
        "mlkem768nistp256-sha256"
        "sntrup761x25519-sha512"
        "sntrup761x25519-sha512@openssh.com"
      ];
      # Post-quantum hybrid host key (OpenSSH 10.6+) plus RSA-4096 as the
      # transitional stopgap for clients without ML-DSA support yet.
      hostKeys = [
        {
          path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
          type = "mldsa44-ed25519";
        }
        {
          path = "/etc/ssh/ssh_host_rsa_key";
          type = "rsa";
          bits = 4096;
        }
      ];
    };
  };
in
{
  flake.modules.nixos.vm = shared;
  flake.modules.nixos.server = shared;
}
