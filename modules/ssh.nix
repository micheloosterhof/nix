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
      # Host key sshd generates and offers; sops also decrypts with this key
      # (secrets.nix) until migrated to native age1pq1... identities.
      # Hosts migrating to post-quantum SSH merge mldsa44-ed25519 alongside.
      hostKeys = [
        {
          path = "/etc/ssh/ssh_host_ed25519_key";
          type = "ed25519";
        }
      ];
    };
  };
in
{
  flake.modules.nixos.vm = shared;
  flake.modules.nixos.server = shared;
}
