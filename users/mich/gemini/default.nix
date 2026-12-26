# ABOUTME: Antigravity CLI's home config: the shared rules linked as GEMINI.md,
# ABOUTME: and authored permissions merged into its settings.json.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  homeDir = config.home.homeDirectory;
  jsonFormat = pkgs.formats.json { };
  settingsFragment = jsonFormat.generate "antigravity-settings.json" config.my.antigravity.settings;
in
{
  options.my.antigravity.settings = lib.mkOption {
    type = jsonFormat.type;
    default = { };
    description = "Authored Antigravity CLI settings fragment merged into settings.json.";
  };

  config = {
    # Commands run in the terminal sandbox outside auto mode as well; auto
    # mode turns it on by itself.
    my.antigravity.settings.enableTerminalSandbox = true;
    my.antigravity.settings.showFeedbackSurvey = false;

    my.antigravity.settings.permissions = {
      # Antigravity's read_file rules take bare absolute directory paths
      # (recursive by default) and mount them read-only in the terminal
      # sandbox.
      allow = [
        "read_file(/nix/store)"
        "read_file(/nix/var/nix/profiles)"
        "read_file(/run/current-system)"
        "read_file(/etc/profiles/per-user/${config.home.username})"
        "read_file(${homeDir}/.local/state/nix)"
        "read_file(${homeDir}/.nix-profile)"
        "read_file(${homeDir}/.bin)"
      ]
      ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
        "read_file(/opt/homebrew)"
      ];
      # The sandbox blocks .env and outbound network by default. Deny secret
      # directories explicitly so outside-workspace read_file in auto mode
      # cannot read them either.
      deny = [
        "read_file(${homeDir}/.ssh)"
        "read_file(${homeDir}/.aws)"
        "read_file(${homeDir}/.gnupg)"
        "command(nc)"
      ];
    };

    home.file.".gemini/config/GEMINI.md".source = ../agents/AGENTS.md;

    # Antigravity CLI writes ~/.gemini/antigravity-cli/settings.json itself
    # (model choice, interactive Always Allow grants). Union permissions.allow
    # so interactive grants survive rebuilds while keeping Nix store/profile
    # paths readable inside the terminal sandbox; permissions.deny stays
    # authoritative.
    home.activation.antigravitySettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run env PATH=${lib.makeBinPath [ pkgs.jq ]}:$PATH bash ${../agents/merge-settings.sh} \
        --union permissions.allow \
        ${settingsFragment} "$HOME/.gemini/antigravity-cli/settings.json"
    '';
  };
}
