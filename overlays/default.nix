{
  unstable,
  niri-float-sticky,
  huepick,
}:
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
  inherit niri-float-sticky huepick;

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

  # 26.11's rustc denies a `close` declared without libc's return type.
  # A no-op once nixpkgs is newer than NixOS/nixpkgs@c035cb2af1, drop it then.
  squeekboard = prev.squeekboard.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/vkeyboard.rs --replace-warn "fn close(fd: i32);" "fn close(fd: i32) -> i32;"
    '';
  });

  # Stable release for everything, unstable for the few that need to move faster
  hyprpicker = unstable.hyprpicker;
  nushell = unstable.nushell;
  # its nushell completer has to match the nushell above
  carapace = unstable.carapace;
  atuin = unstable.atuin;
  flameshot = unstable.flameshot;
  # Plugins overran their CPU budget on Skylake, where the clock read per interrupt is slow
  # Drop when noctalia-dev/noctalia#5618 is released
  noctalia = unstable.noctalia.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      (final.fetchpatch {
        url = "https://github.com/noctalia-dev/noctalia/compare/08c4d509483e66b83da15a3db511307bb5b8ffad...78472416837310cd49d1fa522d4e3ccda22351c6.patch";
        hash = "sha256-ik76cMKI1UYy5BDV6Z/qKw+Ya8UkGSxRfc7r9PUULco=";
      })
    ];
  });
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
