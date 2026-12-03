{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.rc.obsidian-sync;
  stateDir = "/var/lib/obsidian";
  # Outside the vault, so ob never sees it and Obsidian Sync can't touch it
  gitDir = "${stateDir}/vault.git";

  knownHosts = pkgs.writeText "github-known-hosts" ''
    github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
  '';

  # Commits the vault as Obsidian Sync left it, then merges changes reviewed
  # on the remote into the vault, where obsidian-sync uploads them to the
  # devices.
  gitSync = pkgs.writeShellApplication {
    name = "vault-git-sync";
    runtimeInputs = [pkgs.git pkgs.openssh];
    text = ''
      export GIT_DIR=${gitDir} GIT_WORK_TREE=${cfg.vaultPath}
      export GIT_SSH_COMMAND="ssh -i $CREDENTIALS_DIRECTORY/deploy-key -o IdentitiesOnly=yes -o UserKnownHostsFile=${knownHosts} -o StrictHostKeyChecking=yes"
      export GIT_AUTHOR_NAME=glyph GIT_AUTHOR_EMAIL=obsidian@glyph.local
      export GIT_COMMITTER_NAME=glyph GIT_COMMITTER_EMAIL=obsidian@glyph.local

      # Before `ob sync-setup` (or after a reset) the vault is empty, and
      # committing it would delete every note
      if [ -z "$(ls -A "$GIT_WORK_TREE")" ]; then
        echo "vault is empty; skipping" >&2
        exit 0
      fi

      # First run: take the repo's history without touching the vault
      if [ ! -e "$GIT_DIR/HEAD" ]; then
        git init -q -b ${cfg.git.branch}
        git remote add origin ${lib.escapeShellArg cfg.git.remote}
        git fetch -q origin ${cfg.git.branch}
        git reset -q origin/${cfg.git.branch}
      fi

      # ob keeps its lock in .obsidian
      mkdir -p "$GIT_DIR/info"
      echo /.obsidian/ >"$GIT_DIR/info/exclude"

      git add -A
      if ! git diff --cached --quiet; then
        git commit -q -m "auto backup (glyph)"
      fi

      git fetch -q origin ${cfg.git.branch}
      # Check before touching the vault: a conflicted merge would leave
      # markers in notes, and obsidian-sync would upload them
      if ! git merge-tree --write-tree HEAD origin/${cfg.git.branch} >/dev/null; then
        git push -q -f origin HEAD:refs/heads/glyph
        echo "origin/${cfg.git.branch} conflicts with the vault; merge origin/glyph into it and resolve them" >&2
        exit 1
      fi
      git merge -q --no-edit origin/${cfg.git.branch}
      git push -q origin ${cfg.git.branch}
    '';
  };
in {
  options.rc.obsidian-sync = {
    enable = lib.mkEnableOption "Obsidian headless vault sync";

    vaultPath = lib.mkOption {
      type = lib.types.str;
      default = "${stateDir}/vault";
      description = "Local path to the vault directory.";
    };

    authTokenFile = lib.mkOption {
      type = lib.types.path;
      description = "Path to a file containing OBSIDIAN_AUTH_TOKEN=<token>.";
    };

    mode = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum ["bidirectional" "pull-only" "mirror-remote"]);
      default = null;
      description = ''
        Obsidian Sync mode, applied with `ob sync-config` each time the service
        starts. `mirror-remote` only downloads and reverts local changes. null
        leaves whatever `ob sync-setup` or `ob sync-config` last set.
      '';
    };

    git = {
      enable = lib.mkEnableOption "committing the vault to a git repository and pushing it";

      remote = lib.mkOption {
        type = lib.types.str;
        example = "git@github.com:stackptr/vault.git";
        description = "SSH URL of the repository on GitHub.";
      };

      branch = lib.mkOption {
        type = lib.types.str;
        default = "main";
        description = "Branch to commit to and push.";
      };

      sshKeyFile = lib.mkOption {
        type = lib.types.path;
        description = "Private SSH key with write access to the repository (a deploy key).";
      };

      interval = lib.mkOption {
        type = lib.types.str;
        default = "*:0/15";
        description = "systemd OnCalendar expression for how often to commit and push.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.obsidian = {
      isSystemUser = true;
      group = "obsidian";
      home = stateDir;
    };
    users.groups.obsidian = {};

    systemd.tmpfiles.rules =
      [
        # obsidian-vault-mcp reads it through the group
        "d ${cfg.vaultPath} 0750 obsidian obsidian -"
        "d ${stateDir}/.config/obsidian-headless 0700 obsidian obsidian -"
      ]
      ++ lib.optional cfg.git.enable "d ${gitDir} 0700 obsidian obsidian -";

    systemd.services.vault-git-sync = lib.mkIf cfg.git.enable {
      description = "Commit the Obsidian vault and push it to GitHub";
      after = ["network-online.target"];
      wants = ["network-online.target"];

      serviceConfig = {
        Type = "oneshot";
        User = "obsidian";
        Group = "obsidian";
        WorkingDirectory = cfg.vaultPath;

        # Root reads the agenix file, so the key isn't readable by the other
        # services running as obsidian
        LoadCredential = "deploy-key:${cfg.git.sshKeyFile}";

        ExecStart = lib.getExe gitSync;

        NoNewPrivileges = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        UMask = "0027";
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        RestrictSUIDSGID = true;
        RestrictNamespaces = true;
        LockPersonality = true;
        CapabilityBoundingSet = "";
        ReadWritePaths = [cfg.vaultPath gitDir];
      };
    };

    systemd.timers.vault-git-sync = lib.mkIf cfg.git.enable {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = cfg.git.interval;
        Persistent = true;
      };
    };

    systemd.services.obsidian-sync = {
      description = "Obsidian headless vault sync";
      wantedBy = ["multi-user.target"];
      after = ["network-online.target"];
      wants = ["network-online.target"];

      serviceConfig = {
        User = "obsidian";
        Group = "obsidian";
        WorkingDirectory = stateDir;
        StateDirectory = "obsidian";
        StateDirectoryMode = "0750";
        UMask = "0027";

        EnvironmentFile = cfg.authTokenFile;

        # Skip (not fail) if vault hasn't been configured via `ob sync-setup` yet
        ExecCondition = "${pkgs.obsidian-headless}/bin/ob sync-status --path ${cfg.vaultPath}";

        ExecStartPre = lib.optional (cfg.mode != null) "${pkgs.obsidian-headless}/bin/ob sync-config --path ${cfg.vaultPath} --mode ${cfg.mode}";
        ExecStart = "${pkgs.obsidian-headless}/bin/ob sync --continuous --path ${cfg.vaultPath}";

        Restart = "on-failure";
        RestartSec = "30s";

        NoNewPrivileges = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        RestrictSUIDSGID = true;
        RestrictNamespaces = true;
        LockPersonality = true;
        CapabilityBoundingSet = "";
        ReadWritePaths = [cfg.vaultPath "${stateDir}/.config/obsidian-headless"];
      };
    };

    # ob can hang on reconnecting after a network failure without exiting, so
    # Restart= never sees it. While connected it logs "Fully synced" every 30s;
    # a quiet journal means it's stuck.
    systemd.services.obsidian-sync-watchdog = {
      description = "Restart obsidian-sync when it stops logging";
      serviceConfig.Type = "oneshot";
      path = [config.systemd.package];
      script = ''
        systemctl is-active -q obsidian-sync.service || exit 0
        if [ -z "$(journalctl -q -o cat -u obsidian-sync.service --since '10 min ago' -n 1)" ]; then
          echo "obsidian-sync has logged nothing in 10 minutes; restarting it"
          systemctl restart obsidian-sync.service
        fi
      '';
    };

    systemd.timers.obsidian-sync-watchdog = {
      wantedBy = ["timers.target"];
      timerConfig.OnCalendar = "*:0/5";
    };
  };
}
