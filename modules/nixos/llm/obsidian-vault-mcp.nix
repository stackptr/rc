{
  config,
  pkgs,
  lib,
  ...
}: let
  cfg = config.services.obsidian-vault-mcp;

  startScript = pkgs.writeShellScript "obsidian-vault-mcp-start" ''
    exec ${lib.getExe pkgs.mcp-proxy} \
      --host ${cfg.host} \
      --port ${toString cfg.port} \
      --transport streamablehttp \
      -- ${lib.getExe pkgs.mcp-server-filesystem} ${lib.escapeShellArg cfg.vaultPath}
  '';
in {
  options.services.obsidian-vault-mcp = {
    enable = lib.mkEnableOption "read-only Obsidian vault filesystem MCP server (stdio→HTTP bridge)";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8097;
      description = "Port for the streamable HTTP transport.";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address to bind the HTTP server to.";
    };

    vaultPath = lib.mkOption {
      type = lib.types.str;
      description = "Absolute path to the Obsidian vault directory.";
    };

    vaultGroup = lib.mkOption {
      type = lib.types.str;
      default = "obsidian";
      description = "Group that can read the vault; the server joins it for read access only.";
    };

    openFirewall = lib.mkEnableOption "opening firewall port for obsidian-vault-mcp";
  };

  config = lib.mkIf cfg.enable {
    users.users.obsidian-vault-mcp = {
      isSystemUser = true;
      group = "obsidian-vault-mcp";
    };
    users.groups.obsidian-vault-mcp = {};

    systemd.services.obsidian-vault-mcp = {
      description = "Obsidian Vault Filesystem MCP Server";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      wantedBy = ["multi-user.target"];

      serviceConfig = {
        ExecStart = "${startScript}";
        # Its own user, reading the vault through the group: the vault is
        # replicated from Obsidian Sync and changes only on the devices, and
        # the obsidian user's sync credentials stay out of reach
        User = "obsidian-vault-mcp";
        Group = "obsidian-vault-mcp";
        SupplementaryGroups = [cfg.vaultGroup];
        WorkingDirectory = "/";
        Restart = "on-failure";
        RestartSec = 5;

        # Hardening
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadOnlyPaths = [cfg.vaultPath];
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictSUIDSGID = true;
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [cfg.port];
  };
}
