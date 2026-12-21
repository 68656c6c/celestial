# Structure

How the repo fits together and where a change goes. Installing is in [install.md](install.md), deploy and CI in [delivery.md](delivery.md). The detail of each module is in the comments next to it.

Four things here are not stock NixOS:

- **attic**: the self-hosted binary cache
- **Pangolin**: the self-hosted tunnel that publishes attic and other lab services
- **noctalia**: the desktop shell on top of niri
- **Chaotic Nyx**: the third-party package set io takes its CachyOS kernel from

## How a machine is built

`flake.nix` treats every folder under `system/per_host/` as a host and builds each with `mkHost`. Every host gets the same shared layers; only its hardware file and its own folder differ.

```mermaid
flowchart TD
    flake["flake.nix<br/>entry point"]
    hosts["system/per_host/*<br/>one folder per machine: io, ganymedes, nymphe, aphrodite"]
    mkHost{{"mkHost<br/>build recipe, once per machine"}}

    flake --> hosts --> mkHost

    subgraph pkgset["Package set"]
        nixpkgs["nixpkgs stable 26.11"]
        overlays["overlays/<br/>newer versions of selected apps<br/>+ diy-packages/ as pkgs.diy"]
        millennium["Millennium overlay<br/>Steam plugin loader"]
        nixpkgs --> overlays --> millennium
    end

    flake --> pkgset
    pkgset --> mkHost

    subgraph nixos["System configuration"]
        system["system/<br/>baseline for every machine"]
        imports["imports/<br/>third-party modules"]
        diymods["diy-modules/<br/>custom settings"]
        hw["hardware file<br/>disks, drivers, generated"]
        perhost["system/per_host/name/<br/>what makes this machine different"]
        imports --> diymods
    end

    mkHost --> system & imports & hw & perhost

    subgraph hm["User configuration via home-manager"]
        user["user/artesia/"]
        uimports["imports/<br/>third-party user modules"]
        programs["programs/<br/>one file per application"]
        ucfg["user_artesia_configuration.nix<br/>cursor, theme, portals"]
        user --> uimports & programs & ucfg
    end

    mkHost --> hm
    perhost -.->|"monitors, cursor size,<br/>laptop switch"| diymods
    diymods -.->|"read by"| programs
```

Adding a file is enough in `system/`, `system/per_host/<name>/`, `diy-modules/`, `diy-packages/` and `user/artesia/programs/`: each picks up every `.nix` file in its folder. The split into `configurations`, `packages`, `programs` and `services` is only a convention for finding things.

## Hosts

| Host | Type | Compositor | In short |
|---|---|---|---|
| io | desktop | niri, Umbriel | NVIDIA, three monitors, CachyOS LTS kernel, Sunshine, label printer, VM and media tools, ext4, dual boot with Windows |
| ganymedes | laptop | niri, sway, Umbriel | Intel with the GTX 970M on PRIME offload, patched speaker wiring |
| nymphe | laptop | sway, Umbriel | the light one: no xwayland, no game launchers, foot, tablet mode, webcam stream for OBS |
| aphrodite | laptop | niri, Umbriel | encrypted disk on the TPM, Secure Boot, fingerprint unlock, boot animation |

## Layers

| Folder | What it does |
|---|---|
| `system/` | The baseline every host gets, in four files by kind: `configurations`, `packages`, `programs`, `services` |
| `system/per_host/<name>/` | What makes one host different, in the same four files, plus its generated `hardware-configuration.<name>.nix` (kernel modules and microcode only; disks come from `host.disk`). It can override the baseline and the user layer, as nymphe does for its terminal |
| `diy-modules/` | Defines the `host.*` options the per-host files fill in. See below |
| `imports/` | Loads the third-party modules (home-manager, sops-nix, disko, lanzaboote) and `diy-modules/` |
| `overlays/` | Swaps selected packages for their unstable version, system-wide, and provides `pkgs.diy` from `diy-packages/`. For an app only one file uses, write `unstable.<name>` there instead |
| `user/artesia/` | The home-manager layer, the same on every host. See below |
| `disko/layout.nix` | The one disk layout: ESP, root, optional swap, mounted by GPT partition label |
| `installer/` | Builds the ISO. It carries no configuration: it clones this repo, reads `lib.hostFacts` and runs `scripts/setup-host.sh` |

### `diy-modules/`

Three kinds of module:

| Kind | Options | How it works |
|---|---|---|
| Machine facts | `host.monitors`, `host.cursor`, `host.dmi`, `host.disk`, `host.gpu` | Stated once per host and read back elsewhere: niri and sway write their output blocks from `host.monitors`, disko takes its layout from `host.disk`, the installer finds the host by `host.dmi` |
| Feature switches | `host.laptop`, `host.fastboot`, `host.secureboot`, `host.bootsplash`, `host.gaming`, `host.upgrade`, `host.tablet`, `host.cameraStream`, `host.eac`, `host.windows`, `host.nas` | One option bundles several settings |
| Switched on by a secret | `host_backup.nix`, `host_atuin.nix`, `host_github.nix`, `host_hassio.nix`, `host_bitwarden.nix` | No option: each is on once `secrets.yaml` holds its secret (`host.secrets.has "<name>"`). The secret it wants is in its top comment |

`pangolin_client.nix` and `zen_browser.nix` (the package and its `/etc` policies) have no option and are on everywhere.

### `user/artesia/`

- `programs/`: one file per application.
- `lib/`: what several of them share. `monitors.nix` turns `host.monitors` into compositor settings. `session.nix` holds the Wayland session variables and the Bitwarden SSH agent socket, which `system/` reads as well.
- `niri.nix`, `sway.nix` and `umbriel.nix` only apply where the host enables that compositor. Umbriel is on everywhere, as a session picked at the login screen.
- `niri.nix` holds every bind in one table. The config and niri's hotkey overlay are generated from it. `umbriel.nix` repeats those binds by hand in Umbriel's action names.
- Umbriel and Luciole come from their own flakes, pinned to a release tag in `flake.nix`. When editing `umbriel.nix`, take keys and actions from that tag (`docs/user/` in the source, or `umbriel config schema` on a host), not from the website, which describes main.

## Where does a change go?

| Change | File |
|---|---|
| Something every machine should have | `system/system_<kind>.nix` |
| Something only one machine needs | `system/per_host/<name>/<name>_<kind>.nix` |
| A new machine, or a reinstall | boot the installer stick; `scripts/setup-host.sh` for a machine that already runs NixOS |
| The disk layout | `disko/layout.nix`, per-host knobs in `host.disk` |
| A machine fact the user configuration needs | new option in `diy-modules/host_*.nix`, set it per machine, read it in `user/` |
| A feature some machines switch on, with several parts | feature switch in `diy-modules/`, like `host.laptop` |
| An application's own settings | `user/artesia/programs/<application>.nix` |
| Software nixpkgs lacks | a `.nix` file in `diy-packages/`, it becomes `pkgs.diy.<file name>` |
| A VS Code extension | its Marketplace id in `programs.vscode.marketplaceExtensions`, `system/system_programs.nix`; CI pins the version |
| A newer version of an app on every machine | `overlays/default.nix` |
| A package nixpkgs marks insecure | `<stable or unstable>.<name> = true` in `overlays/permit.nix` |
| A module that switches on when a secret exists | `lib.mkIf (config.host.secrets.has "<name>")` in the module, the secret in `secrets/secrets.yaml` |
| A session variable every compositor should set | `user/artesia/lib/session.nix` |
| A binary cache, its URL or its key | `caches.json` |
| An app CI should keep on its newest release | an entry in `diy-packages/nvfetcher.toml`; the package takes `version` and `src` from `sources.<name>` |

## Secrets

- One sops file, `secrets/secrets.yaml`, encrypted for every host's age key (`/var/lib/sops-nix/key`) and a backup key. `.sops.yaml` lists the keys.
- A secret switches its own wiring on by being present in the file: `host.secrets.has "<name>"`, from `host_secrets.nix`.
- `host.secrets.readable` is true only when this host's key can really decrypt the file. Until then the host logs in with a password hash stored next to the key. `scripts/rekey.sh` on an enrolled host ends that.
