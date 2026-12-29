# Tunarr: TV channels scheduled from Jellyfin's library, watched through
# Jellyfin's Live TV. Each reaches the other on this host:
# - Jellyfin's tuner (HDHomeRun): http://127.0.0.1:8002
# - Jellyfin's guide (XMLTV): http://127.0.0.1:8002/api/xmltv.xml
# - Tunarr's media source: http://host.containers.internal:8096
{config, ...}: let
  dataDir = "/var/lib/tunarr";
  # The image's default, 1000, is mu here. Fixed because the container takes
  # it as a number.
  uid = 1800;
in {
  users.users.tunarr = {
    inherit uid;
    isSystemUser = true;
    group = "tunarr";
  };
  users.groups.tunarr.gid = uid;

  # TUNARR_BASIC_AUTH_USER and TUNARR_BASIC_AUTH_PASSWORD. They cover the UI and
  # the admin API, which can set the executables Tunarr runs; the tuner, guide,
  # stream and artwork URLs stay open.
  age.secrets.tunarr-env.file = ./../secrets/tunarr-env.age;

  virtualisation.oci-containers.containers.tunarr = {
    # The API and schedules change between releases; bump by hand
    image = "ghcr.io/chrisbenincasa/tunarr:2026.12.1";
    environmentFiles = [config.age.secrets.tunarr-env.path];
    environment = {
      TZ = config.time.timeZone;
      PUID = toString uid;
      PGID = toString uid;
      # Otherwise artwork redirects to the media source's URL, which only
      # resolves inside the container
      TUNARR_PROXY_ARTWORK = "true";
    };
    volumes = [
      "${dataDir}:/config/tunarr"
      # Same path as Jellyfin's, so Tunarr reads files from disk instead of
      # streaming them from Jellyfin
      "/mnt/media:/mnt/media:ro"
    ];
    devices = let
      inherit (config.services.jellyfin.hardwareAcceleration) device;
    in ["${device}:${device}"];
    ports = ["8002:8000"];
  };

  systemd.services.podman-tunarr.unitConfig.RequiresMountsFor = "/mnt/media";

  systemd.tmpfiles.rules = [
    "d ${dataDir} 0750 tunarr tunarr - -"
    "d ${dataDir}/backups 0750 tunarr tunarr - -"
  ];

  # Tunarr's own archives rather than its live SQLite database. Scheduled
  # backups are off until turned on in its settings.
  rc.backup.paths = ["${dataDir}/backups"];
}
