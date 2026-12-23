{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  port = 8888;
  baseUrl = "http://127.0.0.1:${toString port}";

  # Shared model defaults
  defaultCapabilities = {
    file_context = true;
    vision = true;
    file_upload = true;
    web_search = true;
    image_generation = true;
    code_interpreter = true;
    citations = true;
    status_updates = true;
    builtin_tools = true;
  };

  defaultBuiltinTools = {
    time = true;
    memory = true;
    chats = true;
    notes = true;
    knowledge = true;
    channels = true;
    web_search = true;
    image_generation = true;
    code_interpreter = true;
  };

  defaultMeta = {
    capabilities = defaultCapabilities;
    toolIds = ["server:mcp:glyph"];
    defaultFeatureIds = ["web_search" "code_interpreter"];
    builtinTools = defaultBuiltinTools;
  };

  # Active models — listed models are enabled with full config.
  # All other models from the API provider are deactivated automatically.
  # oMLX lists its default model under its alias, `default`
  # (hosts/Stroma/omlx.nix), not its directory name.
  models = {
    default.name = "Stroma default";
    "Qwen3.8-27B-MTPLX-Optimized-Quality".name = "Qwen 3.8 27B";
  };

  modelIds = builtins.toJSON (builtins.attrNames models);
in {
  age.secrets.open-webui-env.file = ./../secrets/open-webui-env.age;
  # OPENAI_API_KEYS: oMLX's "open-webui" sub-key (lib/omlx-keys.nix)
  age.secrets.omlx-key-open-webui.file = ./../../Stroma/secrets/omlx-keys/open-webui.age;
  age.secrets.open-webui-api-key = {
    file = ./../secrets/open-webui-api-key.age;
    mode = "440";
  };

  # After environmentFile, so the key wins over one left in open-webui-env
  systemd.services.open-webui.serviceConfig.EnvironmentFile = lib.mkAfter [config.age.secrets.omlx-key-open-webui.path];
  systemd.services.open-webui.restartTriggers = [
    config.age.secrets.open-webui-env.file
    config.age.secrets.omlx-key-open-webui.file
  ];

  # Sync model configuration after open-webui starts
  systemd.timers.open-webui-model-sync = {
    description = "Trigger Open WebUI model sync";
    wantedBy = ["timers.target"];
    # Re-run the sync when the model list or the script changes (the
    # service itself has restartIfChanged = false); the script embeds the list
    restartTriggers = [config.systemd.services.open-webui-model-sync.script];
    timerConfig.OnActiveSec = "10s";
  };

  systemd.services.open-webui-model-sync = {
    description = "Sync model configuration with Open WebUI";
    after = ["open-webui.service"];
    requires = ["open-webui.service"];
    restartIfChanged = false;
    path = [pkgs.curl pkgs.jq];
    script = let
      mkModelForm = id: attrs:
        builtins.toJSON {
          inherit id;
          is_active = true;
          name = attrs.name or id;
          meta = defaultMeta // (attrs.meta or {});
          params = {function_calling = "native";} // (attrs.params or {});
        };

      mkModelUpdate = id: attrs: let
        form = mkModelForm id attrs;
      in ''
        update_model "${id}" '${form}' &
      '';
    in ''
      API_KEY=$(cat ${config.age.secrets.open-webui-api-key.path})
      ACTIVE_IDS='${modelIds}'

      update_model() {
        local id=$1 form=$2
        echo "Configuring $id..."
        # Try update first; if model has no DB entry yet, create it
        http_code=$(curl -s -o /dev/null -w '%{http_code}' -X POST \
          -H "Authorization: Bearer $API_KEY" \
          -H "Content-Type: application/json" \
          -d "$form" \
          "${baseUrl}/api/v1/models/model/update")

        if [ "$http_code" = "200" ]; then
          echo "$id: updated."
        elif [ "$http_code" = "401" ]; then
          # Model has no DB entry — create it
          http_code=$(curl -s -o /dev/null -w '%{http_code}' -X POST \
            -H "Authorization: Bearer $API_KEY" \
            -H "Content-Type: application/json" \
            -d "$form" \
            "${baseUrl}/api/v1/models/create")
          if [ "$http_code" = "200" ] || [ "$http_code" = "201" ]; then
            echo "$id: created."
          else
            echo "ERROR: failed to create $id (HTTP $http_code)"
          fi
        else
          echo "ERROR: failed to update $id (HTTP $http_code)"
        fi
      }

      # Wait for open-webui to be ready
      for i in $(seq 1 30); do
        if curl -sf "${baseUrl}/api/models" -H "Authorization: Bearer $API_KEY" >/dev/null 2>&1; then
          break
        fi
        echo "Waiting for Open WebUI (attempt $i/30)..."
        sleep 2
      done

      # Activate and configure listed models
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList mkModelUpdate models)}
      wait

      # Deactivate all unlisted models that are currently active
      all_models=$(curl -sf -H "Authorization: Bearer $API_KEY" \
        "${baseUrl}/api/models" 2>/dev/null)
      if [ -n "$all_models" ]; then
        echo "$all_models" \
          | jq -r '.data[] | select(.info.is_active == true or .info == null) | .id' \
          | while read -r id; do
              if ! echo "$ACTIVE_IDS" | jq -e --arg id "$id" 'index($id)' >/dev/null 2>&1; then
                # Toggle needs a DB entry (401 without one, as with update
                # above), so a model seen for the first time is created
                # inactive instead
                if curl -sf -X POST -H "Authorization: Bearer $API_KEY" \
                  "${baseUrl}/api/v1/models/model/toggle?id=$id" >/dev/null 2>&1 \
                  || curl -sf -X POST \
                    -H "Authorization: Bearer $API_KEY" \
                    -H "Content-Type: application/json" \
                    -d "$(jq -nc --arg id "$id" '{id: $id, name: $id, meta: {}, params: {}, is_active: false}')" \
                    "${baseUrl}/api/v1/models/create" >/dev/null 2>&1; then
                  echo "$id: deactivated."
                else
                  echo "ERROR: failed to deactivate $id"
                fi
              fi
            done
      else
        echo "WARNING: could not fetch model list for deactivation"
      fi
    '';
  };

  services.open-webui = {
    enable = true;
    package = pkgs.open-webui.overridePythonAttrs (old: {
      dependencies =
        old.dependencies
        ++ old.optional-dependencies.postgres
        # ENABLE_OTEL imports opentelemetry.instrumentation.system_metrics,
        # which nixpkgs leaves out of the package's dependencies.
        ++ [pkgs.python3Packages.opentelemetry-instrumentation-system-metrics];
      # nixpkgs passes "--set FRONTEND_BUILD_DIR <dir>" as one string, which
      # makeWrapper now rejects; fixed on nixpkgs master by splitting it. Drop
      # this once nixos-unstable has that fix.
      makeWrapperArgs = ["--set" "FRONTEND_BUILD_DIR" "${old.passthru.frontend}/share/open-webui"];
    });
    inherit port;
    host = "0.0.0.0";
    environmentFile = config.age.secrets.open-webui-env.path;
    environment = {
      # The one OpenAI-compatible connection: oMLX on Stroma
      # (hosts/Stroma/omlx.nix), with its key from omlx-key-open-webui. The
      # lists are positional, so a second connection goes in both.
      OPENAI_API_BASE_URLS = "http://stroma.note-iwato.ts.net:8000/v1";
      ENABLE_OLLAMA_API = "False";
      ENABLE_SIGNUP = "False";
      ENABLE_PERSISTENT_CONFIG = "False";
      WEBUI_URL = "https://chat.zx.dev";
      WEBUI_SESSION_COOKIE_SECURE = "True";
      CORS_ALLOW_ORIGIN = "https://chat.zx.dev";
      ENABLE_VERSION_UPDATE_CHECK = "False";

      # Push OpenTelemetry metrics straight to Prometheus's OTLP receiver
      # (no collector). Traces and logs stay off; logs reach Loki via journald.
      ENABLE_OTEL = "true";
      ENABLE_OTEL_METRICS = "true";
      OTEL_METRICS_OTLP_SPAN_EXPORTER = "http";
      OTEL_METRICS_EXPORTER_OTLP_ENDPOINT = "http://127.0.0.1:${toString config.services.prometheus.port}/api/v1/otlp/v1/metrics";
      OTEL_METRICS_EXPORT_INTERVAL_MILLIS = "60000";
      # Becomes the `instance` label, matching the scrape jobs.
      OTEL_RESOURCE_ATTRIBUTES = "service.instance.id=glyph";

      # OIDC via Pocket ID
      ENABLE_OAUTH_SIGNUP = "true";
      OAUTH_PROVIDER_NAME = "Pocket ID";
      OPENID_PROVIDER_URL = "https://id.zx.dev/.well-known/openid-configuration";
      OAUTH_MERGE_ACCOUNTS_BY_EMAIL = "true";
      OAUTH_SCOPES = "openid email profile groups";
      ENABLE_OAUTH_ROLE_MANAGEMENT = "true";
      ENABLE_OAUTH_GROUP_MANAGEMENT = "true";
      ENABLE_OAUTH_GROUP_CREATION = "true";
      OAUTH_ROLES_CLAIM = "groups";
      OAUTH_ALLOWED_ROLES = "users, admins";
      OAUTH_ADMIN_ROLES = "admins";
      ENABLE_LOGIN_FORM = "false";
      ENABLE_API_KEYS = "True";
      USER_PERMISSIONS_FEATURES_API_KEYS = "True";
      DATABASE_URL = "postgresql://open-webui@/open-webui?host=/run/postgresql";

      # Web search via Kagi (API key in open-webui-env.age)
      ENABLE_WEB_SEARCH = "True";
      ENABLE_SEARCH_QUERY_GENERATION = "True";
      WEB_SEARCH_ENGINE = "kagi";

      # System prompt: chat bundle (core.md + chat.md) from the llm-profile flake input (github:stackptr/llm-profile)
      DEFAULT_SYSTEM_PROMPT = (import ../../../lib/llm-profile.nix inputs.llm-profile).chat;

      # MCP tool servers from the MCPJungle gateway on glyph. Models default
      # to "glyph", the gateway's chat tool group (services.mcpjungle.groups
      # in default.nix); "glyph-all" serves every registered tool and can be
      # turned on per chat.
      TOOL_SERVER_CONNECTIONS = builtins.toJSON [
        {
          type = "mcp";
          url = "http://localhost:8090/v0/groups/chat/mcp";
          path = "";
          auth_type = "none";
          key = "";
          config.enable = true;
          info = {
            id = "glyph";
            name = "Glyph";
            description = "MCP gateway (chat tools)";
          };
        }
        {
          type = "mcp";
          url = "http://localhost:8090/mcp";
          path = "";
          auth_type = "none";
          key = "";
          config.enable = true;
          info = {
            id = "glyph-all";
            name = "Glyph (all tools)";
            description = "MCP gateway (every registered tool)";
          };
        }
      ];
    };
  };
}
