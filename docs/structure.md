# Structure

How the repo fits together and where a change goes. The procedures (installing, the key stick, Secure Boot) are in the [README](../README.md); the detail of each module is in the comments next to it.

Four things here are not stock NixOS: **attic** is the self-hosted binary cache, **Pangolin** the self-hosted tunnel that publishes it (and other lab services), **noctalia** the desktop shell on top of niri, and **Chaotic Nyx** the third-party package set io takes its CachyOS kernel from.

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

`system/`, `system/per_host/<name>/`, `diy-modules/`, `diy-packages/` and `user/artesia/programs/` pick up every `.nix` file in their folder, so adding a file is enough. The split into `configurations`, `packages`, `programs` and `services` is a convention for finding things, not something the imports depend on.

## Layers

**`system/`** is the baseline every host gets, split by kind: `configurations`, `packages`, `programs`, `services`.

**`system/per_host/<name>/`** is what makes one host different, in the same four files, plus its generated `hardware-configuration.<name>.nix` (kernel modules and microcode only; disks come from `host.disk`). It can override the baseline and the user layer, as nymphe does for its terminal.

| Host | Type | Compositor | In short |
|---|---|---|---|
| io | desktop | niri, Umbriel | NVIDIA, three monitors, CachyOS LTS kernel, Sunshine, label printer, VM and media tools, ext4, dual boot with Windows |
| ganymedes | laptop | niri, sway, Umbriel | Intel with the GTX 970M on PRIME offload, patched speaker wiring |
| nymphe | laptop | sway, Umbriel | the light one: no xwayland, no game launchers, foot, tablet mode (`host.tablet`), webcam stream for OBS (`host.cameraStream`) |
| aphrodite | laptop | niri, Umbriel | encrypted disk on the TPM, Secure Boot, fingerprint unlock, boot animation |

**`diy-modules/`** defines the `host.*` options the per-host files fill in. Machine facts (`host.monitors`, `host.cursor`, `host.dmi`, `host.disk`, `host.gpu`) are stated once per host and read back elsewhere: the niri and sway configs write their output blocks from `host.monitors`, disko takes its layout from `host.disk`, the installer finds the host by `host.dmi`. Feature switches (`host.laptop`, `host.fastboot`, `host.secureboot`, `host.bootsplash`, `host.gaming`, `host.upgrade`, `host.tablet`, `host.cameraStream`, `host.eac`, `host.windows`, `host.nas`) bundle several settings behind one option; sway's waybar only shows the tablet and camera buttons where those two are on. `pangolin_client.nix` and `zen_browser.nix` (the package and its `/etc` policies) have no option and are on everywhere. `host_backup.nix`, `host_atuin.nix`, `host_github.nix` and `host_hassio.nix` have no option either: each switches on once `secrets.yaml` holds its secret, which it asks `host.secrets.has "<name>"`; the secret it wants is in its top comment. `host_secrets.nix` provides that, and `host.secrets.readable`, true only when this host's key can really decrypt the file.

**`imports/`** loads the third-party modules (home-manager, sops-nix, disko, lanzaboote) and `diy-modules/`.

**`overlays/`** swaps selected packages for their unstable version, system-wide, and provides `pkgs.diy` from **`diy-packages/`** (software nixpkgs lacks). For an app only one file uses, write `unstable.<name>` there instead.

**`user/artesia/`** is the home-manager layer, the same on every host: one file per application under `programs/`, and under `lib/` what several of them share: `monitors.nix` turns `host.monitors` into compositor settings, `session.nix` holds the Wayland session variables and the Bitwarden SSH agent socket, which `system/` reads as well. `niri.nix`, `sway.nix` and `umbriel.nix` only apply where the host enables that compositor; Umbriel is on everywhere, as a session picked at the login screen. `niri.nix` holds every bind in one table, from which the config and niri's hotkey overlay are generated. Umbriel and Luciole come from their own flakes, pinned to a release tag in `flake.nix`: when editing `umbriel.nix`, take keys and actions from that tag (`docs/user/` in the source, or `umbriel config schema` on a host), not from the website, which describes main. umbriel.nix repeats niri.nix's binds by hand in Umbriel's action names.

**`disko/layout.nix`** is the one disk layout: ESP, root, optional swap, mounted by GPT partition label.

**`installer/`** builds the ISO. It carries no configuration: it clones this repo, reads `lib.hostFacts` and runs `scripts/setup-host.sh`.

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

## Secrets and delivery

```mermaid
flowchart LR
    subgraph repo["Repo"]
        sopscfg[".sops.yaml<br/>one key per machine + backup key"]
        secrets["secrets/secrets.yaml<br/>readable by every machine"]
        sopscfg --> secrets
    end

    setup["installer stick<br/>runs scripts/setup-host.sh"] -->|"hardware file, age key,<br/>per-host folder, key entries"| repo

    deploy["scripts/deploy.nu<br/>nix fmt, lint,<br/>switch, commit, push"] --> main[("main branch on GitHub")]
    deploy -->|"apply config"| local["current machine"]

    main -->|"on push"| ci["GitHub Actions: build-hosts.yml<br/>lint next to one job per machine"]
    ci -->|"push token"| pangolin["tailnet<br/>attic.cl2.artesia.cloud"]
    pangolin --> attic[("attic binary cache")]
    upd["GitHub Actions: update-flake.yml<br/>daily"] -->|"lock and app pins,<br/>then build-hosts.yml"| ci
    upd -->|"pull request with the new lock,<br/>merged once built"| main

    attic -->|"host.upgrade: download the packages,<br/>build the glue locally<br/>(lab network or Pangolin client)"| hostsbox["io / ganymedes / nymphe / aphrodite"]
    ci --> cachix[("cachix<br/>slow builds only")] --> hostsbox
    secrets -->|"decrypted when the config is applied<br/>with /var/lib/sops-nix/key"| hostsbox
```

**Secrets.** One sops file, encrypted for every host's age key (`/var/lib/sops-nix/key`) and a backup key. A secret switches its own wiring on by being present in the file (`host.secrets.has`, above). A host whose key cannot read the file yet (`host.secrets.readable` is false) logs in with a password hash stored next to the key, until `scripts/rekey.sh` has run on an enrolled host.

**Deploy.** `deploy "message"` (`scripts/deploy.nu`) pulls and rebases onto origin, formats, builds the lint check (`checks.x86_64-linux.lint`), switches the current machine and only then commits and pushes. CI runs the full `nix flake check` next to the builds on that push, builds the packages no cache has (not the glue) and fills the caches. The weekly lock bump also assembles every host's whole system, as a safety net for what only the glue shows (activation, `/etc` collisions); a manual run of `build-hosts.yml` can ask for that too. The other machines follow main by themselves (`host.upgrade`, hourly, silent when nothing is new): each evaluates its own system for the newest commit and dry-runs it. If anything but glue (the `preferLocalBuild` or `allowSubstitutes = false` derivations: units, `/etc`, system-path, home-manager's files) would be built, CI has not pushed it yet and the run waits; otherwise it downloads the packages, builds the glue in seconds and makes the result the boot default. So a host runs the system it assembled, not a store path CI built; CI proves every package builds, `nix flake check` and the host evaluations prove the system evaluates. A machine on a generation made by hand is left alone until `upgrade` is run there. `tests/upgrade.nix` runs that unit in a VM as part of `nix flake check`.

**Updates.** `update-flake.yml` bumps `flake.lock`, and the pinned apps through `scripts/update-sources.sh`: nvfetcher reads `diy-packages/nvfetcher.toml` and writes `diy-packages/_sources/` (generated, never edited by hand), and pangolin-cli only takes the new version in `pangolin-cli.json` once its Go dependency hash is known; what it bumps on which day is in the comment at the top of the workflow. GitHub tends to start it hours after the time in its schedule. It builds what every host needs first and opens a pull request only if that passes, then merges it and starts `build-hosts.yml` and, for a lock bump, `installer.yml` on main: a merge made with the workflow token starts no push workflow. A pull request left open is one that did not merge cleanly. The hosts take it within the hour.

**Cache access.** The cache URLs and keys live in `caches.json`, read by the hosts, the installer, `scripts/build-hosts.sh` and the workflows. `attic.cl2.artesia.cloud` resolves to attic directly on the lab network and goes through the Pangolin client from outside; without either the name does not answer. The cache is public to read, so hosts pull without a token; only the push from CI needs one (`ATTIC_TOKEN`). The installer image has neither tailnet nor Pangolin: it gets the slow builds from cachix and builds the rest. The CI runner joins the tailnet as a short-lived `tag:github-ci` device (`TS_OAUTH_*` secrets) and reaches attic there under the same name.
