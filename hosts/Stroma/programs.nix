{
  config,
  inputs,
  pkgs,
  ...
}: {
  environment.systemPackages = with pkgs; [
    m-cli
    mas
    secretive
    the-unarchiver
  ];

  nix-homebrew.taps."saffsanity/homebrew-sill" = inputs.homebrew-sill;

  homebrew = {
    enable = true;
    casks = [
      "legcord"
      # The cask is auto_updates; greedy lets Homebrew upgrade it when the
      # homebrew-sill input moves.
      {
        name = "saffsanity/sill/sill";
        greedy = true;
      }
    ];
  };

  programs.chromium = {
    enable = true;
    package = pkgs.ungoogled-chromium;
    extensions = let
      cookiesTxtLocally = "cclelndahbckbenkjhflpdbgdldlbecc";
      ublockOrigin = "cjpalhdlnbpafiamejdnhcphjbkeiagm";
      reactDevTools = "fmkadmapgofadopljbjfkapdkoienihi";
    in [cookiesTxtLocally ublockOrigin reactDevTools];
  };

  programs.cmux = {
    enable = true;
    enableDefaults = true;
  };

  programs.codexbar = {
    enable = true;
    startOnActivation = true;
  };

  programs.daisydisk = {
    enable = true;
  };

  programs.fastscripts = {
    enable = true;
    startOnActivation = true;
  };
  rc.darwin.defaults.fastscripts = true;

  # The GoodLinks API, on the tailnet at stroma:9429 for the goodlinks MCP
  # server on glyph. The address is Stroma's Tailscale IPv4.
  programs.goodlinks = {
    enable = true;
    api.enable = true;
    keepRunning = true;
    api.forward = {
      enable = true;
      address = "100.122.26.71";
    };
  };

  programs.iina = {
    enable = true;
  };

  programs.little-snitch = {
    enable = true;
  };

  programs.meetingbar = {
    enable = true;
    startOnActivation = true;
  };

  programs.netnewswire = {
    enable = true;
  };

  programs.obsidian = {
    enable = true;
  };

  programs.popclip = {
    enable = true;
    startOnActivation = true;
  };

  programs.postico = {
    enable = true;
  };

  programs.roon = {
    enable = true;
  };

  programs.ykding.enable = true;

  programs.scroll-reverser = {
    enable = true;
    startOnActivation = true;
  };

  programs.slack = {
    enable = true;
  };

  programs.soundsource = {
    enable = true;
    startOnActivation = true;
  };

  programs.t3-code = {
    enable = true;
    enableDefaults = true;
  };

  programs.things = {
    enable = true;
  };

  programs.zed = {
    enable = true;
    enableDefaults = true;
  };
}
