{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  mod = "Mod4";

  inherit (import ../lib/monitors.nix { inherit lib; }) fmtRefresh resolution;

  tablet = osConfig.host.tablet;
  camera = osConfig.host.cameraStream;

  # Waybar button: internal keyboard on/off. Off also enables the on-screen
  # keyboard: squeekboard (host.tablet) watches this GNOME accessibility key
  # and pops up on text fields while it is true. The Flex does not report its
  # fold to the OS, so this button is tablet mode.
  swayKeyboard = pkgs.writeShellApplication {
    name = "sway-keyboard";
    runtimeInputs = [
      pkgs.jq
      pkgs.dconf
    ];
    text = ''
      [ "''${1:-}" = toggle ] && swaymsg input '${tablet.internalKeyboard}' events toggle enabled disabled >/dev/null
      state="$(swaymsg -t get_inputs --raw | jq -r --arg id '${tablet.internalKeyboard}' \
        'map(select(.identifier == $id))[0].libinput.send_events // empty')"
      case "$state" in
        enabled)
          [ "''${1:-}" = toggle ] && dconf write /org/gnome/desktop/a11y/applications/screen-keyboard-enabled false
          echo '{"text": "󰌌", "tooltip": "internal keyboard on", "class": "on"}' ;;
        disabled)
          [ "''${1:-}" = toggle ] && dconf write /org/gnome/desktop/a11y/applications/screen-keyboard-enabled true
          echo '{"text": "󰌐", "tooltip": "internal keyboard off, on-screen keyboard on text fields", "class": "off"}' ;;
      esac
    '';
  };

  # tablet mode gives the internal keyboard back first: a locked screen takes
  # no on-screen keyboard
  swayLock = pkgs.writeShellApplication {
    name = "sway-lock";
    runtimeInputs =
      if tablet.enable then
        [
          osConfig.programs.sway.package
          pkgs.swaylock
          pkgs.dconf
          pkgs.procps
        ]
      else
        [ pkgs.swaylock ];
    text =
      lib.optionalString tablet.enable ''
        swaymsg input '${tablet.internalKeyboard}' events enabled >/dev/null 2>&1 || true
        dconf write /org/gnome/desktop/a11y/applications/screen-keyboard-enabled false || true
        pkill -RTMIN+8 waybar || true
      ''
      + ''
        exec swaylock -f
      '';
  };

  # Waybar button for the camera-stream user service (host.cameraStream)
  swayCamera = pkgs.writeShellApplication {
    name = "sway-camera";
    text = ''
      unit=camera-stream.service
      if [ "''${1:-}" = toggle ]; then
        if systemctl --user is-active --quiet "$unit"; then
          systemctl --user stop "$unit"
        else
          systemctl --user start "$unit"
        fi
      fi
      if systemctl --user is-active --quiet "$unit"; then
        echo '{"text": "󰄀 live", "tooltip": "camera and microphone on srt port 9000, click to stop", "class": "on"}'
      else
        echo '{"text": "󰄀", "tooltip": "camera stream off, click to start", "class": "off"}'
      fi
    '';
  };

  # Waybar button: rotate the built-in screen a quarter turn clockwise per
  # click, right click back to normal. Touch follows the output, so the
  # touchscreen stays aligned. No sensor is involved: whatever is picked stays.
  swayRotate = pkgs.writeShellApplication {
    name = "sway-rotate";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      out="$(swaymsg -t get_outputs --raw | jq -r '(map(select(.focused)) + .)[0].name')"
      cur="$(swaymsg -t get_outputs --raw | jq -r --arg o "$out" 'map(select(.name == $o))[0].transform')"
      case "''${1:-}" in
        next)
          case "$cur" in
            normal) new=90 ;; 90) new=180 ;; 180) new=270 ;; *) new=normal ;;
          esac
          swaymsg output "$out" transform "$new" >/dev/null; cur="$new" ;;
        reset) swaymsg output "$out" transform normal >/dev/null; cur=normal ;;
      esac
      case "$cur" in
        normal) echo '{"text": "󰑵", "tooltip": "screen upright", "class": "normal"}' ;;
        *) echo "{\"text\": \"󰑵 $cur°\", \"tooltip\": \"screen rotated $cur°, right click resets\", \"class\": \"rotated\"}" ;;
      esac
    '';
  };

  modulesRight = [
    "tray"
  ]
  ++ lib.optional tablet.enable "custom/keyboard"
  ++ [ "custom/rotate" ]
  ++ lib.optional camera.enable "custom/camera"
  ++ [
    "wireplumber"
    "backlight"
    "custom/nightlight"
    "power-profiles-daemon"
    "battery"
  ];

  # CSS id of a waybar module: custom/keyboard is #custom-keyboard
  cssId = name: "#${lib.replaceStrings [ "/" ] [ "-" ] name}";
in

lib.mkIf osConfig.programs.sway.enable {
  wayland.windowManager.sway = {
    enable = true;
    package = null;
    checkConfig = false;

    config = {
      modifier = mod;
      terminal = "ghostty +new-window";
      menu = "fuzzel";
      defaultWorkspace = "workspace number 1";

      output =
        lib.listToAttrs (
          map (m: {
            name = m.output;
            value = {
              scale = toString m.scale;
              mode = "${resolution m}${lib.optionalString (m.refresh != null) "@${fmtRefresh m.refresh}Hz"}";
            }
            // lib.optionalAttrs (m.x != null) { position = "${toString m.x} ${toString m.y}"; };
          }) osConfig.host.monitors
        )
        // {
          "*".bg = "${config.home.homeDirectory}/.dotfiles/wallpapers/1721870130513827.png fill";
        };

      input = {
        "type:keyboard".xkb_layout = "us";
        "type:touchpad".tap = "enabled";
      };

      seat."*".xcursor_theme = "${config.home.pointerCursor.name} ${toString osConfig.host.cursor.size}";

      focus.followMouse = true;
      floating.modifier = mod;

      window = {
        titlebar = false;
        border = 2;
      };

      bars = [ ];

      startup = [
        { command = "nm-applet --indicator"; }
        {
          command =
            lib.optionalString (!config.wayland.windowManager.sway.xwayland) "env GDK_BACKEND=wayland "
            + "pangolin-client --autostart";
        }
        { command = lib.getExe pkgs.mako; }
        {
          command = "${pkgs.pantheon.pantheon-agent-polkit}/libexec/policykit-1-pantheon/io.elementary.desktop.agent-polkit";
        }
      ];

      keybindings = {
        "${mod}+q" = "exec ghostty +new-window";
        "${mod}+c" = "kill";
        "${mod}+m" = "exec swaynag -t warning -m 'Quit sway?' -B 'Quit' 'swaymsg exit'";
        "${mod}+e" = "exec luciole";
        "${mod}+v" = "floating toggle";
        "${mod}+Shift+v" = "exec type-clipboard";
        "${mod}+Shift+c" = "exec huepick companion";
        "${mod}+j" = "split toggle";
        "${mod}+f" = "fullscreen toggle";
        "${mod}+space" = "exec fuzzel";
        "${mod}+l" = "exec ${lib.getExe swayLock}";
        "Print" = "exec flameshot gui";

        "${mod}+Left" = "focus left";
        "${mod}+Right" = "focus right";
        "${mod}+Up" = "focus up";
        "${mod}+Down" = "focus down";

        "${mod}+Shift+Left" = "move left";
        "${mod}+Shift+Right" = "move right";
        "${mod}+Shift+Up" = "move up";
        "${mod}+Shift+Down" = "move down";

        "${mod}+s" = "scratchpad show";
        "${mod}+Shift+s" = "move scratchpad";

        "--whole-window ${mod}+button4" = "workspace prev";
        "--whole-window ${mod}+button5" = "workspace next";

        "--locked XF86AudioRaiseVolume" = "exec wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+";
        "--locked XF86AudioLowerVolume" = "exec wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-";
        "--locked XF86AudioMute" = "exec wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
        "--locked XF86AudioMicMute" = "exec wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle";
        "--locked XF86MonBrightnessUp" = "exec brightnessctl -e4 -n2 set 5%+";
        "--locked XF86MonBrightnessDown" = "exec brightnessctl -e4 -n2 set 5%-";
        "--locked --no-repeat XF86AudioNext" = "exec playerctl next";
        "--locked --no-repeat XF86AudioPause" = "exec playerctl play-pause";
        "--locked --no-repeat XF86AudioPlay" = "exec playerctl play-pause";
        "--locked --no-repeat XF86AudioPrev" = "exec playerctl previous";
      }
      // lib.listToAttrs (
        lib.concatMap (
          i:
          let
            key = toString (lib.mod i 10);
          in
          [
            (lib.nameValuePair "${mod}+${key}" "workspace number ${toString i}")
            (lib.nameValuePair "${mod}+Shift+${key}" "move container to workspace number ${toString i}")
          ]
        ) (lib.range 1 10)
      );
    };

    extraConfig = ''
      # Touchpad gestures. Pinch to close on purpose: a swipe is too easy to trip.
      bindgesture swipe:3:left workspace next
      bindgesture swipe:3:right workspace prev
      bindgesture swipe:3:up fullscreen toggle
      bindgesture swipe:3:down floating toggle
      bindgesture swipe:4:left move container to workspace next
      bindgesture swipe:4:right move container to workspace prev
      bindgesture pinch:inward kill
      # Bitwarden popouts: Firefox-based browsers prefix extension windows, Chromium-based ones carry the bare page title
      for_window [app_id="^zen$" title="^Extension: \(Bitwarden Password Manager\)"] floating enable
      for_window [app_id="^helium$" title="^Bitwarden( Password Manager)?$"] floating enable
      # Pangolin opens from its tray icon
      for_window [app_id="^Pangolin-client$"] floating enable
      # flameshot's capture overlay must float at the origin to cover the screen instead of tiling (flameshot docs)
      for_window [app_id="flameshot"] border pixel 0, floating enable, fullscreen disable, move absolute position 0 0
    '';
  };

  # no idle timer on purpose, only before sleep and on lock-session
  services.swayidle = {
    enable = true;
    systemdTargets = [ "sway-session.target" ];
    events = {
      before-sleep = lib.getExe swayLock;
      lock = lib.getExe swayLock;
    };
  };

  programs.fuzzel = {
    enable = true;
    settings.colors = {
      background = "000000ee";
      text = "ffe4e1ff";
      prompt = "ff5a36ff";
      input = "ffe4e1ff";
      match = "ff5a36ff";
      selection = "c8102eff";
      selection-text = "ffe4e1ff";
      selection-match = "ffb347ff";
      border = "e0303aff";
    };
  };

  systemd.user.services.waybar = {
    Unit.Before = [ "tray.target" ];
    Service = {
      Type = "dbus";
      BusName = "org.kde.StatusNotifierWatcher";
    };
    Install.WantedBy = lib.mkForce [ "sway-session.target" ];
  };

  programs.waybar = {
    enable = true;
    systemd = {
      enable = true;
      targets = [ "sway-session.target" ];
    };
    settings.main = {
      layer = "top";
      position = "bottom";
      height = 28;
      modules-left = [
        "custom/launcher"
        "sway/workspaces"
      ];
      modules-center = [ "clock" ];
      modules-right = modulesRight;

      "custom/launcher" = {
        format = "󰀻";
        tooltip = false;
        on-click = "fuzzel";
      };

      clock = {
        format = "{:%a %d %b  %H:%M}";
        tooltip-format = "<tt>{calendar}</tt>";
      };

      tray.spacing = 8;

      "custom/rotate" = {
        exec = lib.getExe swayRotate;
        return-type = "json";
        interval = "once";
        on-click = "${lib.getExe swayRotate} next";
        on-click-right = "${lib.getExe swayRotate} reset";
      };

      wireplumber = {
        format = "{icon} {volume}%";
        format-muted = "󰝟 muted";
        format-icons = [
          "󰕿"
          "󰖀"
          "󰕾"
        ];
        on-click = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
        on-click-right = "pwvucontrol";
      };

      backlight = {
        format = "{icon} {percent}%";
        format-icons = [
          "󰃞"
          "󰃟"
          "󰃠"
        ];
        on-scroll-up = "brightnessctl -e4 -n2 set 5%+";
        on-scroll-down = "brightnessctl -e4 -n2 set 5%-";
      };

      "custom/nightlight" = {
        format = "󰖔 {}";
        tooltip = false;
        exec = "${lib.getExe pkgs.wl-gammarelay-rs} watch {t}K";
        on-click = "busctl --user set-property rs.wl-gammarelay / rs.wl.gammarelay Temperature q $([ \"$(busctl --user get-property rs.wl-gammarelay / rs.wl.gammarelay Temperature)\" = 'q 6500' ] && echo 3100 || echo 6500)";
        on-scroll-up = "busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateTemperature n +100";
        on-scroll-down = "busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateTemperature n -100";
      };

      power-profiles-daemon = {
        format = "{icon}";
        tooltip-format = "{profile}";
        format-icons = {
          performance = "󰓅";
          balanced = "󰾅";
          power-saver = "󰾆";
        };
      };

      battery = {
        format = "{icon} {capacity}%";
        format-charging = "󰂄 {capacity}%";
        format-icons = [
          "󰁺"
          "󰁼"
          "󰁾"
          "󰂀"
          "󰁹"
        ];
        states = {
          warning = 20;
          critical = 10;
        };
      };
    }
    // lib.optionalAttrs tablet.enable {
      "custom/keyboard" = {
        exec = lib.getExe swayKeyboard;
        return-type = "json";
        interval = "once";
        signal = 8; # sway-lock switches the keyboard back on
        on-click = "${lib.getExe swayKeyboard} toggle";
      };
    }
    // lib.optionalAttrs camera.enable {
      "custom/camera" = {
        exec = lib.getExe swayCamera;
        return-type = "json";
        interval = 5;
        on-click = "${lib.getExe swayCamera} toggle";
      };
    };
    style = ''
      * {
        font-family: "JetBrainsMono Nerd Font";
        font-size: 13px;
        border: none;
        border-radius: 0;
        min-height: 0;
      }

      window#waybar {
        background: rgba(0, 0, 0, 0.85);
        color: #ffe4e1;
      }

      #workspaces button {
        padding: 0 8px;
        color: #ffe4e1;
      }

      #workspaces button.focused {
        background: #c8102e;
      }

      #workspaces button.urgent {
        background: #ff5a36;
      }

      #custom-launcher {
        padding: 0 12px;
        font-size: 16px;
        color: #ff5a36;
      }

      ${lib.concatMapStringsSep ",\n" cssId ([ "clock" ] ++ modulesRight)} {
        padding: 0 10px;
      }
      ${lib.optionalString tablet.enable ''

        #custom-keyboard.off {
          color: #ffb347;
        }
      ''}${lib.optionalString camera.enable ''

        #custom-camera.on {
          color: #ff5555;
        }
      ''}
      #custom-rotate.rotated {
        color: #ffb347;
      }

      #battery.warning {
        color: #ffb347;
      }

      #battery.critical {
        color: #e0303a;
      }
    '';
  };

  xdg.portal = {
    config.sway = {
      default = [ "gtk" ];
      "org.freedesktop.impl.portal.ScreenCast" = [ "wlr" ];
      "org.freedesktop.impl.portal.Screenshot" = [ "wlr" ];
      "org.freedesktop.impl.portal.Secret" = [ "gnome-keyring" ];
    };
    extraPortals = [ pkgs.xdg-desktop-portal-wlr ];
  };
}
