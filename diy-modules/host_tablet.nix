{
  config,
  lib,
  ...
}:

let
  cfg = config.host.tablet;
in

{
  options.host.tablet = {
    enable = lib.mkEnableOption "tablet mode on a convertible: touchscreen edge gestures, squeekboard as on-screen keyboard and the sway waybar button that swaps the internal keyboard for it";

    internalKeyboard = lib.mkOption {
      type = lib.types.str;
      default = "1:1:AT_Translated_Set_2_keyboard";
      description = "sway input identifier of the built-in keyboard, switched off in tablet mode (swaymsg -t get_inputs).";
    };
  };

  config = lib.mkIf cfg.enable {
    # lisgd reads the touchscreen next to sway
    users.users.artesia.extraGroups = [ "input" ];

    home-manager.users.artesia =
      { lib, pkgs, ... }:
      let
        # Touchscreen gestures for tablet mode. sway only binds touchpad gestures,
        # so lisgd reads the touch device itself and runs a sway command per
        # stroke. Edge strokes only, so apps keep their own swipes. Format:
        # fingers, direction (UD = top to bottom), start edge, distance, on release.
        touchGestures = pkgs.writeShellApplication {
          name = "touch-gestures";
          runtimeInputs = [
            pkgs.lisgd
            pkgs.libinput
          ];
          text = ''
            dev="$(libinput list-devices | awk '/^Kernel:/ { k = $2 } /^Capabilities:.*touch/ { print k; exit }')"
            [ -n "$dev" ] || { echo "no touchscreen found" >&2; exit 1; }
            exec lisgd -d "$dev" \
              -g "1,UD,T,*,R,swaymsg kill" \
              -g "1,RL,R,*,R,swaymsg workspace next" \
              -g "1,LR,L,*,R,swaymsg workspace prev" \
              -g "2,RL,R,*,R,swaymsg move container to workspace next" \
              -g "2,LR,L,*,R,swaymsg move container to workspace prev" \
              -g "2,UD,T,*,R,swaymsg floating toggle" \
              -g "2,DU,B,*,R,swaymsg fullscreen toggle" \
              -g "1,DU,B,*,R,busctl call --user sm.puri.OSK0 /sm/puri/OSK0 sm.puri.OSK0 SetVisible b true"
          '';
        };
      in
      {
        # Folded over, the firmware cuts keyboard and touchpad but tells the OS
        # nothing (no tablet switch), so tablet mode is the waybar keyboard
        # button. squeekboard always runs, hidden; the button flips the GNOME
        # accessibility key it watches and it then pops up on text fields.
        # Manual show: busctl call --user sm.puri.OSK0 /sm/puri/OSK0 sm.puri.OSK0 SetVisible b true
        home.packages = [
          pkgs.squeekboard
          touchGestures
        ];
        dconf.settings = {
          # On-screen layout only; the physical keyboard stays on sway's xkb setting.
          "org/gnome/desktop/input-sources".sources = [
            (lib.hm.gvariant.mkTuple [
              "xkb"
              "us+dvorak"
            ])
          ];
          # Panel height multiplier, keys stretch with it (1.0 is the default, 2.0 the cap)
          "sm/puri/Squeekboard" = {
            scale-in-horizontal-screen-orientation = 1.3;
            scale-in-vertical-screen-orientation = 1.2;
          };
        };
        wayland.windowManager.sway.config.startup = [
          { command = "squeekboard"; }
          { command = "touch-gestures"; }
        ];
      };
  };
}
