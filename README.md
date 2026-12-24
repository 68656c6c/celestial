# Celestial

My NixOS stack: one flake, home-manager, Umbriel with noctalia, four machines.

## Layout

| Folder | What is in it |
|---|---|
| `system/` | the shared baseline, and one folder per host under `per_host/` |
| `user/` | home-manager config for the artesia user |
| `diy-modules/` | the `host.*` options: machine facts and feature switches |
| `diy-packages/` | software not in nixpkgs, used as `pkgs.diy.<file name>` |
| `overlays/` | unstable versions of a few apps, and the diy package set |
| `imports/` | third-party modules every host loads |
| `disko/` | the one disk layout every host uses |
| `installer/` | bootable image that installs a host |
| `scripts/` | install, key, deploy and update helpers |
| `secrets/` | sops-encrypted, only readable by my machines |
| `tests/` | NixOS VM tests, run by `nix flake check` |
| `caches.json` | binary cache URLs and keys |
| `wallpapers/` | rotated by noctalia |

## Daily use

```
nix fmt             # format every .nix file
nix flake check     # lint and the VM test; CI runs it too
nh os switch        # apply to this machine
deploy "message"    # nushell: pull, format, lint, switch, commit, push
upgrade             # take main's newest system now
```

Mod+Shift+Slash shows Umbriel's cheatsheet of every bind.

## How a change reaches every machine

1. `deploy "message"` switches the machine you are on, then pushes to main.
2. CI builds every host and fills the binary caches.
3. Every other machine checks main each hour and makes the new system its boot default.

## More

- [docs/structure.md](docs/structure.md): how the repo fits together, and where a change goes
- [docs/install.md](docs/install.md): installing a host, the key stick, disk encryption and Secure Boot
- [docs/delivery.md](docs/delivery.md): deploy, CI, automatic upgrades, the caches, repository settings

Anyone could clone and use this, but my secrets have no use to you and the structure is whatever made sense to me at the time.

## AI use
The original concept and setup were designed by me, but in the age of AI, and wanting to understand its use in software, this is one of the projects I decided to use AI with. My stance on AI is honestly pretty black and white: I wish not to use it. Unfortunately, in an age of ever increasing productivity, having to cater to that is one of the sacrifices I have to accept.

That does mean more AI-assisted programming will be done here in the future, but only when I feel comfortable with whatever the AI will be writing. I spent weeks learning the Nix language and how it is structured before I even thought AI would be a remotely good idea. And even then it is rather verbose, and it becomes really hard to make sure that everything is in order.

All in all, I would always love to discuss the ethics of AI use. What I do stand heavily against is generative AI, and having conversations or thoughts with AI: it forces you to adapt to the mental image and language of the AI itself, instead of using what you know from growing up and the cultural environment around you to add your own unique touch to the world. That, and critical thinking honestly going backwards, because people are using AI as a replacement for thought instead of as assistance. It is a scary time right now.

So: scripts, modules, CI and these docs have AI-written parts. I review what goes in and it runs on my own machines, but read it with the same suspicion as any config you did not write.
