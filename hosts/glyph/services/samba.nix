{
  config,
  pkgs,
  ...
}: {
  services.samba = let
    defaultShareOpts = {
      browseable = "yes";
      "read only" = "no";
      "guest ok" = "no";
      "create mask" = "0644";
      "directory mask" = "0755";
    };
    mkShare = path: user: group:
      defaultShareOpts
      // {
        inherit path;
        "force user" = user;
        "force group" = group;
      };
    shares = {
      Archive = mkShare "/mnt/archive" "mu" "users";
      Backup =
        mkShare "/mnt/backup" "mu" "users"
        // {
          "fruit:time machine" = "yes";
          # Shared by every Mac's sparsebundle; other files here don't count
          "fruit:time machine max size" = "1200G";
        };
      Documents = mkShare "/mnt/documents" "colleen" "users";
      Media = mkShare "/mnt/media" config.services.jellyfin.user config.services.jellyfin.group;
      Notes = mkShare "/var/lib/basic-memory/basic-memory" "basic-memory" "basic-memory";
      Torrents = mkShare "/mnt/torrents" config.services.transmission.user config.services.transmission.group;
      Unsorted = mkShare "/mnt/unsorted" "mu" "users";
    };
  in {
    enable = true;
    openFirewall = false; # Only allow over Tailscale
    settings =
      {
        global = {
          "invalid users" = [];
          security = "user";
          "vfs objects" = "catia fruit streams_xattr";
          "fruit:metadata" = "stream";
          "fruit:resource" = "file";
          "fruit:locking" = "netatalk";
          "fruit:encoding" = "native";
          "fruit:model" = "MacSamba";
          "fruit:posix_rename" = "yes";
          "fruit:veto_appledouble" = "no";
          "fruit:nfs_aces" = "no";
          "fruit:zero_file_id" = "yes";
          "fruit:wipe_intentionally_left_blank_rfork" = "yes";
          "fruit:delete_empty_adfiles" = "yes";
          "ea support" = "yes";
          "mangled names" = "no";
        };
      }
      // shares;
  };

  # Ensure Unsorted is group-writable with setgid so Samba (force user jellyfin)
  # can write and new files, including Transmission's copies (./torrents.nix),
  # inherit the media group
  systemd.tmpfiles.rules = [
    "d /mnt/media/Unsorted 2775 ${config.services.jellyfin.user} ${config.services.jellyfin.group} -"
  ];

  systemd.services.ensureSambaPermissions = {
    description = "Ensures correct permissions within Samba shares";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = let
        defaultUsrGrp = "mu:users";
        colleenUsrGrp = "colleen:users";
        jellyfinUsrGrp = with config.services.jellyfin; "${user}:${group}";
        transmissionUsrGrp = with config.services.transmission; "${user}:${group}";
      in [
        "${pkgs.coreutils}/bin/chown -R ${defaultUsrGrp} archive"
        "${pkgs.coreutils}/bin/chown -R ${defaultUsrGrp} backup"
        "${pkgs.coreutils}/bin/chown -R ${colleenUsrGrp} documents"
        # N.B.: /mnt/media/Music is used by Navidrome, not Jellyfin
        "${pkgs.coreutils}/bin/chown -R ${jellyfinUsrGrp} media/Movies media/TV media/Unsorted media/Video"
        "${pkgs.coreutils}/bin/chown -R ${defaultUsrGrp} media/Music"
        "${pkgs.coreutils}/bin/chown -R ${transmissionUsrGrp} torrents"
        "${pkgs.coreutils}/bin/chown -R ${defaultUsrGrp} unsorted"
      ];
      WorkingDirectory = "/mnt";
    };
  };

  systemd.timers.ensureSambaPermissions = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "hourly";
      Persistent = true;
    };
  };
}
