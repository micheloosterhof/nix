# ABOUTME: Antigravity CLI's home config: the shared rules linked as GEMINI.md,
# ABOUTME: authored settings merged into its settings.json, and optional daemons.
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
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;

  # Remote Control from the web and phone. `agy remote-control start`
  # registers the machine (once, by hand) and writes its own login item with
  # a fixed store path; this runs the same daemon from the current package
  # instead. The daemon is also the shared CLI server that interactive
  # sessions attach to, and it signs in with the registration, which the
  # service managers can read where `agy server run` finds no sign-in
  # (helium). It runs through a login zsh so agent shell commands get the
  # same PATH as a terminal; launchd's and systemd's own PATH lack the nix
  # profiles.
  serve = "exec ${lib.getExe' pkgs.antigravity-cli "agy"} remote-control serve";
  # `start` deletes any unit named agy-remote-control, the name of an old
  # agy installer's service, so this one is named differently.
  name = "antigravity-remote-control";
in
{
  options.my.antigravity.settings = lib.mkOption {
    type = jsonFormat.type;
    default = { };
    description = "Authored Antigravity CLI settings fragment merged into settings.json.";
  };

  options.my.antigravity.daemons = lib.mkEnableOption ''
    agy Remote Control at login, which also serves the shared CLI server, so
    conversations outlive the terminal they started in and the machine shows
    up on the web and phone'';

  config = lib.mkMerge [
    {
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
    }

    (lib.mkIf config.my.antigravity.daemons {
      # Interactive `agy` sessions attach to the daemon's shared server;
      # "attach" rather than "auto-start" so only the service manager starts
      # a server.
      my.antigravity.settings.sharedServer = "attach";

      # KeepAlive restarts it only after a non-zero exit, so a clean stop
      # stays stopped.
      launchd.agents.${name} = lib.mkIf isDarwin {
        enable = true;
        config = {
          ProgramArguments = [
            "/bin/zsh"
            "-lc"
            serve
          ];
          RunAtLoad = true;
          KeepAlive.SuccessfulExit = false;
          StandardOutPath = "${homeDir}/Library/Logs/antigravity-cli-daemon.log";
          StandardErrorPath = "${homeDir}/Library/Logs/antigravity-cli-daemon.log";
        };
      };

      # Linger keeps mich's user manager, and this, running without a login.
      # Exit 3 means not signed in or not registered, which a restart can't
      # fix.
      systemd.user.services.${name} = lib.mkIf isLinux {
        Unit.Description = "agy Remote Control and shared CLI server";
        Service = {
          ExecStart = "${lib.getExe pkgs.zsh} -lc ${lib.escapeShellArg serve}";
          Restart = "on-failure";
          RestartSec = 30;
          RestartPreventExitStatus = 3;
        };
        Install.WantedBy = [ "default.target" ];
      };
    })
  ];
}
