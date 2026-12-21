{
  description = "I just work here";

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-26.11/nixexprs.tar.zst";
    unstable.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Secure Boot: signs the boot files with the machine's own keys
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.pre-commit.follows = "";
    };
    # CachyOS kernels, prebuilt against their own nixpkgs (no nixpkgs follows on purpose)
    chaotic = {
      url = "github:chaotic-cx/nyx/nyxpkgs-unstable";
      inputs.home-manager.follows = "home-manager";
    };
    millennium = {
      url = "github:SteamClientHomebrew/Millennium?dir=packages/nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Floating windows that follow the active workspace (niri has no sticky windows)
    niri-float-sticky = {
      url = "github:probeldev/niri-float-sticky";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # CachyOS's signed EAC kernel, its signed modules and systemd-boot, as
    # pkgs.cachyosKernels (host.eac). Their nixpkgs is not used.
    cachyos-kernel = {
      url = "github:xddxdd/nix-cachyos-kernel";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Its NixOS module replaces nixpkgs' (disabledModules), its home-manager
    # module writes the config. On release tags, which main does not follow
    # (it renames keys); update-flake.yml moves them to the newest release.
    umbriel = {
      url = "github:noctalia-dev/umbriel/v1.0.0";
      inputs.nixpkgs.follows = "unstable";
    };
    luciole = {
      url = "github:noctalia-dev/luciole/v1.1.0";
      inputs.nixpkgs.follows = "unstable";
    };
    # Colour picker that names colours and shows them as colour-blind eyes see
    # them, with its noctalia plugin (pkgs.huepick). On release tags too; fenix
    # only serves its Android shell.
    huepick = {
      url = "github:68656c6c/huepick/v0.3.0";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.fenix.follows = "";
    };
    # Every extension on the VS Code Marketplace, as pkgs.nix-vscode-extensions
    nix-vscode-extensions = {
      url = "github:nix-community/nix-vscode-extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      nixpkgs,
      unstable,
      ...
    }:

    let
      system = "x86_64-linux";
      lib = nixpkgs.lib;

      permit = import ./overlays/permit.nix;
      nixpkgsConfig = channel: {
        allowUnfree = true;
        allowInsecurePredicate = pkg: permit.${channel}.${lib.getName pkg} or false;
      };

      unstablePkgs = import unstable {
        inherit system;
        config = nixpkgsConfig "unstable";
      };

      overlays = [
        (import ./overlays {
          unstable = unstablePkgs;
          niri-float-sticky = inputs.niri-float-sticky.packages.${system}.default;
          huepick = inputs.huepick.packages.${system}.default;
        })
        inputs.millennium.overlays.default
        inputs.nix-vscode-extensions.overlays.default
        inputs.cachyos-kernel.overlays.default
      ];

      # Only for the flake's own outputs (packages, checks, formatter).
      # Hosts build their package set through the nixpkgs module below.
      pkgs = import nixpkgs {
        inherit system overlays;
        config = nixpkgsConfig "stable";
      };

      # Every directory under system/per_host is a host, and every .nix file
      # in it is part of that host.
      hosts = lib.attrNames (
        lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./system/per_host)
      );
      nixFilesIn =
        dir:
        map (file: dir + "/${file}") (
          lib.filter (lib.hasSuffix ".nix") (lib.attrNames (builtins.readDir dir))
        );

      mkHost =
        name:
        lib.nixosSystem {
          specialArgs = {
            inherit inputs;
            unstable = unstablePkgs;
          };

          modules = [
            {
              nixpkgs = {
                hostPlatform = system;
                config = nixpkgsConfig "stable";
                inherit overlays;
              };
            }
            ./system
            ./imports
          ]
          ++ nixFilesIn ./system/per_host/${name}
          ++ [
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                # activate at login instead of during the switch
                startAsUserService = true;
                extraSpecialArgs = {
                  inherit inputs;
                  unstable = unstablePkgs;
                };
                users.artesia = import ./user/artesia;
                backupFileExtension = "backup";
                overwriteBackup = true;
              };
            }
          ];
        };

      nixosConfigurations = lib.genAttrs hosts mkHost;

      # Bootable image that installs one of the hosts above, or creates a new
      # one. It clones this repo when it runs, so it only needs rebuilding when
      # installer/ or the lock changes.
      installer = lib.nixosSystem {
        specialArgs = {
          inherit inputs;
        };
        modules = [
          {
            nixpkgs = {
              hostPlatform = system;
              config.allowUnfree = true;
            };
          }
          ./installer
        ];
      };

      # nvfetcher writes diy-packages/_sources, it is not ours to lint or format
      lintFiles = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.difference (lib.fileset.fileFilter (
          file: file.hasExt "nix" || file.hasExt "sh" || file.hasExt "yml" || file.hasExt "nu"
        ) ./.) ./diy-packages/_sources;
      };
    in
    {
      formatter.${system} = pkgs.nixfmt-tree.override {
        settings.global.excludes = [ "diy-packages/_sources/*" ];
      };

      packages.${system}.installer-iso = installer.config.system.build.isoImage;

      # What the installer needs to know about each host: which machine it is
      # and how its disk is laid out. `nix eval --json .#lib.hostFacts`
      lib.hostFacts = lib.mapAttrs (_: host: {
        inherit (host.config.host) dmi disk;
        secureboot = host.config.host.secureboot.enable;
      }) nixosConfigurations;

      # The pin file scripts/update-vscode-extensions.sh writes. The extension
      # list is the same on every host, so any of them will do.
      lib.vscodeMarketplacePins =
        nixosConfigurations.${lib.head hosts}.config.system.build.vscodeMarketplacePins;

      checks.${system} = {
        lint =
          pkgs.runCommand "celestial-lint"
            {
              nativeBuildInputs = with pkgs; [
                deadnix
                nixfmt
                shellcheck
                actionlint
                nushell
              ];
            }
            ''
              cd ${lintFiles}
              deadnix --fail --no-lambda-arg .
              find . -name '*.nix' -exec nixfmt --check {} +
              # install.sh has no shebang, writeShellApplication supplies it
              find . -name '*.sh' -exec shellcheck --shell=bash {} +
              actionlint .github/workflows/*.yml
              # deploy.nu is loaded by every nushell session: it has to parse
              export HOME=$TMPDIR
              nu --no-config-file -c 'for f in (glob **/*.nu) { if not (nu-check $f) { print $"($f) does not parse"; exit 1 } }'
              touch $out
            '';

        # host.upgrade end to end in a VM: nixos-rebuild, polkit, the states
        upgrade = pkgs.testers.runNixOSTest (
          import ./tests/upgrade.nix { module = ./diy-modules/host_upgrade.nix; }
        );
      };

      inherit nixosConfigurations;
    };
}
