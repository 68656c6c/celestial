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

  noctaliaPkg = osConfig.programs.noctalia.package;

  worldClockZones = [
    "America/New_York"
    "America/Detroit"
    "America/Chicago"
    "America/Los_Angeles"
  ];

  worldClockZonesFile = "${stateDir}/plugins/data/noctalia/world_clock/zones.json";

  # Scrolling on the bar clock steps its timezone through local time and the
  # world clock's zones, read live so zones added in the panel join the cycle.
  clockCycle = pkgs.writeShellApplication {
    name = "noctalia-clock-cycle";
    runtimeInputs = [
      noctaliaPkg
      pkgs.jq
    ];
    text = ''
      step=1
      [ "''${1:-next}" = "prev" ] && step=-1

      mapfile -t ids < <(jq -r '.[] | if type == "string" then . else .id end' "${worldClockZonesFile}" 2>/dev/null)
      mapfile -t labels < <(jq -r '.[] | if type == "string" then "" else (.label // "") end' "${worldClockZonesFile}" 2>/dev/null)
      ids=("" "''${ids[@]}")
      labels=("" "''${labels[@]}")

      current="$(noctalia msg config-get widget.clock.timezone 2>/dev/null | tr -d "'")" || current=""
      index=0
      for i in "''${!ids[@]}"; do
        [ "''${ids[$i]}" = "$current" ] && index=$i
      done
      index=$(((index + step + ''${#ids[@]}) % ''${#ids[@]}))

      zone="''${ids[$index]}"
      label="''${labels[$index]}"
      if [ -z "$zone" ]; then
        format="{:%H:%M}"
      else
        [ -z "$label" ] && label="$(basename "$zone" | tr _ ' ')"
        format="{:%H:%M} $label"
      fi

      noctalia msg config-set widget.clock.timezone "\"$zone\""
      noctalia msg config-set widget.clock.format "\"$format\""
    '';
  };

  hasCaldav = osConfig.host.secrets.has "caldav_password";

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
        "brightness"
        "battery"
        "keybinds"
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

    control_center = {
      width = 600;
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

    plugins.enabled = [
      "oldirtty/color_picker"
      "noctalia/umbriel-companion"
      "barrulus/umbriel-shaders"
      "kenn/keybind-cheatsheet"
      "prponkshe/umbriel-displays"
      "pozzoo/hassio"
      "icefish/phone-connect"
      "noctalia/screen_recorder"
      "yuuto/calculator"
      "noctalia/world_clock"
      "noctalia/kaomoji"
    ];

    plugin_settings = {
      "barrulus/umbriel-shaders" = {
        shaders_open_near_click = true;
        shaders_placement = "attached";
      };
      "noctalia/screen_recorder".directory = "${config.xdg.userDirs.videos}/recordings";
      "oldirtty/color_picker" = {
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

    # Plugin widgets placed on the bar above, by instance id
    widget = {
      clock = {
        type = "clock";
        timezone = "";
        format = "{:%H:%M}";
        scroll_repeat = "gesture";
        actions = {
          left = "panel-toggle control-center calendar";
          right = "panel-toggle noctalia/world_clock:panel";
          scroll_up = "exec ${lib.getExe clockCycle} prev";
          scroll_down = "exec ${lib.getExe clockCycle} next";
        };
      };
      bar.type = "noctalia/umbriel-companion:bar";
      bar_2.type = "prponkshe/umbriel-displays:bar";
      bar_3.type = "icefish/phone-connect:bar";
      keybinds.type = "kenn/keybind-cheatsheet:keybinds";
      recorder.type = "noctalia/screen_recorder:recorder";
      shaders-bar.type = "barrulus/umbriel-shaders:shaders-bar";
      status = {
        type = "pozzoo/hassio:status";
        anchor = true;
      };
      widget.type = "oldirtty/color_picker:widget";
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
      font_family = "Atkinson Hyperlegible Next";
      screen_time_colorize_icons = true;
      screen_time_enabled = true;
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

  worldClockZonesJson = pkgs.writeText "world-clock-zones.json" (
    builtins.toJSON (
      map (id: {
        inherit id;
        label = "";
        on_bar = true;
      }) worldClockZones
    )
  );

  declaredJson = pkgs.writeText "noctalia-declared.json" (builtins.toJSON settings);

  hassioToken = osConfig.host.secrets.has "hassio_token";
in
{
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
      ${pkgs.coreutils}/bin/rm -f "$tmpFile"

      $DRY_RUN_CMD ${pkgs.coreutils}/bin/install -D -m 0644 ${worldClockZonesJson} "${worldClockZonesFile}"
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
