{config, ...}: let
  port = 8084;
  # WireGuard authenticates a tailnet packet's source address, so a tailnet
  # /32 names one machine
  inherit (import ../tailnet.nix) spore;
in {
  services.freshrss = {
    enable = true;
    baseUrl = "https://rss.zx.dev";
    virtualHost = "rss.zx.dev";
    defaultUser = "corey";
    # spore puts rss.zx.dev behind Pocket ID and passes the username as
    # Remote-User; FreshRSS trusts it only from TRUSTED_PROXY below.
    authType = "http_auth";
    # NetNewsWire uses the Google Reader API with a per-user API password set in
    # FreshRSS's profile settings, not the login password.
    api.enable = true;
    database = {
      type = "pgsql";
      host = "/run/postgresql"; # socket; port stays null
      user = "freshrss";
      name = "freshrss";
    };
  };

  # Reachable only over the tailnet; spore proxies rss.zx.dev to it. Both
  # address families, since MagicDNS resolves glyph to IPv4 and IPv6.
  services.nginx.virtualHosts."rss.zx.dev".listen = [
    {
      addr = "0.0.0.0";
      inherit port;
    }
    {
      addr = "[::]";
      inherit port;
    }
  ];
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [port];

  # Replaces FreshRSS's trusted_sources (loopback by default). Only spore:
  # any source listed here can send Remote-User and log in as anyone, with
  # no Pocket ID in between. The Reader API (Reeder, the MCP servers) takes
  # its own token and doesn't need this.
  services.phpfpm.pools.${config.services.freshrss.pool}.phpEnv.TRUSTED_PROXY = "${spore.v4}/32 ${spore.v6}/128";

  # The module doesn't order its setup unit after a local database. The
  # target, not postgresql.service: ensureDatabases and ensureUsers run in
  # postgresql-setup.service.
  systemd.services.freshrss-config = {
    after = ["postgresql.target"];
    requires = ["postgresql.target"];
    # Refresh feeds on every updater run (every 5 minutes) rather than the
    # default hour; the UI won't go below 20 minutes, the CLI has no floor.
    # FreshRSS skips a feed while time() <= lastUpdate + ttl; lastUpdate can
    # land seconds after the run starts, so 300 could skip every other run.
    # With http_auth the user only exists after the first login.
    postStart = let
      inherit (config.services.freshrss) dataDir defaultUser;
    in ''
      if [ -d ${dataDir}/users/${defaultUser} ]; then
        ./cli/update-user.php --user ${defaultUser} --feed-ttl-default 240
      fi
    '';
  };
}
