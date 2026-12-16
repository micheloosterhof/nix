{ pkgs, ... }:

{
  system.primaryUser = "mich";

  # Caps Lock acts as Control.
  system.keyboard = {
    enableKeyMapping = true;
    remapCapsLockToControl = true;
  };

  system.defaults = {
    # Disable smart quote/dash substitution (mangles code and config).
    NSGlobalDomain = {
      NSAutomaticQuoteSubstitutionEnabled = false;
      NSAutomaticDashSubstitutionEnabled = false;
      # No auto-capitalization, and no period on double space.
      NSAutomaticCapitalizationEnabled = false;
      NSAutomaticPeriodSubstitutionEnabled = false;
      # No spelling autocorrection.
      NSAutomaticSpellingCorrectionEnabled = false;
      # Save new documents to local disk, not iCloud, by default.
      NSDocumentSaveNewDocumentsToCloud = false;
      # Force 24-hour clock display regardless of region.
      AppleICUForce24HourTime = true;
      # Default save and print dialogs to their expanded layout.
      NSNavPanelExpandedStateForSaveMode = true;
      PMPrintingExpandedStateForPrint = true;
    };

    # Menu-bar clock is a separate domain; AppleICUForce24HourTime does not
    # drive it. Show 24-hour time without AM/PM.
    menuExtraClock = {
      Show24Hour = true;
      ShowAMPM = false;
    };

    # Finder: show all extensions + hidden files, path/status bars, list view.
    finder = {
      AppleShowAllExtensions = true;
      AppleShowAllFiles = true;
      ShowPathbar = true;
      ShowStatusBar = true;
      FXEnableExtensionChangeWarning = false;
      FXPreferredViewStyle = "Nlsv";
      _FXSortFoldersFirst = true;
      FXDefaultSearchScope = "SCcf"; # search current folder, not whole Mac
      _FXShowPosixPathInTitle = true;
    };

    # Keep Spaces in their assigned order (no most-recently-used reshuffle)
    # and drop the recent-apps section from the Dock.
    dock = {
      mru-spaces = false;
      show-recents = false;
    };

    # Warning banner shown on the login window.
    loginwindow.LoginwindowText = "Unauthorized access to this machine is prohibited.  Use of this system is limited to authorized individuals only.  All activity is monitored.";

    # No guest account on the login window.
    loginwindow.GuestEnabled = false;

    # No drop shadow around captured windows.
    screencapture.disable-shadow = true;

    # Auto-install minor macOS updates (point releases). Major version
    # upgrades stay manual; no key here triggers them.
    SoftwareUpdate.AutomaticallyInstallMacOSUpdates = true;

    # English UI with Netherlands region formatting (metric, DD-MM-YYYY,
    # Monday-start weeks), currency shown in SGD. Set via CustomUserPreferences
    # because nix-darwin has no typed NSGlobalDomain.AppleLocale option.
    CustomUserPreferences.NSGlobalDomain.AppleLocale = "en_NL@currency=SGD";

    # Don't litter .DS_Store files on network shares or USB volumes.
    CustomUserPreferences."com.apple.desktopservices" = {
      DSDontWriteNetworkStores = true;
      DSDontWriteUSBStores = true;
    };

    # Don't open Photos when a phone or camera is plugged in.
    CustomUserPreferences."com.apple.ImageCapture".disableHotPlug = true;

    # Quit the printer app automatically once print jobs finish.
    CustomUserPreferences."com.apple.print.PrintingPrefs"."Quit When Finished" = true;

    # Siri is unused on this machine; keep the assistant off.
    CustomUserPreferences."com.apple.assistant.support"."Assistant Enabled" = false;

    # Don't sync Siri knowledge (app usage, Bluetooth, intents in knowledgeC.db)
    # with iCloud: that sync copies the phone's commute, travel and messaging
    # history onto this Mac and this Mac's usage onto every other device.
    CustomUserPreferences."com.apple.assistant.backedup"."Cloud Sync Enabled" = false;

    # No Apple personalized advertising, and no advertising identifier for
    # apps to track with.
    CustomUserPreferences."com.apple.AdLib" = {
      allowApplePersonalizedAdvertising = false;
      allowIdentifierForAdvertising = false;
      forceLimitAdTracking = true;
    };

    # Clicking the wallpaper does not sweep all windows aside to show the
    # desktop.
    CustomUserPreferences."com.apple.WindowManager".EnableStandardClickToShowDesktop = false;

    # No "quit unexpectedly" dialog after an app crash.
    CustomUserPreferences."com.apple.CrashReporter".DialogType = "none";

    # Chrome policy. Chrome reads its own defaults domain as recommended-level
    # policy (no MDM needed): each key sets the default but stays changeable
    # in Chrome's settings. Only keys that support the recommended level
    # belong here; mandatory-only policies are ignored at this level.
    CustomUserPreferences."com.google.Chrome" = {
      MetricsReportingEnabled = false; # usage stats to Google
      AutofillCreditCardEnabled = false; # Bitwarden is the card store
      PasswordManagerEnabled = false; # Bitwarden is the password store
      NetworkPredictionOptions = 2; # no DNS prefetch/preconnect on hover
    };

    # Check for, download, and install minor + security updates automatically.
    CustomUserPreferences."com.apple.SoftwareUpdate" = {
      AutomaticCheckEnabled = true;
      AutomaticDownload = true;
      CriticalUpdateInstall = true;
      ConfigDataInstall = true;
    };
  };

  # Idle sleep timers. systemsetup applies these to every power source, and
  # neon is almost always on mains, so these are the mains values: screen and
  # disks sleep after 10 idle minutes, the machine itself never idle-sleeps
  # (closing the lid still sleeps it).
  power.sleep = {
    display = 10;
    harddisk = 10;
    computer = "never";
  };

  fonts.packages = [
    pkgs.atkinson-hyperlegible
    pkgs.atkinson-hyperlegible-next
    pkgs.atkinson-hyperlegible-mono
    pkgs.b612
    pkgs.jetbrains-mono
    pkgs.julia-mono
    pkgs.nerd-fonts.symbols-only
  ];

  # Snapshot of `brew leaves` / `brew list --cask` / `brew tap` on 2026-05-11.
  #
  # onActivation.cleanup controls what darwin-rebuild does with brew state
  # not declared here:
  #   "none"      -- only install missing items; leave everything else alone.
  #                  Ad-hoc `brew install` survives. (current setting)
  #   "uninstall" -- declarative-strict; anything not listed is uninstalled.
  #                  Flip to this once the lists below are exhaustive.
  #   "zap"       -- like "uninstall" but also deletes config/data dirs.
  homebrew = {
    enable = true;
    onActivation.cleanup = "none";

    taps = [
      "darrylmorley/whatcable"
    ];

    brews = [
      # CLI only; the whatcable cask would add the menu bar app as well.
      "darrylmorley/whatcable/whatcable-cli"
      "mas"
    ];

    masApps = {
      "Apple Configurator" = 1037126344;
      "OmniFocus" = 1346203938;
      "TestFlight" = 899247664;
      "Windows App" = 1295203466;
      "Xcode" = 497799835;
    };

    casks = [
      "bitwarden"
      "blackhole-2ch"
      "bruno"
      "calibre"
      "db-browser-for-sqlite"
      "discord"
      "docker-desktop"
      "firefox"
      "ghostty"
      "google-chrome"
      "google-drive"
      "hammerspoon"
      "imageoptim"
      "knockknock"
      "lulu"
      "obs"
      "plex"
      # GUI for podman. Its "Apple container" extension (Extensions >
      # Catalog) also lists the containers of Apple's `container` runtime.
      "podman-desktop"
      "plex-media-server"
      # Rex.app, plus the `rex` command and its shell completions, linked
      # from the app bundle so the CLI and the app are one version.
      "rex-app"
      "signal"
      "slack"
      "spotify"
      "steam"
      "tailscale-app"
      "vlc"
      "whatsapp"
      "wireshark-app"
      "yubico-authenticator"
    ];
  };

  # Outside this manifest: Apple's `container` CLI (one lightweight VM per
  # container) is installed from its signed pkg into /usr/local/bin; manage
  # it with the update-container.sh / uninstall-container.sh scripts there.
  # No brew cask exists; the nixpkgs lag that keeps it out of nix is in
  # workarounds.nix.
}
