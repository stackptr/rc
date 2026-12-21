{
  config,
  lib,
  pkgs,
  ...
}: {
  services.transmission = {
    enable = true;
    package = pkgs.transmission_4;
    settings = {
      download-dir = "/mnt/torrents/complete";
      incomplete-dir = "/mnt/torrents/incomplete";
      peer-port = 53150;
      rpc-bind-address = "0.0.0.0";
      rpc-host-whitelist-enabled = false;
      rpc-whitelist-enabled = false;
      script-torrent-done-enabled = true;
      script-torrent-done-filename = pkgs.writeShellScript "torrent-done.sh" ''
        # JSON publish, so the torrent name needs no header or mrkdwn
        # escaping; ntfy-slack-relay (./ntfy.nix) escapes the title.
        jq -n --arg title "Downloaded $TR_TORRENT_NAME" '{
          topic: "notifications",
          title: $title,
          message: "Transmission on glyph",
          tags: ["transmissionic"],
          click: "https://torrents.zx.dev"
        }' | curl -s -d @- http://127.0.0.1:2586/

        # Copy .mkv files to Unsorted for Jellyfin. Unsorted is setgid media
        # (./samba.nix), so copies get group media without a chgrp, which the
        # unit's SystemCallFilter would kill. Taking the mode from the umask
        # rather than the 0644 source makes them group-writable.
        UNSORTED="/mnt/media/Unsorted"
        TORRENT_PATH="$TR_TORRENT_DIR/$TR_TORRENT_NAME"
        umask 002

        if [ -d "$TORRENT_PATH" ]; then
          # Folder torrent: copy the folder if it contains at least one .mkv
          if find "$TORRENT_PATH" -name '*.mkv' -print -quit | grep -q .; then
            cp -r --no-preserve=mode "$TORRENT_PATH" "$UNSORTED/"
          fi
        elif [[ "$TR_TORRENT_NAME" == *.mkv ]]; then
          # Single .mkv file
          cp --no-preserve=mode "$TORRENT_PATH" "$UNSORTED/"
        fi
      '';
      cache-size-mb = 256;
      download-queue-enabled = true;
      download-queue-size = 5;
      queue-stalled-enabled = true;
      queue-stalled-minutes = 30;
      utp-enabled = false;
      watch-dir = "/mnt/torrents/watch";
      watch-dir-enabled = true;
    };
    webHome = pkgs.transmissionic;
  };

  systemd.services.transmission.path = [pkgs.curl pkgs.findutils pkgs.jq];
  # The unit changes with every nixpkgs bump, and a start after a long run
  # can take longer than its 90s start timeout, which fails the switch and
  # rolls back the whole deploy. Restart it by hand after changing its
  # package or settings.
  systemd.services.transmission.restartIfChanged = false;
  systemd.services.transmission.serviceConfig = {
    BindPaths = ["/mnt/media/Unsorted"];
    Restart = "on-failure";
    RestartSec = "30s";
  };

  networking.firewall.allowedTCPPorts = [config.services.transmission.settings.peer-port];

  # Transmission has no metrics endpoint. Every 30s, time the torrent-get a
  # web client polls with (disk I/O runs on the thread that answers RPC, so
  # this is where the daemon's stalls show) and record its speeds and torrent
  # counts for node_exporter's textfile collector.
  systemd.services.transmission-metrics = {
    description = "Record Transmission metrics for node_exporter";
    after = ["transmission.service"];
    path = [pkgs.curl pkgs.gawk pkgs.jq];
    serviceConfig.Type = "oneshot";
    script = let
      # deploy-marker's directory, already passed to node_exporter
      textfileDir = "/var/lib/prometheus-node-exporter-textfile";
      rpc = "http://127.0.0.1:${toString config.services.transmission.settings.rpc-port}/transmission/rpc";
      torrentGet = builtins.toJSON {
        method = "torrent-get";
        arguments.fields = [
          "id"
          "name"
          "status"
          "error"
          "errorString"
          "eta"
          "isFinished"
          "isStalled"
          "leftUntilDone"
          "metadataPercentComplete"
          "peersConnected"
          "peersGettingFromUs"
          "peersSendingToUs"
          "percentDone"
          "queuePosition"
          "rateDownload"
          "rateUpload"
          "recheckProgress"
          "sizeWhenDone"
          "totalSize"
          "uploadRatio"
          "uploadedEver"
          "addedDate"
          "doneDate"
          "downloadDir"
          "labels"
        ];
      };
    in ''
      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"' EXIT
      out=${textfileDir}/transmission.prom

      # The first request only fetches the CSRF session ID, but it waits on
      # the same thread, so a stall can show here instead.
      up=0
      duration=$(curl -s -m 60 -o /dev/null -D "$tmp/headers" -w '%{time_total}' ${rpc} || true)
      sid=$(awk 'tolower($1)=="x-transmission-session-id:" {print $2}' "$tmp/headers" | tr -d '\r')
      if [ -n "$sid" ]; then
        call() { curl -sf -m 60 -H "X-Transmission-Session-Id: $sid" -d "$1" ${rpc}; }
        if duration=$(curl -sf -m 60 -o "$tmp/torrents" -w '%{time_total}' \
            -H "X-Transmission-Session-Id: $sid" -d ${lib.escapeShellArg torrentGet} ${rpc}) \
          && call '{"method":"session-stats"}' >"$tmp/stats"; then
          up=1
        fi
      fi

      mkdir -p ${textfileDir}
      {
        echo "# TYPE transmission_rpc_up gauge"
        echo "transmission_rpc_up $up"
        echo "# TYPE transmission_rpc_duration_seconds gauge"
        echo "transmission_rpc_duration_seconds ''${duration:-60}"
        if [ "$up" = 1 ]; then
          jq -r --slurpfile stats "$tmp/stats" '
            .arguments.torrents as $t
            | $stats[0].arguments as $s
            | "# TYPE transmission_download_bytes_per_second gauge",
              "transmission_download_bytes_per_second \($s.downloadSpeed)",
              "# TYPE transmission_upload_bytes_per_second gauge",
              "transmission_upload_bytes_per_second \($s.uploadSpeed)",
              "# TYPE transmission_downloaded_bytes_total counter",
              "transmission_downloaded_bytes_total \($s."cumulative-stats".downloadedBytes)",
              "# TYPE transmission_uploaded_bytes_total counter",
              "transmission_uploaded_bytes_total \($s."cumulative-stats".uploadedBytes)",
              "# TYPE transmission_peers_connected gauge",
              "transmission_peers_connected \($t | map(.peersConnected) | add // 0)",
              "# TYPE transmission_torrents gauge",
              (["stopped", "check_queued", "checking", "download_queued", "downloading", "seed_queued", "seeding"]
               | to_entries[]
               | .key as $code
               | "transmission_torrents{status=\"\(.value)\"} \($t | map(select(.status == $code)) | length)")
          ' "$tmp/torrents"
        fi
      } >"$out.tmp"
      mv "$out.tmp" "$out"
    '';
  };

  systemd.timers.transmission-metrics = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "1m";
      OnUnitActiveSec = "30s";
      # The default 1m accuracy would merge runs into one a minute
      AccuracySec = "1s";
    };
  };
}
