# ABOUTME: Antigravity CLI's home config: the shared rules linked as GEMINI.md,
# ABOUTME: and authored permissions merged into its settings.json.
{
  config,
  lib,
  pkgs,
  ...
}:

{
  home.file.".gemini/config/GEMINI.md".source = ../agents/AGENTS.md;

  # Antigravity CLI writes ~/.gemini/antigravity-cli/settings.json itself
  # (model choice, interactive Always Allow grants). Union permissions.allow
  # so interactive grants survive rebuilds while keeping Nix store/profile
  # paths readable inside the terminal sandbox; permissions.deny stays
  # authoritative.
  home.activation.antigravitySettings =
    let
      homeDir = config.home.homeDirectory;
      settingsFragment = pkgs.writeText "antigravity-settings.json" (
        builtins.toJSON {
          permissions = {
            allow = [
              "read_file(/nix/store/*)"
              "read_file(/nix/var/nix/profiles/*)"
              "read_file(/run/current-system/*)"
              "read_file(/etc/profiles/per-user/${config.home.username}/*)"
              "read_file(${homeDir}/.local/state/nix/*)"
            ]
            ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
              "read_file(/opt/homebrew/*)"
            ];
            deny = [
              "read_file(${homeDir}/.ssh/*)"
              "read_file(${homeDir}/.aws/*)"
              "read_file(${homeDir}/.gnupg/*)"
              "read_file(**/.env*)"
              "command(nc)"
              "command(regex:(curl|wget).*\\|\\s*(ba|z)?sh)"
            ];
          };
        }
      );
    in
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run env PATH=${lib.makeBinPath [ pkgs.jq ]}:$PATH bash ${../agents/merge-settings.sh} \
        --union permissions.allow \
        ${settingsFragment} "$HOME/.gemini/antigravity-cli/settings.json"
    '';
}
