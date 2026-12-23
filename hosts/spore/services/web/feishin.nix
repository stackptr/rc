{
  services.feishin = {
    enable = true;
    domain = "music.zx.dev";
    settings = {
      ANALYTICS_DISABLED = "true";
      SERVER_NAME = "glyph";
      SERVER_TYPE = "navidrome";
      SERVER_URL = "https://music.zx.dev";
      SERVER_LOCK = "true";
    };
    nginx = {
      enable = true;
      virtualHost = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations."~ ^/(app|auth|api|rest|share|backgrounds|ping)(/|$)".proxyPass = "http://glyph.note-iwato.ts.net:4533";
        # Navidrome's own login, limited like the others in ./default.nix.
        # Subsonic clients send credentials with every /rest request, so those
        # can't be limited without breaking playback.
        locations."= /auth/login" = {
          proxyPass = "http://glyph.note-iwato.ts.net:4533";
          extraConfig = "limit_req zone=login burst=10 nodelay;";
        };
      };
    };
  };
}
