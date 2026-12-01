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
      # Keep NixOS's ETM MAC defaults first, and append hmac-sha2-256 so
      # clients like Rex (which don't advertise -etm MACs) can complete
      # KEXINIT and negotiate AEAD aes256-gcm@openssh.com.
      settings.Macs = [
        "hmac-sha2-512-etm@openssh.com"
        "hmac-sha2-256-etm@openssh.com"
        "umac-128-etm@openssh.com"
        "hmac-sha2-256"
      ];
      # The only host key sshd generates and offers; sops decrypts with the
      # same key (secrets.nix).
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
