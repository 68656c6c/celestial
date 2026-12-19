# Installing a host

A new machine and a reinstall use the same stick.

1. Download `celestial-installer.iso` from the [installer release](https://github.com/68656c6c/celestial/releases/tag/installer). The `.sha256` next to it checks the download.
2. `dd` it to a stick and boot it.
3. Answer its questions. It asks everything before it touches the disk.
4. It shows the disk it will wipe, counts down 15 seconds, installs and reboots.

The installer clones this repo when it runs, so the stick does not go stale when hosts change. CI rebuilds the image only when `installer/`, `flake.nix` or the lock changes.

## What it asks

| Question | How it gets answered without asking |
|---|---|
| Network | Ethernet works by itself. A reinstall reuses the wifi the old install knew. Otherwise: the `nmtui` wifi menu |
| Host | The machine's DMI product name is in a host's `host.dmi`, the key stick names it, or a reinstall finds the old install on the disk. Otherwise it asks for a name: an existing one installs that host, a new one creates it |
| Password | The host's age key can already read the secrets. A reinstall keeps the old install's key, and asks for the old disk passphrase if that install is encrypted |

A new host is filled in from what the hardware reports (hardware file, DMI name, GPU, laptop or not, connected screens), so it is recognised by itself from then on.

## After the install

The repo is in `~/.dotfiles` with whatever was generated, ready to commit.

A new host logs in with the password from the installer until its key is enrolled:

1. On the new host: sign in to Bitwarden and switch on its SSH agent (commits are signed and pushed with the key it holds), and sign in once in the Pangolin tray app.
2. On the new host: `cd ~/.dotfiles`, commit, push.
3. On any enrolled host: `git pull && scripts/rekey.sh`, commit, push.
4. On the new host: `git pull && nh os switch`.

Then:

- Fill in what cannot be detected (screen scale and positions, extra packages) in `system/per_host/<hostname>/`.
- `sudo tailscale up` if it should be on the tailnet.

Hosts are discovered from the folders under `system/per_host/`. There is no list to maintain.

## The key stick

Optional second stick: any filesystem labelled `CEL_KEYS` (`mkfs.vfat -n CEL_KEYS /dev/sdX1`). With the host's key on it the install asks nothing and the secrets work from the first boot.

| On the stick | What it does | How it gets there |
|---|---|---|
| `keys/<host>.key` | the host's age key | `scripts/key-stick.sh <mountpoint>` on that host before wiping it. For a machine that does not exist yet: `scripts/key-stick.sh <mountpoint> <newhost>` on any enrolled host, then commit and push |
| `keys/<host>.luks` | the disk passphrase of a host with `host.disk.encrypt` | a text file with the passphrase |
| `wifi/*.nmconnection` | wifi without the menu | `sudo cp /etc/NetworkManager/system-connections/<name>.nmconnection` from a machine that knows the network |
| `celestial.bundle` | installs commits that are not pushed | `git bundle create celestial.bundle HEAD main` |

The passphrase is plain text next to the age key: whoever has the stick has the disk. Take it off the stick after the install.

## Encrypted disk and Secure Boot

Two per-host switches, both for a fresh install:

- `host.disk.encrypt` puts the root in LUKS. Swap gets a throwaway key per boot. The installer asks for the recovery passphrase, or reads `keys/<host>.luks` from the key stick.
- `host.secureboot.enable` has lanzaboote sign the boot files with keys the installer creates in `/var/lib/sbctl`.

A pre-switch check refuses an encrypted root on an install that was not made for it, and Secure Boot without keys.

`scripts/secure-host.sh` finishes the job after the install. It looks at the machine's state and does or names the next step, so run it after each reboot:

1. First boot: type the disk passphrase, log in, run it. It says how to put the firmware in setup mode.
2. Back from the firmware: run it. It enrolls the keys. Reboot; Secure Boot is now on.
3. Run it again. It binds the disk to the TPM, sealed to the Secure Boot state. From here the disk unlocks by itself.

| Situation | What to do |
|---|---|
| A firmware update makes the disk ask for the passphrase again | `scripts/secure-host.sh --again` binds the TPM anew. The passphrase always stays valid |
| A laptop that leaves the house | `scripts/secure-host.sh --pin` asks a PIN at every boot (`--no-pin` goes back). Without it the disk unlocks for whoever switches the machine on: the encryption only covers a removed disk |
| Secure Boot on a host that is already installed | `sudo sbctl create-keys` there, switch with `host.secureboot.enable`, then the three steps above |
| Someone else's signed boot files | `host.secureboot.extraDbCerts` adds their certificate to what step 2 enrolls (io: the CachyOS EAC CA). Microsoft's are always enrolled: Windows and the graphics card's firmware need them |

## Trying it in a VM

`scripts/test-installer.sh` builds the image and boots it in a VM with an empty disk, installing the current commit. With a DMI product name as argument (`scripts/test-installer.sh "Predator G9-791"`) the VM poses as that machine.

## Converting a machine that already runs NixOS

1. Clone the repo to `~/.dotfiles`.
2. Run `scripts/setup-host.sh <hostname>`, the script the installer uses. It tells you what is left.
3. Run `scripts/label-disk.sh`. It gives root, the ESP and the active swap partition the GPT labels the mount table expects. Only labels are written; zram is skipped.
4. Set `host.disk.layout` to what the root really is: `ext4`, or `btrfs` only with top-level `nix` and `home` subvolumes. Without a swap partition, set `host.disk.swapSize = null;`.
5. `nh os switch .#<hostname>`.

Label before switching. Otherwise the next boot waits for `disk-main-root`, and the way back is the previous generation (hold Space for the boot menu on fastboot hosts).
