# Colorblind filter for Steam games (vkBasalt)

## Intent

Some greens look white to the user in Am I Nima (Steam, Windows-only, runs through Proton). The game has no colorblind option. The goal is a filter that makes those greens stand apart from white, usable for any Steam game.

## Goals

- Greens that read as white become distinguishable from white in Am I Nima.
- Works per game, opted into from Steam launch options.
- Filter can be toggled live in-game to compare.

## Non-goals

- A desktop-wide filter (niri offers no screen shader).
- A live readout of the color under the pointer.

## Approaches

- **vkBasalt (picked):** Vulkan layer applying a ReShade daltonize shader inside the game. Proton turns the game's DirectX into Vulkan, so it applies. Toggle key built in.
- **gamescope `--reshade-effect`:** also works, but nests a second compositor, which is shakier on NVIDIA (io, ganymedes) under niri, for no gain here.
- **Compositor-wide filter:** not available on niri.

## Design

- `diy-modules/host_gaming.nix`: make vkBasalt available inside Steam's environment, so every gaming host (io, ganymedes, aphrodite) has it.
- home-manager writes configs to `~/.config/vkBasalt/`:
  - `vkBasalt.conf` (default): daltonize, deutan.
  - alternates: protan daltonize, vibrance.
- Toggle key: Home.
- Usage: Steam launch options `ENABLE_VKBASALT=1 %command%`; an alternate adds `VKBASALT_CONFIG_FILE=~/.config/vkBasalt/<name>.conf`.

## Left to the builder

- Where the daltonize shader comes from (packaged or fetched), and whether its strength can be adjusted.
