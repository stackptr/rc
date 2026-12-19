# Shared by the interactive agents (./agents.nix) and the tier jobs
# (./agent-tiers.nix).
let
  stromaModel = "Qwen3.8-27B-MTPLX-Optimized-Quality";
  trialModel = "Muse-Glimmer-1.5-30B-oQ4e";
in {
  # oMLX on Stroma (hosts/Stroma/omlx.nix). The tier jobs run stromaModel.
  # The interactive agents default to trialModel, which is being evaluated as
  # its replacement, and can pick either.
  inherit stromaModel trialModel;
  stromaModels = {
    ${stromaModel} = "Qwen 3.8 27B";
    ${trialModel} = "Muse Glimmer 1.5 30B";
  };
  stromaPort = 8000;

  # systemd sandboxing for every unit that runs agents. Each adds its own
  # User, Group, Slice and ReadWritePaths.
  serviceConfig = {
    ProtectSystem = "strict";
    ProtectHome = true;
    # EnvironmentFile is read by systemd before the namespace is set up.
    # Postgres trusts every local connection (db.nix): see the firewall rules.
    # The Nix daemon's socket too: builds run as nixbld users in the daemon's
    # cgroup, outside nono, the slice's limits and the owner rules, and
    # fixed-output derivations share the host's network, so a build could
    # reach Postgres on loopback as the superuser. Nothing in these units runs
    # Nix; home-manager-opencode.service, which does, is a unit of its own.
    InaccessiblePaths = ["/mnt" "/run/agenix" "/run/agenix.d" "/run/postgresql" "/nix/var/nix/daemon-socket"];
    # Other users' processes and their command lines; the agents still see
    # their own, which T3 lists with ps
    ProtectProc = "invisible";
    PrivateTmp = true;
    PrivateDevices = true;
    NoNewPrivileges = true;
    CapabilityBoundingSet = "";
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectKernelLogs = true;
    ProtectControlGroups = true;
    ProtectClock = true;
    ProtectHostname = true;
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    LockPersonality = true;
    RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
    # Bun's JIT needs writable executable memory, so no MemoryDenyWriteExecute
  };
}
