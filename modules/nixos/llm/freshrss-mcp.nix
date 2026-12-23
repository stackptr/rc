{
  config,
  pkgs,
  lib,
  ...
}: let
  cfg = config.services.freshrss-mcp;

  startScript = pkgs.writeShellScript "freshrss-mcp-start" ''
    exec ${lib.getExe pkgs.mcp-proxy} \
      --host ${cfg.host} \
      --port ${toString cfg.port} \
      --transport streamablehttp \
      --pass-environment \
      -- ${lib.getExe pkgs.freshrss-mcp}
  '';
in {
  options.services.freshrss-mcp = {
    enable = lib.mkEnableOption "read-only FreshRSS MCP server (stdio→HTTP bridge)";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8089;
      description = "Port for the streamable HTTP transport.";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address to bind the HTTP server to.";
    };

    url = lib.mkOption {
      type = lib.types.str;
      description = "Root URL of the FreshRSS instance; the server appends the Google Reader API path.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      description = "FreshRSS user whose articles are read.";
    };

    environmentFile = lib.mkOption {
      type = lib.types.path;
      description = "File setting FRESHRSS_API_PASSWORD, the user's API password from FreshRSS's profile settings.";
    };

    openFirewall = lib.mkEnableOption "opening firewall port for freshrss-mcp";
  };

  config = lib.mkIf cfg.enable {
    users.users.freshrss-mcp = {
      isSystemUser = true;
      group = "freshrss-mcp";
    };
    users.groups.freshrss-mcp = {};

    systemd.services.freshrss-mcp = {
      description = "FreshRSS MCP Server (read-only)";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      wantedBy = ["multi-user.target"];

      environment = {
        FRESHRSS_URL = cfg.url;
        FRESHRSS_USER = cfg.user;
        # Registers only the read tools: no marking, subscribing or OPML.
        FRESHRSS_READ_ONLY = "true";
      };

      serviceConfig = {
        ExecStart = "${startScript}";
        User = "freshrss-mcp";
        Group = "freshrss-mcp";
        EnvironmentFile = cfg.environmentFile;
        WorkingDirectory = "/";
        Restart = "on-failure";
        RestartSec = 5;

        # Hardening
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictSUIDSGID = true;
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [cfg.port];
  };
}
