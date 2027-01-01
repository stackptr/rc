{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # General
    systems = {
      url = "path:./flake.systems.nix";
      flake = false;
    };
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    git-hooks-nix = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-hardware.url = "github:NixOS/nixos-hardware";
    direnv-instant = {
      url = "github:Mic92/direnv-instant";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    # Deployment
    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Linux
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    golink = {
      url = "github:tailscale/golink";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.systems.follows = "systems";
    };
    attic = {
      url = "github:zhaofengli/attic";
    };
    # Pinned to a release tag: main moves several times a day and the Update
    # workflow would follow it. Bump the tag by hand. nixpkgs is not followed:
    # Hermes picks its Python from its own lock (pm/lock.json) and refuses a
    # nixpkgs without that version, and upstream builds only against its own.
    # Fetched over git because GitHub intermittently answers 429 for its 81 MB tarball.
    hermes-agent = {
      url = "git+https://github.com/NousResearch/hermes-agent?ref=refs/tags/v0.21.7&shallow=1";
      inputs.flake-parts.follows = "flake-parts";
    };
    nixpkgs-t3code = {
      url = "github:NixOS/nixpkgs/8c8dde088462caef9919d6aa7cbb4ff7395c211a";
      flake = false;
    };
    zx-dev = {
      url = "github:stackptr/zx.dev";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    # macOS
    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-homebrew = {
      url = "github:zhaofengli/nix-homebrew";
      inputs.brew-src.follows = "brew-src";
    };
    # Ahead of nix-homebrew's pin (7.0.11): homebrew-core's bottle blocks use
    # manifest_sha256 since brew 7.0.14, and older brew can't read them. Drop
    # this once nix-homebrew pins 7.0.14 or later (#901).
    brew-src = {
      url = "github:Homebrew/brew/7.0.15";
      flake = false;
    };
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };
    # oMLX's own tap (the repo root holds Formula/omlx.rb); Stroma only
    homebrew-omlx = {
      url = "github:jundot/omlx";
      flake = false;
    };
    # Sill's own tap; Stroma only
    homebrew-sill = {
      url = "github:Saffsanity/homebrew-sill";
      flake = false;
    };
    llm-profile = {
      url = "github:stackptr/llm-profile";
      flake = false;
    };
    zed-nova-theme = {
      url = "github:stackptr/zed-nova-theme";
      flake = false;
    };
  };

  outputs = inputs @ {flake-parts, ...}:
    flake-parts.lib.mkFlake {inherit inputs;} ({
      config,
      withSystem,
      moduleWithSystem,
      ...
    }: {
      imports = [
        inputs.git-hooks-nix.flakeModule
      ];

      flake = let
        inherit (import ./lib/hosts.nix inputs) mkNixosHost mkDarwinHost;
      in {
        nixosConfigurations = {
          zeta = mkNixosHost {
            hostname = "zeta";
            system = "aarch64-linux";
            username = "mu";
            lightweight = true;
          };
          glyph = mkNixosHost {
            hostname = "glyph";
            system = "x86_64-linux";
            username = "mu";
          };
          spore = mkNixosHost {
            hostname = "spore";
            system = "x86_64-linux";
            username = "mu";
            lightweight = true;
          };
        };

        darwinConfigurations = {
          Rhizome = mkDarwinHost {
            hostname = "Rhizome";
            username = "corey";
          };

          Stroma = mkDarwinHost {
            hostname = "Stroma";
            username = "corey";
          };

          lobtop = mkDarwinHost {
            hostname = "LOB-MG2QJH49W7";
            username = "corey.johns";
            configDir = "lobtop";
          };
        };

        deploy = {
          remoteBuild = false;

          nodes = {
            glyph = {
              hostname = "glyph";
              sshUser = "root";
              profiles.system = {
                user = "root";
                path =
                  inputs.deploy-rs.lib.x86_64-linux.activate.nixos
                  inputs.self.nixosConfigurations.glyph;
              };
            };

            spore = {
              hostname = "spore";
              sshUser = "root";
              profiles.system = {
                user = "root";
                path =
                  inputs.deploy-rs.lib.x86_64-linux.activate.nixos
                  inputs.self.nixosConfigurations.spore;
              };
            };

            zeta = {
              hostname = "zeta";
              sshUser = "root";
              profiles.system = {
                user = "root";
                path =
                  inputs.deploy-rs.lib.aarch64-linux.activate.nixos
                  inputs.self.nixosConfigurations.zeta;
              };
            };
          };
        };

        # docs/ports.md, written by scripts/ports
        ports = import ./lib/ports.nix {
          inherit (inputs.nixpkgs) lib;
          inherit (inputs.self) nixosConfigurations darwinConfigurations;
          network = import ./lib/network.nix;
        };

        checks =
          builtins.mapAttrs
          (system: deployLib: deployLib.deployChecks inputs.self.deploy)
          inputs.deploy-rs.lib;

        # The binary cache is set per host in modules/base/nix-config.nix
        # (glyph reads it locally), and in the CI workflows.
        nixConfig = {
          experimental-features = ["nix-command" "flakes"];
        };
      };

      systems = import inputs.systems;
      perSystem = {
        pkgs,
        inputs',
        config,
        system,
        ...
      }: {
        _module.args.pkgs = import inputs.nixpkgs {
          inherit system;
          overlays = import ./overlays;
          config.allowUnfreePredicate = pkg:
            builtins.elem (inputs.nixpkgs.lib.getName pkg) [
              "obsidian-headless"
            ];
        };

        packages.obsidian-headless = pkgs.obsidian-headless;

        devShells = {
          default = pkgs.mkShell {
            packages =
              [
                inputs'.agenix.packages.default
                pkgs.age-plugin-yubikey
                pkgs.just
              ]
              ++ config.pre-commit.settings.enabledPackages;
            shellHook = ''
              ${config.pre-commit.shellHook}
              # Settings are tracked; only (re)install when Entire's git hooks are missing.
              if ! grep -qs entire "$(git rev-parse --git-path hooks 2>/dev/null)/prepare-commit-msg"; then
                entire enable -y --agent claude-code >/dev/null 2>&1 || true
              fi
            '';
          };
        };
        formatter = let
          inherit (config.pre-commit.settings) package configFile;
        in
          pkgs.writeShellScriptBin "pre-commit-run" ''
            ${pkgs.lib.getExe package} run --all-files --config ${configFile}
          '';
        # No git hook: it reads a config symlink that only the checkout where
        # the devShell ran has, so commits in other worktrees failed. `nix fmt`
        # runs the same hooks, and CI's lint job checks them.
        pre-commit.settings.install.enable = false;
        pre-commit.settings.hooks = {
          alejandra = {
            enable = true;
            args = [
              "--quiet"
            ];
          };
          nil.enable = true;
          statix.enable = true;
        };
      };
    });
}
