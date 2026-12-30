# Web services and nginx configuration
{
  config,
  options,
  pkgs,
  lib,
  ...
}: let
  # A login endpoint of a site without Pocket ID in front, limited per client
  # address by the `login` zone. The app still checks the password; this
  # only stops it being guessed at speed.
  rateLimitedLogin = proxyPass: {
    inherit proxyPass;
    extraConfig = "limit_req zone=login burst=10 nodelay;";
  };
in {
  imports = [
    ./auth.nix
    ./feishin.nix
    ./irc-proxy.nix
    ./nginx2root.nix
    ./srv.nix
  ];

  age.secrets.cloudflare-dns.file = ../../secrets/cloudflare-dns.age;
  age.secrets.docs-htpasswd = {
    file = ../../secrets/docs-htpasswd.age;
    owner = "nginx";
    mode = "400";
  };
  # proxy_set_header Authorization "Basic <TUNARR_BASIC_AUTH_USER:PASSWORD>";
  # from glyph's tunarr-env, so change them together
  age.secrets.tunarr-proxy-auth = {
    file = ../../secrets/tunarr-proxy-auth.age;
    owner = "nginx";
    mode = "400";
  };
  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;
    recommendedGzipSettings = true;
    # Access logs go to journald as JSON so Alloy ships them to Loki as
    # {app="nginx_access"}. `vhost` avoids clashing with Loki's `host` label.
    # Writing to the journal socket directly keeps them out of /var/log/nginx.
    commonHttpConfig = ''
      log_format json_access escape=json '{'
        '"vhost":"$host",'
        '"method":"$request_method",'
        '"uri":"$request_uri",'
        '"status":$status,'
        '"bytes":$body_bytes_sent,'
        '"request_time":$request_time,'
        '"upstream_time":"$upstream_response_time",'
        '"upstream_status":"$upstream_status",'
        '"remote_addr":"$remote_addr",'
        '"referer":"$http_referer",'
        '"user_agent":"$http_user_agent",'
        '"protocol":"$server_protocol"'
      '}';
      access_log syslog:server=unix:/run/systemd/journal/dev-log,tag=nginx_access,nohostname json_access;

      # 10 login requests a minute per address after a burst of 10: plenty
      # for a person or an app signing in, far too slow to guess passwords.
      # spore is the first hop, so $binary_remote_addr is the client.
      limit_req_zone $binary_remote_addr zone=login:10m rate=10r/m;
      limit_req_status 429;

      # WebDAV Destination header for MOVE/COPY on docs.zx.dev: Finder sends
      # https://docs.zx.dev/... but Apache sees itself as http://docs.zx.dev:8185.
      map $http_destination $dav_dest {
        default $http_destination;
        "~^https://docs\.zx\.dev(/.*)$" http://docs.zx.dev:8185$1;
      }
    '';
    # The build fails on anything gixy reports. stale_dns_cache is about
    # proxy_pass hosts changing address after nginx starts; ours are pinned in
    # networking.hosts (hosts/spore/default.nix).
    checkConfig.skips = options.services.nginx.checkConfig.skips.default ++ ["stale_dns_cache"];
    additionalModules = [pkgs.nginxModules.develkit pkgs.nginxModules.set-misc];

    virtualHosts = {
      "cjohns.com" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations."/".return = "302 https://zx.dev";
        locations."= /resume".return = "302 https://github.com/stackptr/resume/releases/download/latest/resume.pdf";
      };
      "rey.foo" = {
        # forceSSL = true;
        # useACMEHost = "rey.foo";
        locations."/".return = "302 https://zx.dev";
      };
      "zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations = {
          "= /.well-known/webfinger" = {
            extraConfig = ''
              default_type application/jrd+json;
              add_header Access-Control-Allow-Origin '*' always;
              return 200 '{"subject":"$arg_resource","links":[{"rel":"http://openid.net/specs/connect/1.0/issuer","href":"https://id.zx.dev"}]}';
            '';
          };
          "/pgp".return = "302 https://keyoxide.org/hkp/413d1a0152bcb08d2e3ddacaf88c08579051ab48";
        };
      };
      "torrents.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        requireAuth = true;
        locations."/".proxyPass = "http://glyph.note-iwato.ts.net:9091";
      };
      "homekit.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations."/".proxyPass = "http://zeta.note-iwato.ts.net:8581";
        locations."= /api/auth/login" = rateLimitedLogin "http://zeta.note-iwato.ts.net:8581";
      };
      "home.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations."/" = {
          proxyPass = "http://zeta.note-iwato.ts.net:8123";
          proxyWebsockets = true;
        };
        # Starting a login flow and each step of it (password, then MFA)
        locations."~ ^/auth/login_flow" = rateLimitedLogin "http://zeta.note-iwato.ts.net:8123";
      };
      "files.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        requireAuth = true;
        locations."/".proxyPass = "http://glyph.note-iwato.ts.net:8080";
      };
      "dash.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        requireAuth = true;
        locations."/".proxyPass = "http://127.0.0.1:8082";
      };
      "status.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        requireAuth = true;
        locations."/".proxyPass = "http://zeta.note-iwato.ts.net:8080";
      };
      "monitoring.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        # Grafana runs on glyph, next to its database, Prometheus and Loki.
        locations."/".proxyPass = "http://glyph.note-iwato.ts.net:3000";
        # Grafana serves /metrics without auth; Prometheus scrapes it on
        # glyph directly, so don't publish it.
        locations."= /metrics".return = "404";
      };
      "chat.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations."/" = {
          proxyPass = "http://glyph.note-iwato.ts.net:8888";
          proxyWebsockets = true;
        };
        locations."~ ^/api/v1/auths/(signin|signup|ldap)$" = rateLimitedLogin "http://glyph.note-iwato.ts.net:8888";
      };
      "code.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        requireAuth = true;
        locations."/" = {
          proxyPass = "http://glyph.note-iwato.ts.net:8890";
          proxyWebsockets = true;
        };
      };
      "cache.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations."/" = {
          proxyPass = "http://glyph.note-iwato.ts.net:8199";
          extraConfig = ''
            client_max_body_size 0;
            # Fail fast when glyph is unreachable, so Nix gives up on the
            # cache instead of waiting out the 60s default on every path.
            proxy_connect_timeout 5s;
            proxy_read_timeout 300;
            proxy_buffering off;
            proxy_http_version 1.1;
          '';
        };
      };
      "media.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations."/".proxyPass = "http://glyph.note-iwato.ts.net:8096";
        # Jellyfin's routes are case-insensitive. Playback and the rest of the
        # API use the tokens these issue.
        locations."~* ^/Users/(AuthenticateByName|AuthenticateWithQuickConnect|ForgotPassword|[^/]+/Authenticate)" = rateLimitedLogin "http://glyph.note-iwato.ts.net:8096";
      };
      "docs.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations."/" = {
          proxyPass = "http://glyph.note-iwato.ts.net:8185";
          extraConfig = ''
            auth_basic "Documents";
            auth_basic_user_file ${config.age.secrets.docs-htpasswd.path};
            proxy_set_header Authorization "";
            client_max_body_size 0;
            proxy_request_buffering off;
            proxy_set_header Destination $dav_dest;
          '';
        };
      };
      "mix.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        # The only gate: AudioMuse-AI's own auth is off, as for other tailnet
        # services. Navidrome's plugin calls it on glyph directly.
        requireAuth = true;
        locations."/" = {
          proxyPass = "http://glyph.note-iwato.ts.net:8001";
          extraConfig = ''
            # The playlist chat streams over SSE and waits on the LLM for up
            # to AudioMuse's 300s request timeout
            proxy_buffering off;
            proxy_read_timeout 300;
            # Search by Recording uploads clips; AudioMuse enforces its own limit
            client_max_body_size 0;
          '';
        };
      };
      "dupes.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        # The only gate: Video Duplicate Finder's own auth is off
        requireAuth = true;
        locations."/" = {
          proxyPass = "http://glyph.note-iwato.ts.net:8087";
          # Blazor Server keeps the UI on a SignalR websocket
          proxyWebsockets = true;
        };
      };
      "tuner.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        # For Tunarr's UI. Jellyfin and UHF can't sign in here; they use
        # glyph's address.
        requireAuth = true;
        locations."/" = {
          proxyPass = "http://glyph.note-iwato.ts.net:8002";
          extraConfig = ''
            # Tunarr's own login, so Pocket ID's is the only prompt
            include ${config.age.secrets.tunarr-proxy-auth.path};
            # Events stream over SSE
            proxy_buffering off;
            # Channel artwork uploads
            client_max_body_size 20m;
          '';
        };
      };
      "db.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        # pgAdmin on glyph, which also signs in through Pocket ID
        requireAuth = true;
        locations."/" = {
          proxyPass = "http://glyph.note-iwato.ts.net:5050";
          proxyWebsockets = true;
        };
      };
      "models.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations = {
          # Serve the admin UI at the site root; everything else (API, assets) passes through as-is
          "= /".proxyPass = "http://stroma.note-iwato.ts.net:8000/admin";
          "/" = {
            proxyPass = "http://stroma.note-iwato.ts.net:8000";
            extraConfig = ''
              # Stream tokens as they're generated; long generations can idle for a while
              proxy_buffering off;
              proxy_read_timeout 600;
              client_max_body_size 0;
            '';
          };
        };
      };
      "rss.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        requireAuth = true;
        # FreshRSS uses http_auth and trusts Remote-User from the tailnet, so
        # pass on the Pocket ID username oauth2-proxy verified.
        locations."/" = {
          proxyPass = "http://glyph.note-iwato.ts.net:8084";
          extraConfig = ''
            auth_request_set $rss_user $upstream_http_x_auth_request_preferred_username;
            proxy_set_header Remote-User $rss_user;
          '';
        };
        # NetNewsWire authenticates the Google Reader API with FreshRSS's own API
        # password and can't do the OIDC redirect, so skip SSO for it alone;
        # the rest of /api/ (Fever, extensions) stays behind Pocket ID.
        # requireAuth only guards locations."/", and nginx picks the longest
        # matching prefix. No SSO means a client could send its own
        # Remote-User, so drop it.
        locations."/api/greader.php" = {
          proxyPass = "http://glyph.note-iwato.ts.net:8084";
          extraConfig = ''
            proxy_set_header Remote-User "";
          '';
        };
      };
      "mcp.zx.dev" = {
        forceSSL = true;
        useACMEHost = "zx.dev";
        locations = {
          "= /.well-known/oauth-protected-resource" = {
            extraConfig = ''
              default_type application/json;
              add_header Access-Control-Allow-Origin '*' always;
              add_header Cache-Control 'public, max-age=3600' always;
              return 200 '${builtins.toJSON {
                resource = "https://mcp.zx.dev";
                authorization_servers = ["https://id.zx.dev"];
                scopes_supported = ["openid" "profile" "email"];
                bearer_methods_supported = ["header"];
              }}';
            '';
          };
          "= /oauth2/auth" = {
            proxyPass = "http://127.0.0.1:4180";
            extraConfig = ''
              proxy_set_header X-Original-URI $request_uri;
              proxy_set_header X-Real-IP $remote_addr;
              proxy_set_header X-Forwarded-Proto $scheme;
              proxy_set_header X-Forwarded-Host $host;
              proxy_set_header Content-Length "";
              proxy_pass_request_body off;
            '';
          };
          "@mcp_unauthorized" = {
            extraConfig = ''
              default_type application/json;
              add_header WWW-Authenticate 'Bearer resource_metadata="https://mcp.zx.dev/.well-known/oauth-protected-resource"' always;
              return 401 '{"error":"unauthorized","error_description":"Bearer token required"}';
            '';
          };
          "/" = {
            proxyPass = "http://glyph.note-iwato.ts.net:8090";
            extraConfig = ''
              auth_request /oauth2/auth;
              error_page 401 = @mcp_unauthorized;

              # Pass auth info to upstream
              auth_request_set $auth_user $upstream_http_x_auth_request_user;
              auth_request_set $auth_email $upstream_http_x_auth_request_email;
              proxy_set_header X-Auth-User $auth_user;
              proxy_set_header X-Auth-Email $auth_email;
            '';
          };
        };
      };
    };
  };

  services.nginx.virtualHosts."nginx-metrics" = {
    listen = [
      {
        addr = "127.0.0.1";
        port = 9080;
      }
    ];
    # Scraped every 15s by the exporter; not worth logging.
    extraConfig = "access_log off;";
    locations."/nginx_status".extraConfig = "stub_status;";
  };

  services.zx-dev = {
    enable = true;
    domain = "zx.dev";
  };

  security.acme = {
    acceptTerms = true;
    defaults.email = "corey@zx.dev";
    certs."zx.dev" = {
      domain = "*.zx.dev";
      dnsProvider = "cloudflare";
      environmentFile = config.age.secrets.cloudflare-dns.path;
      extraDomainNames = ["zx.dev" "cjohns.com"];
      # spore has IPv6 disabled, but Tailscale puts its IPv6 MagicDNS address
      # (fd7a:115c:a1e0::53) in resolv.conf and lego can't dial it, so the
      # DNS-01 propagation check never succeeds. Query a resolver directly.
      dnsResolver = "8.8.8.8:53";
    };
  };
  users.users.nginx.extraGroups = ["acme"];

  # Ensure nginx config reload (triggered during activation) waits for
  # Tailscale so upstream hostnames resolve during nginx -t.
  systemd.services.nginx-config-reload = {
    after = ["tailscaled.service"];
    wants = ["tailscaled.service"];
  };
}
