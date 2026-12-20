{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  primaryMonitor =
    if osConfig.host.monitors == [ ] then null else builtins.head osConfig.host.monitors;

  primaryOutput = if primaryMonitor == null then "eDP-1" else primaryMonitor.output;
  screenWidth = if primaryMonitor == null then 1920 else primaryMonitor.width;
  screenHeight = if primaryMonitor == null then 1080 else primaryMonitor.height;

  centerX = screenWidth / 2;
  centerY = screenHeight / 2;

  loginBoxMonitors =
    if primaryMonitor == null then
      [
        {
          output = primaryOutput;
          width = screenWidth;
          height = screenHeight;
        }
      ]
    else
      osConfig.host.monitors;

  loginBoxName = monitor: "lockscreen-login-box@${monitor.output}";

  stateDir = "${config.xdg.stateHome}/noctalia";

  hasCaldav = osConfig.host.secrets.has "caldav_password";

  laptop = osConfig.host.laptop.enable;

  settings = {
    config_version = 20;

    bar.default = {
      font_family = "Atkinson Hyperlegible Next";
      position = "bottom";
      background_opacity = 0.77;
      capsule = true;
      contact_shadow = true;
      margin_ends = 70;
      padding = 16;
      thickness = 40;
      start = [
        "launcher"
        "bar_3"
        "wallpaper"
      ]
      ++ lib.optional laptop "lid_guard_2"
      ++ [
        "bar_2"
        "bar"
        "shaders-bar"
        "status"
        "widget"
        "recorder"
        "workspaces"
      ];
      center = [ "clock" ];
      end = [
        "media"
        "tray"
        "notifications"
        "clipboard"
        "network"
        "bluetooth"
        "volume"
      ]
      ++ lib.optional laptop "brightness"
      ++ [
        "battery"
        "control-center"
        "session"
      ];
    };

    calendar = {
      enabled = true;
    }
    // lib.optionalAttrs hasCaldav {
      account.personal = {
        type = "caldav";
        name = "Personal";
        provider = "custom";
        server_url = "https://dav.artesia.cloud/";
        username = "artesia";
        calendars = [ "personal" ];
        credential_source = "file";
        password_file = osConfig.sops.secrets.caldav_password.path;
      };
    };

    # Stated rather than left to the default: the merge into the live file never removes the old 600
    control_center = {
      width = 700;
      calendar = {
        show_week_numbers = true;
        hide_past_events = true;
      };
      shortcuts = map (type: { inherit type; }) [
        "wifi"
        "bluetooth"
        "nightlight"
        "power_profile"
        "clipboard"
        "caffeine"
      ];
    };

    # The whole list, as noctalia writes it: the built-in sources and huepick's.
    plugins.source = [
      {
        name = "official";
        kind = "git";
        location = "https://github.com/noctalia-dev/official-plugins";
      }
      {
        name = "community";
        kind = "git";
        location = "https://github.com/noctalia-dev/community-plugins";
      }
      {
        name = "huepick";
        kind = "path";
        location = "${pkgs.huepick}/share/noctalia-plugins";
      }
    ];

    plugins.enabled = [
      "68656c6c/huepick"
      "noctalia/umbriel-companion"
      "barrulus/umbriel-shaders"
      "prponkshe/umbriel-displays"
      "pozzoo/hassio"
      "icefish/phone-connect"
      "noctalia/screen_recorder"
      "noctalia/world_clock"
      "noctalia/kaomoji"
    ]
    ++ lib.optional laptop "8bury/lid-guard";

    plugin_settings = {
      "barrulus/umbriel-shaders" = {
        shaders_open_near_click = true;
        shaders_placement = "attached";
      };
      "noctalia/screen_recorder".directory = "${config.xdg.userDirs.videos}/recordings";
      "68656c6c/huepick" = {
        panel_open_near_click = true;
        panel_placement = "attached";
      };
      # ha_token comes from sops at activation, to keep it out of the store
      "pozzoo/hassio" = {
        entity_manager_open_near_click = true;
        entity_manager_placement = "attached";
        ha_url = "https://ha.cl2.artesia.cloud";
      };
    };

    # Widgets placed on the bar above, by instance id
    widget = {
      clock = {
        type = "clock";
        actions = {
          left = "panel-toggle control-center calendar";
          right = "panel-toggle noctalia/world_clock:panel";
        };
      };
      bar.type = "noctalia/umbriel-companion:bar";
      bar_2.type = "prponkshe/umbriel-displays:bar";
      bar_3.type = "icefish/phone-connect:bar";
      recorder.type = "noctalia/screen_recorder:recorder";
      shaders-bar.type = "barrulus/umbriel-shaders:shaders-bar";
      status = {
        type = "pozzoo/hassio:status";
        anchor = true;
      };
      widget.type = "68656c6c/huepick:widget";
      media = {
        hide_when_no_media = true;
        show_progress = true;
      };
      network.peek = true;
      tray = {
        drawer = true;
        glyph_position = "after";
        hidden = [
          "nm-applet"
          "blueman"
        ];
        hide_passive = false;
        pinned = [ "pangolin-client" ];
      };
    }
    // lib.optionalAttrs laptop {
      lid_guard_2.type = "8bury/lid-guard:lid-guard";
    };

    dock = {
      auto_hide = true;
      launcher_icon = "border-top-plus";
      launcher_position = "start";
    };

    location.address = "Groningen";

    nightlight.temperature_night = 3100;

    shell = {
      avatar_path = "${config.xdg.userDirs.pictures}/20260415_193158.jpg";
      date_format = "%A, %Y-%m-%d";
      font_family = "Atkinson Hyperlegible Next";
      screen_time_colorize_icons = true;
      screen_time_enabled = true;
      umbriel_audio_provider_enabled = osConfig.programs.umbriel.enable;
      panel = {
        clipboard_placement = "attached";
        launcher_placement = "attached";
      };
    };

    theme = {
      builtin = "Ayu";
      source = "wallpaper";
      wallpaper_scheme = "vibrant";
      templates = {
        builtin_ids = [
          "gtk3"
          "gtk4"
          "ghostty"
          "helix"
          "kcolorscheme"
          "niri"
          "qt"
        ]
        ++ lib.optional osConfig.programs.umbriel.enable "umbriel";
        user.huepick = {
          input_path = "${pkgs.huepick}/share/huepick/theme.conf.template";
          output_path = "${config.xdg.configHome}/huepick/theme.conf";
        };
        community_ids = [
          "claude-code"
          "pywalfox-beta4"
          "zen-browser"
          "discord"
          "telegram"
          "blender"
          "gimp"
          "obsidian"
          "vscode"
          "heroiclauncher"
          "prismlauncher"
          "obs"
        ];
      };
    };

    wallpaper = {
      directory = "${config.home.homeDirectory}/.dotfiles/wallpapers/";
      transition_on_startup = true;
      automation = {
        enabled = true;
        interval_seconds = 600;
      };
    };

    desktop_widgets = {
      schema_version = 2;
      widget_order = [
        "desktop-widget-0000000000000001"
        "desktop-widget-0000000000000002"
      ];
      grid = {
        cell_size = 16;
        major_interval = 4;
        visible = true;
      };
      widget = {
        "desktop-widget-0000000000000001" = {
          type = "clock";
          output = primaryOutput;
          cx = 203.5;
          cy = 202.5;
          box_width = 0.0;
          box_height = 0.0;
          placement_width = screenWidth * 1.0;
          placement_height = screenHeight * 1.0;
          rotation = 0.0;
        };
        "desktop-widget-0000000000000002" = {
          type = "fancy_audio_visualizer";
          output = primaryOutput;
          cx = centerX * 1.0;
          cy = centerY * 1.0;
          box_width = 0.0;
          box_height = 0.0;
          placement_width = screenWidth * 1.0;
          placement_height = screenHeight * 1.0;
          rotation = 0.0;
          settings.background = false;
        };
      };
    };

    # With face unlock, enter on an empty password starts the check: the lock
    # screen only asks PAM once something is submitted, and howdy answers first.
    lockscreen.allow_empty_password = osConfig.services.howdy.enable;

    lockscreen_widgets = {
      enabled = false;
      schema_version = 2;
      widget_order = map loginBoxName loginBoxMonitors;
      grid = {
        cell_size = 16;
        major_interval = 4;
        visible = true;
      };
      widget = lib.listToAttrs (
        map (monitor: {
          name = loginBoxName monitor;
          value = {
            type = "login_box";
            output = monitor.output;
            cx = (monitor.width / 2) * 1.0;
            cy = (monitor.height - 182) * 1.0;
            box_width = 810.0;
            box_height = 196.0;
            placement_width = monitor.width * 1.0;
            placement_height = monitor.height * 1.0;
            rotation = 0.0;
            settings = {
              background_color = "surface_container";
              background_opacity = 0.88;
              background_radius = 12.0;
              center_password_text = false;
              input_opacity = 1.0;
              input_radius = 6.0;
              layout = "regular";
              show_caps_lock = true;
              show_keyboard_layout = true;
              show_login_button = true;
              show_media = true;
              show_media_controls = true;
              show_password_reveal = true;
              show_session_buttons = true;
              show_unlock_hint = true;
              show_weather = true;
            };
          };
        }) loginBoxMonitors
      );
    };
  };

  declaredJson = pkgs.writeText "noctalia-declared.json" (builtins.toJSON settings);

  hassioToken = osConfig.host.secrets.has "hassio_token";

  # umbriel-shaders decodes its fetched catalogue inside noctalia's 25 ms callback budget, which
  # slower CPUs exceed, leaving the panel on "Loading catalogue" for good. Its cache is decoded at
  # load under the 100 ms budget instead, and while it is under a day old the plugin never fetches.
  # Drop once the plugin decodes the catalogue within budget.
  shadersCatalogue = pkgs.writeShellScript "umbriel-shaders-catalogue" ''
    dir="${stateDir}/plugins/data/barrulus/umbriel-shaders"
    ${pkgs.coreutils}/bin/mkdir -p "$dir"
    ${pkgs.curl}/bin/curl -fsSL --retry 3 -o "$dir/catalogue.json.tmp" \
      https://raw.githubusercontent.com/noctalia-dev/community-umbriel-shaders/catalogue/catalogue.json
    ${pkgs.coreutils}/bin/mv "$dir/catalogue.json.tmp" "$dir/catalogue.json"
  '';
in
{
  systemd.user.services.umbriel-shaders-catalogue = lib.mkIf osConfig.programs.noctalia.enable {
    Unit.Description = "Fetch the umbriel-shaders catalogue into the plugin's cache";
    Service = {
      Type = "oneshot";
      ExecStart = shadersCatalogue;
    };
  };

  systemd.user.timers.umbriel-shaders-catalogue = lib.mkIf osConfig.programs.noctalia.enable {
    Unit.Description = "Keep the umbriel-shaders catalogue cache under a day old";
    Timer = {
      OnStartupSec = "1min";
      OnUnitActiveSec = "12h";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  home.activation.noctaliaSettings = lib.mkIf osConfig.programs.noctalia.enable (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      stateFile="${stateDir}/settings.toml"
      tmpFile="$(${pkgs.coreutils}/bin/mktemp)"

      $DRY_RUN_CMD ${pkgs.coreutils}/bin/mkdir -p "${stateDir}"

      if [ -f "$stateFile" ]; then
        live="$(${pkgs.yj}/bin/yj -tj < "$stateFile")"
      else
        live='{}'
      fi

      ${pkgs.coreutils}/bin/printf '%s\n%s\n' "$live" "$(< ${declaredJson})" \
        | ${pkgs.jq}/bin/jq -s '. as [$live, $declared] | $live * $declared | del(.theme.palette_source) | .config_version = ([$live.config_version // 0, $declared.config_version] | max)' \
        ${lib.optionalString hassioToken ''| ${pkgs.jq}/bin/jq --rawfile token ${osConfig.sops.secrets.hassio_token.path} '.plugin_settings."pozzoo/hassio".ha_token = ($token | rtrimstr("\n"))' ''}\
        | ${pkgs.yj}/bin/yj -jt > "$tmpFile"

      $DRY_RUN_CMD ${pkgs.coreutils}/bin/install -m 0600 "$tmpFile" "$stateFile"
    ''
  );

  home.activation.noctaliaGtkStub = lib.hm.dag.entryAfter [ "writeBoundary" ] (
    lib.concatMapStrings
      (dir: ''
        if [ ! -e "${config.xdg.configHome}/${dir}/noctalia.css" ]; then
          $DRY_RUN_CMD ${pkgs.coreutils}/bin/mkdir -p "${config.xdg.configHome}/${dir}"
          $DRY_RUN_CMD ${pkgs.coreutils}/bin/touch "${config.xdg.configHome}/${dir}/noctalia.css"
        fi
      '')
      [
        "gtk-3.0"
        "gtk-4.0"
      ]
  );
}
