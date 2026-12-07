{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  cfg = config.rc.darwin.defaults;
in {
  options.rc.darwin.defaults = {
    fonts = mkEnableOption "Font defaults";

    homebrew = mkEnableOption "Homebrew defaults";

    fastscripts = mkEnableOption "FastScripts default userscripts";

    security = mkEnableOption "Security defaults";

    system = mkEnableOption "System defaults";
  };

  config = {
    fonts.packages = mkIf cfg.fonts [
      pkgs.nerd-fonts.meslo-lg # Supplies MesloLGSDZ: Line Gap Small, Dotted Zero
    ];

    homebrew = mkIf cfg.homebrew {
      onActivation = {
        cleanup = "zap";
        upgrade = true;
        # `mas upgrade` waits for a running app to quit, which hangs activation
        # over SSH. The App Store's own automatic updates upgrade these apps
        # instead, and a new masApps entry needs `mas get <id>` once per Mac.
        # Cleanup still keeps every listed app.
        extraEnv.HOMEBREW_BUNDLE_MAS_SKIP = toString (builtins.attrValues config.homebrew.masApps);
      };
      taps = builtins.attrNames config.nix-homebrew.taps; # See: zhaofengli/nix-homebrew#5
      # N.B.: Cleanup uninstalls every App Store app not listed here, however it
      # was installed (Homebrew/brew#22450)
      # TestFlight betas (ID 0 in `mas list`) are skipped, so they can stay manual
      # installs.
      masApps = {
        "Copilot" = 1447330651;
        "Folder Quick Look" = 6753110395;
        "GoodLinks" = 1474335294;
        "Hand Mirror" = 1502839586;
        "Kagi for Safari" = 1622835804;
        "Litterbox" = 6805719216;
        "Mapper" = 1589391989;
        "Mela" = 1568924476;
        "Noir" = 1592917505;
        "Numbers" = 361304891;
        "Obsidian Web Clipper" = 6720708363;
        "Pages" = 361309726;
        "Paku" = 1534130193;
        "Parcel" = 375589283;
        "Pixea" = 1507782672;
        "Play" = 1596506190;
        "TestFlight" = 899247664;
        "Timery" = 1425368544;
        "Tot" = 1491071483;
        "wBlock" = 6746388723;
      };
    };

    programs.fastscripts = mkIf cfg.fastscripts {
      userScripts = {
        SafariQuitWithConfirmation = {
          source = pkgs.writeText "safari-quit-with-confirmation.applescript" (builtins.readFile ./fastscripts/safari-quit-with-confirmation.applescript);
          target = "Applications/Safari/Quit With Confirmation.applescript";
        };
      };
      plistFile = pkgs.writeText "fastscripts-keybindings.plist" (builtins.readFile ./fastscripts/keybindings.plist);
    };

    security.pam.services.sudo_local = mkIf cfg.security {
      reattach = true;
      touchIdAuth = true;
    };

    system.defaults = mkIf cfg.system {
      ".GlobalPreferences"."com.apple.mouse.scaling" = 1.5;
      LaunchServices.LSQuarantine = false;
      NSGlobalDomain = {
        AppleScrollerPagingBehavior = true; # Jump to spot on scroll bar when clicked
        NSAutomaticCapitalizationEnabled = false;
        NSAutomaticDashSubstitutionEnabled = false;
        NSAutomaticPeriodSubstitutionEnabled = false;
        NSAutomaticQuoteSubstitutionEnabled = false; # Disable smart quoting
        NSAutomaticSpellingCorrectionEnabled = false;
        "com.apple.springing.enabled" = true;
        "com.apple.springing.delay" = 0.5;
        "com.apple.trackpad.scaling" = 1.0;

        # Always use expanded save panel
        NSNavPanelExpandedStateForSaveMode = true;
        NSNavPanelExpandedStateForSaveMode2 = true;

        # Quickly repeat keys when held
        InitialKeyRepeat = 15;
        KeyRepeat = 2;
      };

      dock = {
        appswitcher-all-displays = false;
        autohide = false;
        mineffect = "scale";
        minimize-to-application = false;
        mru-spaces = false;
        orientation = "bottom";
        show-process-indicators = false;
        showhidden = false;
        show-recents = false;
        static-only = false;
        magnification = true;
        tilesize = 42;
        largesize = 86;
        persistent-apps =
          [
            "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
            "/System/Applications/Mail.app"
          ]
          ++ optional config.programs.zed.enable "/Applications/Zed.app"
          ++ optional config.programs.cmux.enable "/Applications/cmux.app"
          ++ optional config.programs.t3-code.enable "/Applications/T3 Code (Beta).app"
          ++ optional config.programs.netnewswire.enable "/Applications/NetNewsWire.app"
          ++ [
            "/Applications/NaviBeat.app" # TestFlight beta, installed by hand
            "/System/Applications/Calendar.app"
            "/System/Applications/Reminders.app"
          ]
          ++ optional config.programs.obsidian.enable "/Applications/Obsidian.app"
          ++ optional config.programs.things.enable "/Applications/Things3.app"
          ++ ["/System/Applications/Messages.app"]
          ++ optional config.programs.slack.enable "/Applications/Slack.app";

        # Disable hot corners
        wvous-tl-corner = 1;
        wvous-bl-corner = 1;
        wvous-tr-corner = 1;
        wvous-br-corner = 1;
      };
      finder = {
        AppleShowAllFiles = false;
        ShowStatusBar = false;
        ShowPathbar = false;
        FXDefaultSearchScope = "SCcf"; # Search current folder first when searching
        FXPreferredViewStyle = "Nlsv"; # Prefer list view
        AppleShowAllExtensions = true;
        FXEnableExtensionChangeWarning = false; # Do not warn when changing file extensions
      };
      menuExtraClock = {
        ShowAMPM = true;
        ShowDayOfWeek = false;
        ShowDate = 0; # Show full date
      };
      screencapture.location = "~/Downloads";
      trackpad = {
        Clicking = true; # tap to click
        Dragging = true; # tap to drag
        TrackpadThreeFingerDrag = true;
      };

      CustomUserPreferences = {
        "com.apple.desktopservices" = {
          DSDontWriteNetworkStores = true;
        };

        # N.B.: Terminal requires Full Disk Access to apply Safari defaults
        "com.apple.Safari" = {
          AutoOpenSafeDownloads = false; # Prevent opening "safe" files automatically
          ShowFullURLInSmartSearchField = false;
          "ShowFavoritesBar-v2" = false;
          IncludeDevelopMenu = true;
          WebKitDeveloperExtrasEnabledPreferenceKey = true;
        };
      };
    };
  };
}
