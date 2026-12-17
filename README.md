# Celestial

My NixOS stack: one flake, home-manager, niri with noctalia, or sway, four machines.

## Folder structure
```
  caches.json     - binary cache URLs and keys, read by the hosts, the installer, the workflows and build-hosts.sh
  diy-modules     - the host.* options: machine facts, feature switches, and modules a secret switches on
  diy-packages    - software not in nixpkgs, one file each, used as pkgs.diy.<file name>
  disko           - the one disk layout every host uses (ESP, root, optional swap)
  docs            - how the repo fits together
  imports         - third-party modules every host loads
  installer       - bootable image that installs a host, new or existing
  overlays        - unstable versions of a few apps, and the diy package set
  scripts         - install, key, deploy and update helpers
  secrets         - sops-encrypted, only readable by my machines
  system          - the shared baseline and one folder per host
  tests           - NixOS VM tests, run by `nix flake check`
  user            - home-manager config for the artesia user
  wallpapers      - rotated by noctalia
```

See [docs/structure.md](docs/structure.md) for the long version.

## Daily use
```
nix fmt            # format every .nix file
nix flake check    # deadnix, nixfmt --check, shellcheck, actionlint, the VM test of host.upgrade; CI runs this next to the builds
nh os switch       # apply to the current machine
```
`deploy "message"` in nushell (defined in `scripts/deploy.nu`) pulls and rebases first, formats, runs the lint (not the host evaluation, CI does that), switches, then commits with that message and pushes. CI builds and caches.

The other machines follow by themselves (`host.upgrade`, `diy-modules/host_upgrade.nix`): every hour each looks at main, builds its own system for it and makes it the boot default. Every package comes from a cache; only the glue is built there, in seconds (nymphe's 55 glue derivations take about 5 s on io). A run with nothing new is one git request and no notification; every notification also lands in `journalctl -u celestial-upgrade` as `notifying: …`. A dry run comes first: if anything but glue would be built, CI has not pushed it yet and the machine waits for the next run, compiling nothing, and a machine running a generation made by hand is left alone. `upgrade` does it now, also over a generation made by hand. The checkout does not follow: on such a machine `git pull` comes before any switch by hand, and `nos` refuses a checkout that is behind.

Mod+Slash searches the hotkeys in the launcher, Mod+Shift+Slash shows niri's own overlay; both come from the bind table in `user/artesia/programs/niri.nix`.

## CI
GitHub Actions evaluates every host on each push to `main`, builds what no cache has except the glue that assembles a system (units, `/etc`, system-path, home-manager's files: the derivations marked `preferLocalBuild` or `allowSubstitutes = false`, picked out by `scripts/real-builds.jq`) and pushes it to attic over the tailnet, and the few packages that take long to build (`CACHIX_PACKAGES` in `scripts/build-hosts.sh`) to cachix, which is 5 GB (`.github/workflows/build-hosts.yml`); pull requests from this repository push too, so the merge has nothing left to build; forks and Dependabot build without pushing. A push that only touches documentation builds nothing. With attic out of reach the packages are still built, its slow packages go to cachix, and the run ends red. `update-flake.yml` bumps `flake.lock` and the pinned apps on a schedule (what, and on which days, is in the comment at its top), builds everything (on the weekly lock bump every host's whole system as well, as a check that the glue the hosts build still assembles), opens a pull request per kind and merges it itself, then starts the builds on main (a merge made with the workflow token triggers no push workflow). A pull request it could not merge stays open for a hand. Within the hour every machine has it as its boot default. Dependabot keeps the action pins current.

| Repository setting | What it is |
|---|---|
| secret `ATTIC_TOKEN` | attic token with push rights. The cache is public to read, so only the push needs it |
| secrets `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET`, optional | a Tailscale OAuth client that owns `tag:github-ci`. With it each build job joins the tailnet as a short-lived `tag:github-ci` device and reaches the machine named `attic` there; the ACL lets `tag:github-ci` reach attic on 443 only. Without it attic has to be reachable from the internet |
| secret `CACHIX_AUTH_TOKEN` | push token for the public `celestial` cachix cache. With it the slow builds also land there, so an install or switch away from the lab downloads those and builds only the quick rest; the run warns when it is missing or a push fails |
| setting "Allow GitHub Actions to create and approve pull requests" | Settings, Actions, General. `update-flake.yml` opens and merges its pull requests with the workflow token |
| variable `ATTIC_PUBLIC_URL`, optional | where CI reaches attic, default `attic.server` in `caches.json` |

Hosts pull from attic without a token, the cache is public to read, but its name only answers on the lab network, over the tailnet or through the Pangolin client.

## Installing a host
New machine or reinstall, it is the same stick. Download `celestial-installer.iso` from the [installer release](https://github.com/68656c6c/celestial/releases/tag/installer) (the `.sha256` next to it is for checking the download), `dd` it to a stick and boot it. The installer clones this repo when it runs, so the stick does not go stale when hosts change; CI only rebuilds it when `installer/`, `flake.nix` or the lock changes.

It asks everything before it touches the disk, then runs by itself:

1. Network. Ethernet just works. On a reinstall it reuses the wifi the old install knew. Otherwise it offers the `nmtui` wifi menu.
2. Host. A machine whose DMI product name is in some host's `host.dmi` is recognised. A new machine with a key stick prepared for it (below) takes its name from that key. A reinstall of a host without `host.dmi` goes by the install it finds on the disk. Otherwise it asks for a name: an existing one installs that host here, a new one creates the host. A new host is filled in from what the hardware reports (hardware file, DMI name, GPU, laptop or not, connected screens), so it is recognised by itself from then on.
3. Password, only when the host's age key cannot read the secrets yet. A reinstall keeps the key of the install it replaces (it asks for the old disk passphrase if that install is encrypted), so one stick is enough.
4. It shows the disk it is about to wipe and counts down 15 seconds.

Then disko, `nixos-install`, reboot. The repo ends up in `~/.dotfiles` with whatever was generated, ready to commit.

A new host logs in with the password typed in step 3 until its key is enrolled:
```
new host:           cd ~/.dotfiles, commit, push
any enrolled host:  git pull && scripts/rekey.sh, commit, push
new host:           git pull && nh os switch
```
Before that first commit sign in to Bitwarden and switch on its SSH agent (commits are signed with the key it holds and pushed over ssh), and sign in once in the Pangolin tray app.

Then fill in what cannot be detected (screen scale and positions, extra packages) in `system/per_host/<hostname>/`, and `sudo tailscale up` if it should be on the tailnet. Hosts are discovered from the folders under `system/per_host/`, there is no list to maintain.

### The key stick
Optional second stick, any filesystem labelled `CEL_KEYS` (`mkfs.vfat -n CEL_KEYS /dev/sdX1`). With the host's key on it the install asks nothing and the secrets work from the first boot.

| On the stick | What it does | How it gets there |
|---|---|---|
| `keys/<host>.luks` | the disk passphrase of a host with `host.disk.encrypt` | a text file with the passphrase. Plain text next to the age key: whoever has the stick has the disk, so take it off again after the install |
| `keys/<host>.key` | the host's age key | `scripts/key-stick.sh <mountpoint>` on that host before wiping it, or `scripts/key-stick.sh <mountpoint> <newhost>` on any enrolled host to make and enroll a key for a machine that does not exist yet (commit and push after) |
| `wifi/*.nmconnection` | wifi without the menu | `sudo cp /etc/NetworkManager/system-connections/<name>.nmconnection` from a machine that knows the network |
| `celestial.bundle` | install commits that are not pushed | `git bundle create celestial.bundle HEAD main` |

### Encrypted disk and Secure Boot
Two per-host switches, both for a fresh install: `host.disk.encrypt` puts the root in LUKS (swap gets a throwaway key per boot) and `host.secureboot.enable` has lanzaboote sign the boot files with keys the installer creates in `/var/lib/sbctl`. The installer asks for the disk's recovery passphrase, or reads it from `keys/<host>.luks` on the key stick. A pre-switch check refuses an encrypted root on an install that was not made for it, and Secure Boot without keys.

After the install, `scripts/secure-host.sh` finishes the job; it looks at the machine's state and does or names the next step, so run it after each reboot:
```
1. first boot: type the disk passphrase, log in, run scripts/secure-host.sh. It says how to put the firmware in setup mode
2. back from the firmware: scripts/secure-host.sh enrolls the keys, reboot (Secure Boot is now on)
3. scripts/secure-host.sh binds the disk to the TPM, sealed to the Secure Boot state. From here it unlocks by itself
```
Secure Boot alone also goes onto an installed host: `sudo sbctl create-keys` there first, then the switch with `host.secureboot.enable`, then the steps above. `host.secureboot.extraDbCerts` adds others' certificates to what step 2 enrolls, for their signed boot files (io: the CachyOS EAC CA). Microsoft's are always enrolled: Windows and the graphics card's firmware need them.
The passphrase stays valid. If a firmware update makes the disk ask for it again, `scripts/secure-host.sh --again` binds the TPM anew.

Bound like this the disk unlocks for whoever switches the machine on, so the encryption covers a removed disk and the login screen is the rest. `scripts/secure-host.sh --pin` binds it with a PIN that is asked at every boot (`--no-pin` goes back); for a laptop that leaves the house that is the setting to have.

### Trying it first
`scripts/test-installer.sh` builds the image and boots it in a VM with an empty disk, installing the current commit. With a DMI product name as argument (`scripts/test-installer.sh "Predator G9-791"`) the VM poses as that machine.

### Converting a machine that already runs NixOS
Clone the repo to `~/.dotfiles` and run `scripts/setup-host.sh <hostname>`, the same script the installer uses. It tells you what is left: `scripts/label-disk.sh` so the existing partitions carry the GPT labels the mount table expects (only labels are written; root, the ESP and the active swap partition, zram is skipped), `host.disk.layout` set to what the root really is (`ext4`, or `btrfs` only with top-level `nix` and `home` subvolumes) and `host.disk.swapSize = null;` without a swap partition, then `nh os switch .#<hostname>`. Label before switching: otherwise the next boot waits for `disk-main-root`, and the way back is the previous generation (hold Space for the boot menu on fastboot hosts).

Anyone could clone and use this, but my secrets have no use to you and the structure is whatever made sense to me at the time.

## AI use
The original concept and setup were designed by me, but in the age of AI, and wanting to understand its use in software, this is one of the projects I decided to use AI with. My stance on AI is honestly pretty black and white: I wish not to use it. Unfortunately, in an age of ever increasing productivity, having to cater to that is one of the sacrifices I have to accept.

That does mean more AI-assisted programming will be done here in the future, but only when I feel comfortable with whatever the AI will be writing. I spent weeks learning the Nix language and how it is structured before I even thought AI would be a remotely good idea. And even then it is rather verbose, and it becomes really hard to make sure that everything is in order.

All in all, I would always love to discuss the ethics of AI use. What I do stand heavily against is generative AI, and having conversations or thoughts with AI: it forces you to adapt to the mental image and language of the AI itself, instead of using what you know from growing up and the cultural environment around you to add your own unique touch to the world. That, and critical thinking honestly going backwards, because people are using AI as a replacement for thought instead of as assistance. It is a scary time right now.

So: scripts, modules, CI and these docs have AI-written parts. I review what goes in and it runs on my own machines, but read it with the same suspicion as any config you did not write.
