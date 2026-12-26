# Delivery

How a change gets from a commit to every machine.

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

    main -->|"on push"| ci["GitHub Actions: build-hosts.yml<br/>lint next to one job for every machine"]
    ci -->|"push token"| pangolin["tailnet<br/>attic.cl2.artesia.cloud"]
    pangolin --> attic[("attic binary cache")]
    upd["GitHub Actions: update-flake.yml<br/>daily"] -->|"lock and app pins,<br/>then build-hosts.yml"| ci
    upd -->|"pushed once built"| main

    attic -->|"host.upgrade: download the packages,<br/>build the glue locally<br/>(lab network or Pangolin client)"| hostsbox["io / ganymedes / nymphe / aphrodite"]
    ci --> cachix[("cachix<br/>slow builds only")] --> hostsbox
    secrets -->|"decrypted when the config is applied<br/>with /var/lib/sops-nix/key"| hostsbox
```

Two words used below:

- **attic** is the self-hosted binary cache. **cachix** is a small public one (5 GB) for the few packages that take long to build.
- **Glue** is what assembles a system out of packages: units, `/etc`, system-path, home-manager's files. These are the derivations marked `preferLocalBuild` or `allowSubstitutes = false` (`scripts/real-builds.jq` picks them out). Glue builds in seconds, so CI skips it and each host builds its own.

## Deploy

`deploy "message"` in nushell (`scripts/deploy.nu`):

1. Pulls and rebases onto origin.
2. Formats and builds the lint check (`checks.x86_64-linux.lint`). It does not evaluate the hosts; CI does.
3. Switches the current machine.
4. Commits with that message and pushes.

## CI builds

`.github/workflows/build-hosts.yml` runs on every push to `main` and on pull requests. A push that only touches documentation builds nothing.

- It runs `nix flake check` next to one build job for all hosts.
- That job builds the packages no cache has, not the glue, and pushes them to attic. What hosts share is built once.
- There is no split between shared and per-host files: the cache already tells what a commit changed, per package.
- The slow packages (`CACHIX_PACKAGES` in `scripts/build-hosts.sh`) also go to cachix.
- Pull requests from this repository push too, so the merge has nothing left to build. Forks and Dependabot build without pushing.
- With attic out of reach the packages are still built, the slow ones go to cachix, and the run ends red.
- A manual run can also assemble every host's whole system, glue included.

## Hosts follow main

`host.upgrade` (`diy-modules/host_upgrade.nix`) runs every hour on every machine:

1. It looks at main. Nothing new: one git request, no notification.
2. It evaluates its own system for the newest commit and dry-runs it.
3. If anything but glue would be built, CI has not pushed it yet. The run waits for the next hour and compiles nothing.
4. Otherwise it downloads the packages, builds the glue and makes the result the boot default.

Also:

- `upgrade` does it now.
- An upgrade that was never booted is replaced by the next one, so the boot menu keeps the systems that ran. Generations made by hand stay.
- A machine on a generation made by hand is left alone until `upgrade` is run there.
- The checkout in `~/.dotfiles` is fast-forwarded every hour too, when it is on main without local commits. In any other state it is left alone; `nos` and `deploy` pull first anyway.
- Every notification also lands in `journalctl -u celestial-upgrade` as `notifying: …`.
- `tests/upgrade.nix` runs the unit in a VM as part of `nix flake check`.

So a host runs the system it assembled itself, not a store path CI built. CI proves every package builds; `nix flake check` and the host evaluations prove the system evaluates.

## Scheduled updates

`.github/workflows/update-flake.yml` runs daily. It bumps the pinned apps every time, and `flake.lock` once its nixpkgs is a week old. An input that is broken upstream stays where it was; the rest still go out. GitHub tends to start it hours after the scheduled time.

1. It builds what every host needs. A lock bump also assembles every host's whole system, as proof the glue still comes together.
2. Only if that passes it pushes the commit to main, rebased when main has moved.
3. It starts `installer.yml` for a lock bump, and `build-hosts.yml` when it had to rebase. It has to: a push made with the workflow token starts no workflow.

A red run is an update that did not land; main stays as it was and the next day's run tries again. When nixpkgs on main is over 14 days old, every host says so.

The pinned apps go through `scripts/update-sources.sh`: nvfetcher reads `diy-packages/nvfetcher.toml` and writes `diy-packages/_sources/` (generated, never edited by hand). pangolin-cli only takes a new version in `pangolin-cli.json` once its Go dependency hash is known.

Dependabot keeps the action pins current.

## Caches

URLs and keys live in `caches.json`, read by the hosts, the installer, the workflows and `scripts/build-hosts.sh`.

| Who | How it reaches attic |
|---|---|
| Hosts | No token: the cache is public to read. `attic.cl2.artesia.cloud` answers on the lab network directly and through the Pangolin client from outside; without either it does not answer |
| CI | Joins the tailnet as a short-lived `tag:github-ci` device and pushes with `ATTIC_TOKEN` |
| Installer image | It has neither tailnet nor Pangolin: it gets the slow builds from cachix and builds the rest |

## Repository settings

| Setting | What it is |
|---|---|
| secret `ATTIC_TOKEN` | attic token with push rights |
| secrets `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET`, optional | a Tailscale OAuth client that owns `tag:github-ci`. The ACL lets that tag reach attic on 443 only. Without it attic has to be reachable from the internet |
| secret `CACHIX_AUTH_TOKEN` | push token for the public `celestial` cachix cache. The run warns when it is missing or a push fails |
| variable `ATTIC_PUBLIC_URL`, optional | where CI reaches attic. Default: `attic.server` in `caches.json` |
| "Workflow permissions" | `update-flake.yml` pushes to main with the workflow token, so main takes no rule that requires a pull request |
