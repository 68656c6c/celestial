{ unstable, niri-float-sticky }:
final: prev:
let
  # Upstream releases from diy-packages/nvfetcher.toml, see scripts/update-sources.sh
  sources = final.callPackage ../diy-packages/_sources/generated.nix { };
in
{
  # Software not in nixpkgs, available as pkgs.diy.<name>
  diy = import ../diy-packages {
    pkgs = final;
    inherit sources;
  };
  inherit niri-float-sticky;

  # nixpkgs electron cannot find libva, so calls and streams are decoded on the
  # CPU. Drop when NixOS/nixpkgs#569737 reaches the stable channel.
  # Unstable because stable's 1.6.5 share picker crashes on current Discord.
  vesktop = final.symlinkJoin {
    inherit (unstable.vesktop) pname version meta;
    paths = [ unstable.vesktop ];
    nativeBuildInputs = [ final.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/vesktop \
        --prefix LD_LIBRARY_PATH : ${final.lib.makeLibraryPath [ final.libva ]}
    '';
  };

  # 26.11's rustc denies a `close` declared without libc's return type
  squeekboard = prev.squeekboard.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/vkeyboard.rs --replace-fail "fn close(fd: i32);" "fn close(fd: i32) -> i32;"
    '';
  });

  # Stable release for everything, unstable for the few that need to move faster
  hyprpicker = unstable.hyprpicker;
  nushell = unstable.nushell;
  # its nushell completer has to match the nushell above
  carapace = unstable.carapace;
  atuin = unstable.atuin;
  flameshot = unstable.flameshot;
  noctalia = unstable.noctalia;
  umbriel = unstable.umbriel;
  xdg-desktop-portal-umbriel = unstable.xdg-desktop-portal-umbriel;
  bitwarden-desktop = unstable.bitwarden-desktop;
  opencode = unstable.opencode;
  # The release nvfetcher found; unstable's own once it has caught up
  claude-code =
    if final.lib.versionOlder sources.claude-code.version unstable.claude-code.version then
      unstable.claude-code
    else
      unstable.claude-code.overrideAttrs { inherit (sources.claude-code) version src; };
  # Built from pangolin-cli.json, which scripts/update-sources.sh moves to the
  # version nvfetcher found once it knows the Go dependency hash for it
  pangolin-cli =
    let
      pin = final.lib.importJSON ../diy-packages/pangolin-cli.json;
    in
    unstable.pangolin-cli.overrideAttrs (old: {
      inherit (pin) version vendorHash;
      ldflags = final.lib.filter (flag: !final.lib.hasInfix "NewtVersionOverride" flag) old.ldflags;
      src = final.fetchFromGitHub {
        owner = "fosrl";
        repo = "cli";
        tag = pin.version;
        inherit (pin) hash;
      };
    });
  ghostty = unstable.ghostty;
  openmw = unstable.openmw;
  openclaw = unstable.openclaw;
}
