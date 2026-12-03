# ABOUTME: Secrets for every host via sops-nix: encrypted files in secrets/,
# ABOUTME: decrypted at activation with the host's native PQ age identity.
#
# Recipients (.sops.yaml): native post-quantum age keys (age1pq1...,
# ML-KEM-768+X25519) only — ssh-to-age (X25519) and age1se1 (P-256) are
# non-PQ. Each host keeps its key at /var/lib/sops-nix/key.txt (0600, root).
# CI never decrypts — encrypted files evaluate fine.
{ inputs, ... }:
let
  # Native PQ age key per host (generated with `age-keygen -pq`), replacing
  # ssh-to-age which only supports non-PQ Ed25519/X25519 SSH host keys.
  hostKeyIdentity = {
    sops.age.keyFile = "/var/lib/sops-nix/key.txt";
    sops.age.sshKeyPaths = [ ];
  };

  # System profile rather than home.packages: `make secrets/restore` unpacks
  # ~/.ssh and ~/.gnupg onto a machine whose user environment doesn't exist
  # yet, so the tool that decrypts the archive has to be there before
  # home-manager has ever run.
  packages =
    { pkgs, ... }:
    {
      environment.systemPackages = with pkgs; [
        age
        sops
        ssh-to-age
      ];
    };
in
{
  flake.modules.nixos.base = {
    imports = [
      inputs.sops-nix.nixosModules.sops
      hostKeyIdentity
      packages
    ];
  };
  flake.modules.darwin.base = {
    imports = [
      inputs.sops-nix.darwinModules.sops
      hostKeyIdentity
      packages
      # Editing happens on the Mac: the Secure Enclave plugin must be on PATH
      # for sops to encrypt to / decrypt with the age1se recipient, and the
      # fido2 plugin for recovery decryption with the YubiKeys (keys/*.identity).
      (
        { pkgs, ... }:
        {
          environment.systemPackages = [
            pkgs.age-plugin-se
            pkgs.age-plugin-fido2-hmac
            pkgs.age-plugin-yubikey
          ];
        }
      )
    ];
  };
}
