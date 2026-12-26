{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.host.upgrade;
  inherit (lib.importJSON ../caches.json) attic;

  upgrade = pkgs.writeShellApplication {
    name = "celestial-upgrade";
    runtimeInputs = [
      config.nix.package
      config.system.build.nixos-rebuild
      config.systemd.package
      pkgs.coreutils
      pkgs.curl
      pkgs.findutils
      pkgs.gawk
      pkgs.gitMinimal
      pkgs.gnused
      pkgs.jq
      pkgs.diy.celestial-notify
      pkgs.util-linux
    ];
    text = ''
      mode="''${1:-auto}"
      host=${lib.escapeShellArg config.networking.hostName}
      repo=${lib.escapeShellArg cfg.repo}
      cache=${lib.escapeShellArg cfg.cache}
      state="''${STATE_DIRECTORY:-/var/lib/celestial-upgrade}"

      exec 9> "$state/lock"
      if ! flock -n 9; then
        echo "an upgrade is already running"
        [ "$mode" = auto ] && exit 0
        exit 1
      fi

      # in the journal too: a run with nothing to do must show none
      notify() {
        echo "notifying: $1"
        celestial-notify "$1" "$2"
      }

      # once per commit on main, not once per timer run
      notify_once() {
        [ -e "$state/told" ] && return 0
        if notify "$1" "$2"; then
          touch "$state/told"
        fi
      }

      stop() {
        echo "$1"
        [ "$mode" = auto ] && exit 0
        exit 1
      }

      # nix-store lists every path it is going to fetch, then names each download
      # as it starts: shown as a count instead, at most every two seconds
      progress() {
        gawk '
          /will be fetched/ {
            total = 1
            if (match($0, /[0-9]+ paths/)) total = substr($0, RSTART, RLENGTH - 6) + 0
            print; fflush(); next
          }
          /^ +\/nix\/store\// { next }
          /^copying path / {
            n++
            if (n > total) total = n
            name = $3
            gsub(/\047/, "", name)
            sub(/^\/nix\/store\/[a-z0-9]+-/, "", name)
            now = systime()
            if (now - last >= 2 || n == total) {
              printf "  %d/%d (%d%%) %s\n", n, total, n * 100 / total, name
              fflush(); last = now
            }
            next
          }
          { print; fflush() }
        '
      }

      # The timer often fires at boot, before the wifi is up.
      tries=1
      [ "$mode" = auto ] && tries=5
      rev=""
      for try in $(seq "$tries"); do
        rev="$(git ls-remote "$repo" refs/heads/main | cut -f1)" || rev=""
        [ -n "$rev" ] && break
        [ "$try" = "$tries" ] || sleep 60
      done
      [ -n "$rev" ] || stop "$repo does not answer, nothing done"
      short="''${rev:0:7}"
      flake="git+$repo?ref=main&rev=$rev#nixosConfigurations.$host.config.system.build.toplevel"

      main_rev="" main_out=""
      if [ -e "$state/main" ]; then
        read -r main_rev main_out < "$state/main" || true
      fi
      if [ "$rev" != "$main_rev" ]; then
        echo "main is at $short, evaluating $host"
        main_out="$(nix eval --raw "$flake.outPath")"
        case "$main_out" in
          /nix/store/*-nixos-system-"$host"-*) ;;
          *) echo "not a system for $host: $main_out" >&2; exit 1 ;;
        esac
        printf '%s %s\n' "$rev" "$main_out" > "$state/main"
        rm -f "$state/told"
      fi

      # Updates that stop landing leave main buildable, so nothing else here
      # notices. The system's name has the nixpkgs date. Told once a week.
      if [[ "$main_out" =~ \.(20[0-9]{6})\. ]]; then
        age=$((($(date +%s) - $(date -d "''${BASH_REMATCH[1]}" +%s)) / 86400))
        if [ "$age" -gt 14 ] && [ -z "$(find "$state/stale" -mtime -7 2> /dev/null)" ]; then
          if notify "main has an old nixpkgs" "It is $age days old, updates have stopped landing. Look at the update-flake runs on GitHub."; then
            touch "$state/stale"
          fi
        fi
      fi

      current="$(readlink -f /nix/var/nix/profiles/system)"
      # nixos-rebuild sets the profile before it installs the boot entry: a
      # run that died in between left `pending` and is done again.
      if [ "$main_out" = "$current" ] && [ ! -e "$state/pending" ]; then
        echo "already on main ($short)"
        printf '%s\n' "$current" > "$state/followed"
        rm -f "$state/unbuilt"
        exit 0
      fi

      # A generation somebody switched to by hand, a rollback included, stays
      # until main matches it or `upgrade` is run.
      followed=""
      [ -e "$state/followed" ] && followed="$(cat "$state/followed")"
      if [ "$mode" = auto ] && [ "$current" != "$followed" ] && [ ! -e "$state/pending" ]; then
        echo "the running generation was made by hand and is not main, leaving it"
        notify_once "Not following main" "This machine runs a generation made by hand. main is at $short; deploy, or run upgrade to take it."
        exit 0
      fi

      # Only the glue is built here: every real build has to come from a
      # cache. The dry run says what would be built; anything but glue means
      # CI has not pushed it yet. No negative cache: `upgrade` right after CI
      # finished must see the result. No fallback: a download that fails is
      # not made up for by compiling.
      opts=(--option narinfo-cache-negative-ttl 0 --option fallback false)
      SECONDS=0
      if ! nix-store --check-validity "$main_out" 2> /dev/null; then
        drv="$(nix path-info --derivation "$flake")"
        if ! dry="$(nix-store --realise --dry-run "''${opts[@]}" "$drv" 2>&1)"; then
          echo "$dry" >&2
          exit 1
        fi
        mapfile -t missing < <(sed -n 's|^  \(/nix/store/.*\.drv\)$|\1|p' <<< "$dry")
        real=()
        if [ "''${#missing[@]}" -gt 0 ]; then
          mapfile -t real < <(nix derivation show "''${missing[@]}" | jq -r -f ${../scripts/real-builds.jq})
        fi
        if [ "''${#real[@]}" -gt 0 ]; then
          code="$(curl -sS -m 15 -o /dev/null -w '%{http_code}' "$cache/nix-cache-info")" || code=000
          [ "$code" = 000 ] && stop "the cache does not answer, is Pangolin connected? Nothing done"
          echo "''${#real[@]} packages no cache has, among them:"
          printf '  %s\n' "''${real[@]:0:10}"
          # counted from the first miss, not from the newest commit: a red
          # CI with a push every day must still be reported
          [ -e "$state/unbuilt" ] || touch "$state/unbuilt"
          if [ -n "$(find "$state/unbuilt" -mmin +1200)" ]; then
            notify_once "main is not built" "The cache has lacked packages for $host since yesterday, main is at $short. Look at the build-hosts runs on GitHub."
          fi
          stop "main ($short) is not in the cache yet"
        fi
        rm -f "$state/unbuilt"

        echo "building main ($short): ''${#missing[@]} glue derivations here, the rest from the caches"
        if ! nix-store --realise "''${opts[@]}" "$drv" 2>&1 > /dev/null | progress; then
          # once may be the network; twice for the same commit is reported
          if [ "$(cat "$state/failed" 2> /dev/null)" = "$rev" ]; then
            notify_once "System update failed" "main ($short) could not be built here. journalctl -u celestial-upgrade"
            exit 1
          fi
          printf '%s\n' "$rev" > "$state/failed"
          stop "main ($short) could not be built, trying again next time"
        fi
        rm -f "$state/failed"
      fi
      nix-store --realise --add-root "$state/system" "$main_out" > /dev/null
      echo "ready in $((SECONDS / 60))m $((SECONDS % 60))s"

      # without --no-reexec it first builds nixos-rebuild from a channel this
      # flake-only machine does not have
      touch "$state/pending"

      # The boot menu holds the last ten generations, run or not. The one made
      # here last is replaced if it never ran: a week of upgrades without a
      # reboot would push the running system out. Same boot as when it was
      # staged, and not switched to: it cannot have run. Its root stays until
      # the menu is written anew, the old entry still points at it.
      profile=/nix/var/nix/profiles/system
      boot="$(cat /proc/sys/kernel/random/boot_id)"
      staged=""
      [ -e "$state/staged" ] && staged="$(cat "$state/staged")"
      link="$(readlink "$profile")"
      if [ "$staged" = "$boot $link $current" ] && [ "$main_out" != "$current" ] \
        && [ "$current" != "$(readlink -f /run/booted-system)" ] \
        && [ "$current" != "$(readlink -f /run/current-system)" ]; then
        nix-store --realise --add-root "$state/replaced" "$current" > /dev/null
        nix-env --profile "$profile" --set "$main_out"
        number="''${link#system-}"
        nix-env --profile "$profile" --delete-generations "''${number%-link}"
      fi

      if ! nixos-rebuild ${cfg.operation} --no-reexec --store-path "$main_out"; then
        notify_once "System update failed" "main ($short) was downloaded but not installed. journalctl -u celestial-upgrade"
        exit 1
      fi
      rm -f "$state/pending" "$state/replaced"
      printf '%s\n' "$boot $(readlink "$profile") $main_out" > "$state/staged"
      printf '%s\n' "$main_out" > "$state/followed"
      echo "now on main ($short)"
      notify "System updated to main" ${
        lib.escapeShellArg (
          if cfg.operation == "boot" then
            "The new generation starts at the next boot."
          else
            "The new generation is running."
        )
      } || true
    '';
  };

  # `upgrade` in nushell: starts the upgrade and shows its log while it
  # runs, not only once it is over
  now = pkgs.writeShellApplication {
    name = "celestial-upgrade-now";
    runtimeInputs = [
      config.systemd.package
      pkgs.coreutils
    ];
    text = ''
      unit=celestial-upgrade-now.service
      journalctl --follow --unit "$unit" --since "@$(date +%s)" --output cat &
      journal=$!
      trap 'kill "$journal" 2>/dev/null || true' EXIT
      # the upgrade is a service: it goes on without this command
      trap 'echo "still running in the background: journalctl -fu $unit"; exit 130' INT
      rc=0
      systemctl start "$unit" || rc=$?
      # its last lines reach the journal just after it ends
      sleep 1
      exit "$rc"
    '';
  };

  unit = mode: {
    description = "Follow main: build this host's system from the packages CI cached";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    # a switch must not stop the upgrade that is running it
    restartIfChanged = false;
    unitConfig.X-StopOnRemoval = false;
    environment = config.nix.envVars // {
      HOME = "/root";
    };
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "celestial-upgrade";
      ExecStart = "${lib.getExe upgrade} ${mode}";
      Nice = 19;
      IOSchedulingClass = "idle";
    };
  };
in

{
  options.host.upgrade = {
    enable =
      lib.mkEnableOption "following main: every hour, build this host's system for the newest commit on main and make it the boot default. Every package comes from a cache, only the glue that assembles the system is built here; a generation made by hand is left alone"
      // {
        default = true;
      };

    operation = lib.mkOption {
      type = lib.types.enum [
        "boot"
        "switch"
      ];
      default = "boot";
      description = "boot: the new generation starts at the next boot. switch: it is activated right away, under whatever is running.";
    };

    repo = lib.mkOption {
      type = lib.types.str;
      default = "https://github.com/68656c6c/celestial";
      description = "Git repository whose main branch this host follows.";
    };

    cache = lib.mkOption {
      type = lib.types.str;
      default = "${attic.server}/${attic.cache}";
      description = "The cache CI pushes to. Asked when packages are missing, to tell packages CI has not built from a cache that is out of reach.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.celestial-upgrade = unit "auto";
    # `upgrade` in nushell: the same, now, and over a generation made by hand
    systemd.services.celestial-upgrade-now = unit "now";
    environment.systemPackages = [ now ];

    # On battery too: with nothing new this is one git request.
    systemd.timers.celestial-upgrade = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "hourly";
        Persistent = true;
        RandomizedDelaySec = "15m";
      };
    };

    security.polkit.extraConfig = ''
      polkit.addRule(function (action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units"
            && action.lookup("unit") == "celestial-upgrade-now.service"
            && action.lookup("verb") == "start"
            && subject.isInGroup("wheel")) {
          return polkit.Result.YES;
        }
      });
    '';
  };
}
