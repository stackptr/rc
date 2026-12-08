{
  config,
  pkgs,
  pkgs-stable-24-05,
  ...
}: {
  services.transmission = {
    enable = true;
    package = pkgs-stable-24-05.transmission_4;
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
  # The package is pinned, but the unit's PATH changes with every nixpkgs
  # bump, and a start after a long run can take longer than its 90s start
  # timeout, which fails the switch and rolls back the whole deploy. Restart
  # it by hand after changing its settings.
  systemd.services.transmission.restartIfChanged = false;
  systemd.services.transmission.serviceConfig = {
    BindPaths = ["/mnt/media/Unsorted"];
    Restart = "on-failure";
    RestartSec = "30s";
  };

  networking.firewall.allowedTCPPorts = [config.services.transmission.settings.peer-port];
}
