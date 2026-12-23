{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: {
  rc.gpg.enable = true;

  # WARP keeps lobtop off the tailnet away from home (managed-device.nix),
  # so `ssh glyph` falls back to jumping through spore's public sshd when
  # the tailnet name doesn't answer on port 22. MagicDNS only resolves full
  # names here, hence the HostName for the short ones.
  programs.ssh.matchBlocks = let
    inherit (lib.hm.dag) entryBefore;
    tailnetDown = name: ''!exec "${pkgs.coreutils}/bin/timeout 3 /usr/bin/nc -z ${name}.note-iwato.ts.net 22 >/dev/null 2>&1"'';
  in {
    "spore-fallback" = entryBefore ["glyph zeta stroma spore"] {
      match = "originalhost spore ${tailnetDown "spore"}";
      hostname = "spore.zx.dev";
      extraOptions.HostKeyAlias = "spore";
    };
    "jump-fallback" = entryBefore ["*"] {
      match = "originalhost glyph,zeta,stroma ${tailnetDown "%n"}";
      proxyJump = "spore.zx.dev";
    };
    "glyph zeta stroma spore" = entryBefore ["*"] {
      hostname = "%h.note-iwato.ts.net";
    };
    "spore.zx.dev" = entryBefore ["*"] {
      user = "mu";
      extraOptions.HostKeyAlias = "spore";
      identityFile = ["~/.ssh/id_ed25519_sk_rc_a" "~/.ssh/id_ed25519_sk_rc_b"];
      identitiesOnly = true;
      identityAgent = "none";
      addKeysToAgent = "no";
      controlMaster = "auto";
      controlPersist = "10m";
    };
  };

  # MCP servers on a work machine are managed by my employer, and lobtop
  # can't reach the gateway on glyph anyway.
  rc.development.ai.gateway.enable = false;

  programs.claude-code.settings.env = {
    CLAUDE_CODE_ENABLE_TELEMETRY = "1";
    OTEL_RESOURCE_ATTRIBUTES = "user.email=corey.johns@lob.com,user.name=Corey_Johns";
    OTEL_EXPORTER_OTLP_ENDPOINT = "https://lob.getdx.net/api/otel";
    OTEL_EXPORTER_OTLP_PROTOCOL = "http/json";
    OTEL_LOGS_EXPORTER = "otlp";
    OTEL_METRICS_EXPORTER = "otlp";
    OTEL_METRIC_EXPORT_INTERVAL = "60000";
    # Cloudflare Gateway's CA, for every claude however it was launched (T3
    # can start before the launchd agent's setenv). On macOS 27, Claude Code
    # reads only one certificate from the system store, so MDM's Keychain
    # copy of the CA no longer covers for a missing env var.
    NODE_EXTRA_CA_CERTS = "/etc/ssl/certs/ca-certificates.crt";
  };

  # cmux's claude wrapper adds its computer-use MCP server with --mcp-config,
  # which Claude Code refuses while Lob's managed-mcp.json is present. The
  # wrapper only skips it for disableSideloadFlags or a policyHelper.
  programs.zsh.sessionVariables.CMUX_COMPUTER_USE_MCP_DISABLED = "1";

  programs.zsh.initContent = ''
    export OTEL_EXPORTER_OTLP_HEADERS="Authorization=Bearer $(cat ${osConfig.age.secrets.otel-token.path})"
    if [[ -f "${config.home.homeDirectory}/Development/lob/shell-integration.zsh" ]]; then
      source ${config.home.homeDirectory}/Development/lob/shell-integration.zsh
    fi
  '';
}
