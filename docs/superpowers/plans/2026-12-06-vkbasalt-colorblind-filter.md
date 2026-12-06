# vkBasalt Colorblind Filter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A per-game daltonize filter (deutan by default, protan and vibrance as alternates) for Steam games on every gaming host, toggled with Home.

**Architecture:** A pinned ReShade shader package (`pkgs.diy.reshade-shaders`), the vkBasalt Vulkan layer added to Steam's FHS environment from `host_gaming.nix`, and home-manager writing three vkBasalt configs into `~/.config/vkBasalt/`.

**Tech Stack:** NixOS 26.11, home-manager (`useGlobalPkgs = true`), vkBasalt 0.3.2.10 (nixpkgs), crosire/reshade-shaders.

**Spec:** `docs/superpowers/specs/2026-12-06-vkbasalt-colorblind-filter-design.md`

## Global Constraints

- Commits: one-line lowercase subject in the repo's `area: what` style, no trailers.
- No code comments added beyond the one-line purpose comments the repo already puts at the top of files.
- Format with `nix fmt` before each commit.
- Toggle key: `Home`. `enableOnLaunch = True`.
- Daltonize `Type`: `0` = protan, `1` = deutan (from the shader's `Type` uniform; vkBasalt reads a uniform's value from the config option of the same name).
- Shader sources (verified to compile and run in vkBasalt on io's GTX 970):
  - `slim` branch rev `fd0022170615ce0d8162d219bff07232fa6dd84f`, hash `sha256-etLUys7rIxZzEdvT6Kmj593+G/UaJWpHdSSnfMZWZTg=`: provides `Shaders/` (Daltonize.fx, ReShade.fxh, ReShadeUI.fxh, …) and `Textures/`.
  - `legacy` branch rev `bcb5ba54199f4455026dd8ba66dc1b74461d3152`, hash `sha256-R8H127h/xiIgAogh6KjOA3Yg3A0dp6s6EjVnlnN1rRQ=`: provides only `Shaders/Colourfulness.fx`.

## Review Focus

1. **Proton's container can't see the store paths:** pressure-vessel exports `/nix/store` (confirmed in its binary), so configs and shaders under `/nix/store` resolve. Task 4's in-game check is what proves it.
2. **Layer not found inside Steam:** `programs.steam.extraPackages` must put `share/vulkan/implicit_layer.d/vkBasalt.json` into the FHS `/usr/share`. Task 2 checks the built FHS root.
3. **Config symlink vs real file:** home-manager links `~/.config/vkBasalt/*.conf` into the store, and vkBasalt follows the symlink. Task 3's vkcube run reads the linked file, not a scratch copy.
4. **Toggle key under niri:** vkBasalt reads keys through X11. Proton games run under XWayland, so Home works there. vkcube under `--wsi wayland` won't show the toggle, so the toggle is checked in game in Task 4.
5. **Hosts without gaming:** nymphe has no `host.gaming`, so the home-manager file must build to nothing there. Task 3 evaluates nymphe.

---

### Task 1: Shader package

**Files:**
- Create: `diy-packages/reshade-shaders.nix`

**Interfaces:**
- Produces: `pkgs.diy.reshade-shaders` (auto-registered by `diy-packages/default.nix`), with `$out/share/reshade/Shaders/{Daltonize.fx,Colourfulness.fx,ReShade.fxh,ReShadeUI.fxh}` and `$out/share/reshade/Textures/`.

- [ ] **Step 1: Write the failing check**

Run: `nix build --no-link --print-out-paths .#nixosConfigurations.io.pkgs.diy.reshade-shaders`
Expected: FAIL, attribute `reshade-shaders` missing.

- [ ] **Step 2: Implement `diy-packages/reshade-shaders.nix`**

A `stdenvNoCC.mkDerivation` (`pname = "reshade-shaders"`, `version = "0-unstable-2026-12-06"`), with `src` set to the slim `fetchFromGitHub` and the legacy source passed as a second `fetchFromGitHub` in a `let`. `installPhase` copies `Shaders` and `Textures` to `$out/share/reshade/` and adds legacy `Shaders/Colourfulness.fx`. `meta.license = lib.licenses.bsd3` (the slim branch's licence; check `LICENSE.md` in the source and correct it if different).

- [ ] **Step 3: Verify**

Run: `ls $(nix build --no-link --print-out-paths .#nixosConfigurations.io.pkgs.diy.reshade-shaders)/share/reshade/Shaders`
Expected: lists `Daltonize.fx`, `Colourfulness.fx`, `ReShade.fxh`, `ReShadeUI.fxh`.

- [ ] **Step 4: Commit**

```bash
git add diy-packages/reshade-shaders.nix
git commit -m "reshade-shaders: daltonize and colourfulness for vkbasalt"
```

### Task 2: vkBasalt in Steam

**Files:**
- Modify: `diy-modules/host_gaming.nix` (inside `programs.steam`; extend the option description to mention vkBasalt)

**Interfaces:**
- Produces: `VK_LAYER_VKBASALT_post_processing_64` visible to Steam games when `ENABLE_VKBASALT=1`.

- [ ] **Step 1: Write the failing check**

Run:
```bash
nix path-info -r $(nix build --no-link --print-out-paths .#nixosConfigurations.io.config.programs.steam.package) | grep -- '-fhs$\|-rootfs$\|usr-target' | while read p; do ls $p/usr/share/vulkan/implicit_layer.d 2>/dev/null; done
```
Expected: no `vkBasalt.json`.

- [ ] **Step 2: Add `extraPackages = [ pkgs.vkbasalt ];` to `programs.steam`**

- [ ] **Step 3: Rerun the Step 1 check**

Expected: `vkBasalt.json` and `vkBasalt32.json` listed. If the closure grep finds no FHS root, `ls` every closure path's `usr/share/vulkan/implicit_layer.d` instead.

- [ ] **Step 4: Commit**

```bash
git add diy-modules/host_gaming.nix
git commit -m "gaming: vkbasalt in steam"
```

### Task 3: vkBasalt configs

**Files:**
- Create: `user/artesia/programs/vkbasalt.nix` (auto-imported by `programs/default.nix`)

**Interfaces:**
- Consumes: `pkgs.diy.reshade-shaders` (Task 1), `osConfig.host.gaming.enable`.
- Produces: `~/.config/vkBasalt/vkBasalt.conf` (deutan), `~/.config/vkBasalt/protan.conf`, `~/.config/vkBasalt/vibrance.conf`.

The whole file is `lib.mkIf osConfig.host.gaming.enable { xdg.configFile = …; }`, with a top one-line comment saying how to use it: `ENABLE_VKBASALT=1 %command%`, plus `VKBASALT_CONFIG_FILE=$HOME/.config/vkBasalt/<name>.conf` for an alternate. Every config shares these lines, built by one function in a `let`:

```
reshadeTexturePath = <shaders>/share/reshade/Textures
reshadeIncludePath = <shaders>/share/reshade/Shaders
toggleKey = Home
enableOnLaunch = True
```

| File | Extra lines |
|---|---|
| `vkBasalt.conf` | `effects = daltonize`, `daltonize = <Shaders>/Daltonize.fx`, `Type = 1` |
| `protan.conf` | `effects = daltonize`, `daltonize = <Shaders>/Daltonize.fx`, `Type = 0` |
| `vibrance.conf` | `effects = vibrance`, `vibrance = <Shaders>/Colourfulness.fx`, `colourfulness = 0.8` |

`colourfulness = 0.8` is the builder's call: double the shader's 0.4 default, because the goal is pushing pale greens away from white. Daltonize has no strength setting (its correction factors are fixed in the shader).

- [ ] **Step 1: Write the failing check**

Run: `nix eval --raw .#nixosConfigurations.io.config.home-manager.users.artesia.xdg.configFile.\"vkBasalt/vkBasalt.conf\".text`
Expected: FAIL, attribute missing.

- [ ] **Step 2: Implement `user/artesia/programs/vkbasalt.nix`**

- [ ] **Step 3: Verify contents and the no-gaming host**

Run the Step 1 command, then the same for `protan.conf` and `vibrance.conf`.
Expected: the lines from the table plus the shared lines, with real store paths.

Run: `nix eval .#nixosConfigurations.nymphe.config.home-manager.users.artesia.xdg.configFile --apply 'f: builtins.hasAttr "vkBasalt/vkBasalt.conf" f'`
Expected: `false`.

- [ ] **Step 4: Live check on io with vkcube**

Build the home-manager files and point vkBasalt at each of the three in turn:
```bash
HF=$(nix build --no-link --print-out-paths .#nixosConfigurations.io.config.home-manager.users.artesia.home-files)
V=$(nix build --no-link --print-out-paths .#nixosConfigurations.io.pkgs.vkbasalt)
for c in vkBasalt protan vibrance; do
  VK_ADD_IMPLICIT_LAYER_PATH=$V/share/vulkan/implicit_layer.d ENABLE_VKBASALT=1 \
  VKBASALT_CONFIG_FILE=$HF/.config/vkBasalt/$c.conf VKBASALT_LOG_LEVEL=debug \
  timeout 5 nix shell nixpkgs#vulkan-tools -c vkcube --wsi wayland 2>&1 | grep -E 'fragment entry|err'
done
```
Expected: `fragment entry: F__PS_DaltonizeFXmain` twice (deutan, protan), then `fragment entry: F__Colourfulness`, and no `err` lines.

- [ ] **Step 5: Commit**

```bash
git add user/artesia/programs/vkbasalt.nix
git commit -m "vkbasalt: deutan, protan and vibrance configs"
```

### Task 4: Apply and try it in Am I Nima

- [ ] **Step 1: Ask the user before switching io**, then run `nh os switch`.
- [ ] **Step 2: The user sets Am I Nima's launch options** (Steam → game → Properties → Launch Options) to `ENABLE_VKBASALT=1 %command%`, starts the game, and presses Home to compare. With `VKBASALT_LOG_LEVEL=debug` added, vkBasalt's log goes into `steam-3224600.log` in `~/` when `PROTON_LOG=1` is set too, which tells a missing layer apart from a shader error.
- [ ] **Step 3: If deutan doesn't separate green from white,** try `VKBASALT_CONFIG_FILE=$HOME/.config/vkBasalt/protan.conf ENABLE_VKBASALT=1 %command%`, then `vibrance.conf`.
- [ ] **Step 4: Push** `git push -u origin update/nixos-26.11`.
