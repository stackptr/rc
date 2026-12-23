# Out-of-band watchdog for the monitoring stack. Grafana, its database,
# Prometheus and Loki all run on glyph, so an outage there silences every
# Grafana alert. Gatus probes them from zeta and posts to
# Slack directly. Grafana in turn alerts if zeta's node exporter goes away.
{
  config,
  lib,
  pkgs,
  ...
}: let
  glyph = "glyph.note-iwato.ts.net";
  spore = "spore.note-iwato.ts.net";
  port = config.services.gatus.settings.web.port;

  # Tailscale machines that must never expire: logins to the tailnet go
  # through id.zx.dev, which needs spore and glyph on it, so an expired
  # server can lock every device out (as on 2026-10-11).
  servers = ["glyph" "spore" "zeta" "stroma"];

  # Ports spore's services listen on that must stay off the internet,
  # probed on its public address. zeta reaches that over the internet, not
  # the tailnet, so spore's firewall applies. The daily port scan workflow
  # covers every port; these catch a regression within minutes.
  sporePrivatePorts = {
    node-exporter = 9100;
    nginx-exporter = 9113;
    alloy = 12345;
    glances = 61208;
    homepage = 8082;
    pocket-id = 1411;
    oauth2-proxy = 4180;
  };

  alert = description: {
    type = "custom";
    inherit description;
    failure-threshold = 3;
    success-threshold = 2;
    send-on-resolved = true;
    minimum-reminder-interval = "4h";
  };

  mkEndpoint = {
    name,
    group,
    url,
    conditions,
    description ? null,
    interval ? "1m",
    headers ? {},
    client ? {},
    # Off for checks kept only for their response times
    alerting ? true,
  }:
    {
      inherit name group url conditions interval headers;
      alerts = lib.optional alerting (alert description);
    }
    // lib.optionalAttrs (client != {}) {inherit client;};
in {
  age.secrets.gatus-env.file = ./../secrets/gatus-env.age;

  services.gatus = {
    enable = true;
    # Holds SLACK_BOT_TOKEN, the same bot Grafana posts with;
    # GATUS_EXTERNAL_TOKEN, which tailscale-key-expiry pushes results with;
    # and TS_API_CLIENT_ID/TS_API_CLIENT_SECRET, a Tailscale OAuth client
    # with the devices:core:read and auth_keys:read scopes (OAuth clients
    # don't expire; API keys do).
    environmentFile = config.age.secrets.gatus-env.path;
    settings = {
      web.port = 8080;
      metrics = true;
      # Default in-memory storage; avoids SD card writes. History resets on
      # restart, which is fine for a watchdog.

      alerting.custom = {
        url = "https://slack.com/api/chat.postMessage";
        method = "POST";
        headers = {
          Authorization = "Bearer \${SLACK_BOT_TOKEN}";
          Content-Type = "application/json; charset=utf-8";
        };
        # Same shape as Grafana's alerts: the text is the notification
        # preview, posted as Hypha. "(Gatus)" marks the out-of-band path.
        body = builtins.toJSON {
          channel = "#alerts";
          text = "[ALERT_TRIGGERED_OR_RESOLVED] [ENDPOINT_GROUP]/[ENDPOINT_NAME] (Gatus): [ALERT_DESCRIPTION]";
          unfurl_links = false;
        };
        placeholders.ALERT_TRIGGERED_OR_RESOLVED = {
          TRIGGERED = ":x:";
          RESOLVED = ":white_check_mark:";
        };
      };

      endpoints =
        [
          (mkEndpoint {
            name = "reachable";
            group = "glyph";
            url = "tcp://${glyph}:22";
            conditions = ["[CONNECTED] == true"];
            description = "glyph is unreachable over the tailnet; Prometheus, Loki and Grafana's database are down with it";
          })
          (mkEndpoint {
            name = "postgres";
            group = "glyph";
            url = "tcp://${glyph}:5432";
            conditions = ["[CONNECTED] == true"];
            description = "PostgreSQL on glyph is not accepting connections; Grafana, pocket-id and others depend on it";
          })
          (mkEndpoint {
            name = "prometheus";
            group = "glyph";
            # An instant query only returns samples from the last 5m, so an empty
            # result means scraping or ingestion has stalled.
            url = "http://${glyph}:9099/api/v1/query?query=up";
            conditions = [
              "[STATUS] == 200"
              "len([BODY].data.result) > 0"
            ];
            description = "Prometheus is down or has no samples from the last 5m";
          })
          (mkEndpoint {
            name = "loki";
            group = "glyph";
            # zeta's own journal shipped through Alloy proves end-to-end ingestion.
            url = "http://${glyph}:3100/loki/api/v1/query?query=sum(count_over_time(%7Bhost%3D%22zeta%22%7D%5B10m%5D))";
            conditions = [
              "[STATUS] == 200"
              "len([BODY].data.result) > 0"
            ];
            description = "Loki is down or has received no logs from zeta in 10m";
          })
          (mkEndpoint {
            name = "audiomuse";
            group = "glyph";
            # Unauthenticated liveness probe; covers the flask container only
            url = "http://${glyph}:8001/api/health";
            conditions = [
              "[STATUS] == 200"
              "[BODY].status == ok"
            ];
            description = "AudioMuse-AI's web container on glyph is not answering, so Navidrome's audiomuseai plugin can't reach it";
          })
          (mkEndpoint {
            name = "vdf";
            group = "glyph";
            # The UI itself: VDF has no health endpoint, and its own auth is
            # off, so / answers 200 (dupes.zx.dev's Pocket ID is on spore)
            url = "http://${glyph}:8087/";
            conditions = ["[STATUS] == 200"];
            description = "Video Duplicate Finder on glyph is not answering, so dupes.zx.dev is down; check podman-vdf.service";
          })
          (mkEndpoint {
            name = "t3-code";
            group = "glyph";
            # T3's unauthenticated environment descriptor; glyph's firewall
            # lets zeta reach T3's port for this
            url = "http://${glyph}:6767/.well-known/t3/environment";
            conditions = ["[STATUS] == 200"];
            description = "T3 Code on glyph is not answering, so its agents are down";
          })
          (mkEndpoint {
            name = "transmission";
            group = "glyph";
            # Times Transmission's RPC from the LAN; its 409 hands out the
            # CSRF session ID. Stalls during heavy downloads are expected, so
            # no alert: this is for comparing with sites/torrents and with
            # transmission_rpc_duration_seconds, timed on glyph itself.
            url = "http://${glyph}:9091/transmission/rpc";
            client.timeout = "60s";
            conditions = ["[STATUS] == 409"];
            alerting = false;
          })
          (mkEndpoint {
            name = "home-assistant";
            group = "zeta";
            # Direct, not through spore, so this separates Home Assistant being
            # down from sites/home-assistant's proxy failures. Unauthenticated,
            # so a healthy instance answers 401.
            url = "http://127.0.0.1:8123/api/";
            conditions = ["[STATUS] == 401"];
            description = "Home Assistant on zeta is down; its automations have stopped and devices it bridges to Apple Home show No Response. Check home-assistant.service on zeta";
          })
          (mkEndpoint {
            name = "reachable";
            group = "spore";
            url = "tcp://${spore}:22";
            conditions = ["[CONNECTED] == true"];
            description = "spore is unreachable over the tailnet; *.zx.dev, including monitoring.zx.dev, is down with it";
          })
          (mkEndpoint {
            name = "grafana";
            group = "glyph";
            # Through spore's nginx, so this also fails when the proxy does.
            url = "https://monitoring.zx.dev/api/health";
            conditions = [
              "[STATUS] == 200"
              "[BODY].database == ok"
            ];
            description = "Grafana is down or cannot reach its database; Grafana alerts will not fire";
          })
          (mkEndpoint {
            name = "certificate";
            group = "spore";
            # *.zx.dev, zx.dev and cjohns.com share one ACME cert on spore.
            # NixOS renews at 30 days left, so under 21 means renewal has
            # been failing for over a week.
            url = "https://zx.dev";
            interval = "1h";
            conditions = ["[CERTIFICATE_EXPIRATION] > 504h"];
            description = "The zx.dev certificate expires in under 21 days; check acme-zx.dev.service on spore";
          })

          # Public sites, checked through their public URLs, so a failure can
          # be DNS, the certificate, spore's nginx or the backend on glyph.
          (mkEndpoint {
            name = "jellyfin";
            group = "sites";
            url = "https://media.zx.dev/health";
            conditions = [
              "[STATUS] == 200"
              "[BODY] == Healthy"
            ];
            description = "media.zx.dev is down or unhealthy; check jellyfin.service on glyph";
          })
          (mkEndpoint {
            name = "navidrome";
            group = "sites";
            url = "https://music.zx.dev/ping";
            conditions = ["[STATUS] == 200"];
            description = "music.zx.dev (Navidrome) is down; check navidrome.service on glyph";
          })
          (mkEndpoint {
            name = "open-webui";
            group = "sites";
            url = "https://chat.zx.dev/health";
            conditions = [
              "[STATUS] == 200"
              "[BODY].status == true"
            ];
            description = "chat.zx.dev (Open WebUI) is down; check open-webui.service on glyph";
          })
          (mkEndpoint {
            name = "freshrss";
            group = "sites";
            # Unauthenticated self-test of the Google Reader API that NetNewsWire
            # syncs through. It answers FAIL unless it can read an Authorization
            # header, so this also catches a proxy that drops it. FreshRSS logs
            # a warning per call, hence the longer interval.
            url = "https://rss.zx.dev/api/greader.php/check/compatibility";
            headers.Authorization = "GoogleLogin auth=test/1";
            interval = "5m";
            conditions = [
              "[STATUS] == 200"
              "[BODY] == PASS"
            ];
            description = "rss.zx.dev (FreshRSS) API is down or failing its self-test; NetNewsWire can't sync. Check phpfpm-freshrss.service and nginx on glyph";
          })
          (mkEndpoint {
            name = "pocket-id";
            group = "sites";
            # Every requireAuth site and Grafana's login depend on this.
            url = "https://id.zx.dev/.well-known/openid-configuration";
            conditions = [
              "[STATUS] == 200"
              "[BODY].issuer == https://id.zx.dev"
            ];
            description = "id.zx.dev (Pocket ID) is down; logins to Grafana and every auth-protected site fail. Check pocket-id.service on spore and its database on glyph";
          })
          (mkEndpoint {
            name = "home-assistant";
            group = "sites";
            # Unauthenticated, so a healthy Home Assistant answers 401. A 400
            # means it rejected spore's proxy (X-Forwarded-For from a proxy
            # missing from its UI-managed trusted proxies), as on 2026-10-14.
            url = "https://home.zx.dev/api/";
            conditions = ["[STATUS] == 401"];
            description = "home.zx.dev (Home Assistant) is unreachable or rejecting spore's proxy (400 means Trusted proxies in Settings > System > Network no longer includes 100.64.0.0/10); if zeta/home-assistant is also failing, Home Assistant itself is down";
          })
          (mkEndpoint {
            name = "torrents";
            group = "sites";
            # spore answers with Pocket ID's redirect before proxying to glyph,
            # so this times the home connection to spore without the daemon.
            # When torrents.zx.dev is slow, compare with glyph/transmission:
            # slow here only means the connection, slow in both the daemon.
            url = "https://torrents.zx.dev/";
            client = {
              timeout = "60s";
              ignore-redirect = true;
            };
            conditions = ["[STATUS] == 302"];
            alerting = false;
          })
          (mkEndpoint {
            name = "transmission-rpc";
            group = "exposure";
            # Pocket ID's redirect. A 409 is Transmission's own answer, which
            # hands out the session ID: anyone could control it, as until #959.
            url = "https://torrents.zx.dev/transmission/rpc";
            client.ignore-redirect = true;
            interval = "5m";
            conditions = ["[STATUS] == 302"];
            description = "torrents.zx.dev/transmission/rpc answers without Pocket ID sign-in, so anyone can control Transmission. Check that no location in spore's torrents.zx.dev vhost bypasses requireAuth (#959)";
          })
          (mkEndpoint {
            name = "models";
            group = "sites";
            # spore proxies / to oMLX's admin UI on Stroma. The UI loads without
            # an API key, so this needs no credentials.
            url = "https://models.zx.dev/";
            conditions = ["[STATUS] == 200"];
            description = "models.zx.dev (oMLX) is down; check oMLX on Stroma (it may be asleep or restarting) and the tailnet link from spore";
          })
        ]
        ++ lib.mapAttrsToList (name: port:
          mkEndpoint {
            inherit name;
            group = "exposure";
            # zx.dev's A record is spore's public address
            url = "tcp://zx.dev:${toString port}";
            interval = "5m";
            conditions = ["[CONNECTED] == false"];
            description = "${name} (port ${toString port}) on spore accepts connections from the internet; it should be tailnet-only. Check networking.firewall on spore and docs/ports.md";
          })
        sporePrivatePorts;

      # Results pushed by tailscale-key-expiry below; Gatus conditions can't
      # compare dates in a response body.
      external-endpoints = [
        {
          name = "key-expiry";
          group = "tailscale";
          token = "\${GATUS_EXTERNAL_TOKEN}";
          # Fails when the hourly push stops arriving
          heartbeat.interval = "3h";
          alerts = [
            ((alert "A Tailscale node key or the Deploy workflow's TS_AUTHKEY expires within 14 days or has expired, or a server has key expiry enabled; the error on the status page names which. Renew or disable node expiry at login.tailscale.com while id.zx.dev still works; replace TS_AUTHKEY as CLAUDE.md describes")
              // {
                failure-threshold = 1;
                minimum-reminder-interval = "24h";
              })
          ];
        }
      ];
    };
  };

  # Hourly: every machine whose key expires within 14 days (or has expired),
  # any server with expiry enabled at all, and the Deploy workflow's signed
  # tag:ci auth key (TS_AUTHKEY, 90 days at most) expiring within 14 days or
  # missing. Uses the public Tailscale API, so it works while the tailnet
  # doesn't.
  systemd.services.tailscale-key-expiry = {
    description = "Report Tailscale node key expiry to Gatus";
    wants = ["network-online.target"];
    after = ["network-online.target" "gatus.service"];
    path = [pkgs.curl pkgs.jq pkgs.coreutils];
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      EnvironmentFile = config.age.secrets.gatus-env.path;
    };
    script = ''
      report() {
        curl -sf -X POST -H "Authorization: Bearer $GATUS_EXTERNAL_TOKEN" \
          --url-query "success=$1" --url-query "error=$2" \
          "http://127.0.0.1:${toString port}/api/v1/endpoints/tailscale_key-expiry/external" >/dev/null
      }

      if ! token=$(curl -sf https://api.tailscale.com/api/v2/oauth/token \
          -d "client_id=$TS_API_CLIENT_ID" -d "client_secret=$TS_API_CLIENT_SECRET" \
          | jq -er .access_token) \
        || ! devices=$(curl -sf -H "Authorization: Bearer $token" \
          https://api.tailscale.com/api/v2/tailnet/-/devices) \
        || ! ids=$(curl -sf -H "Authorization: Bearer $token" \
          "https://api.tailscale.com/api/v2/tailnet/-/keys?all=true" | jq -r '.keys[].id') \
        || ! keys=$(for id in $ids; do
          curl -sf -H "Authorization: Bearer $token" \
            "https://api.tailscale.com/api/v2/tailnet/-/keys/$id" || exit 1
        done); then
        report false "Tailscale API request failed"
        exit 1
      fi

      horizon=$(( $(date +%s) + 14 * 86400 ))
      problems=$(jq -r --argjson horizon "$horizon" --argjson servers '${builtins.toJSON servers}' '
        [.devices[]
         | (.hostname | ascii_downcase) as $host
         | if .keyExpiryDisabled then empty
           elif ($servers | index($host)) then "\($host): key expiry enabled"
           elif (.expires | sub("\\.[0-9]+"; "") | fromdateiso8601) < $horizon
           then "\($host): key expires \(.expires[:10])"
           else empty end]
        | join("; ")' <<<"$devices")

      # The key listing only gives IDs; each key's own record has its
      # capabilities and expiry. No match means the key is gone or this client
      # can't see it, and either way the next deploy would fail.
      problems=$(jq -rs --argjson horizon "$horizon" --arg devices "$problems" '
        [.[] | select(.invalid != true)
         | select(.capabilities.devices.create? | .reusable and .ephemeral and ((.tags // []) | index("tag:ci")))
         | .expires | sub("\\.[0-9]+"; "") | fromdateiso8601]
        | (if length == 0 then "no reusable, ephemeral tag:ci auth key (TS_AUTHKEY)"
           elif max < $horizon then "TS_AUTHKEY expires \(max | todate | .[:10])"
           else "" end) as $ci
        | [$devices, $ci] | map(select(. != "")) | join("; ")' <<<"$keys")

      if [ -n "$problems" ]; then
        report false "$problems"
      else
        report true ""
      fi
    '';
  };

  systemd.timers.tailscale-key-expiry = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "5m";
      OnUnitActiveSec = "1h";
    };
  };

  # Status page, reachable over the tailnet only.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [config.services.gatus.settings.web.port];
}
