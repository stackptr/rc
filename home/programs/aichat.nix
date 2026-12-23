{
  lib,
  osConfig,
  ...
}: let
  # oMLX's alias for its default model (hosts/Stroma/omlx.nix). Qwen 3.8, the
  # previous default, stays listed as a fallback:
  # `aichat -m stroma:Qwen3.8-27B-MTPLX-Optimized-Quality`.
  model = "default";
  models = [model "Qwen3.8-27B-MTPLX-Optimized-Quality"];
  # STROMA_API_KEY=<oMLX sub-key>; aichat reads <CLIENT>_API_KEY from it.
  # A system secret (oMLX's "aichat" sub-key, lib/omlx-keys.nix) on the hosts
  # that declare it; aichat is only installed there.
  envFile = osConfig.age.secrets.aichat-env.path or null;
in {
  programs.aichat = {
    enable = envFile != null;
    settings = {
      model = "stroma:${model}";
      clients = [
        {
          # oMLX on Stroma (hosts/Stroma/omlx.nix)
          type = "openai-compatible";
          name = "stroma";
          api_base = "http://stroma.note-iwato.ts.net:8000/v1";
          models = map (name: {inherit name;}) models;
        }
      ];
    };
  };

  programs.zsh.sessionVariables = lib.mkIf (envFile != null) {
    AICHAT_ENV_FILE = envFile;
  };
}
