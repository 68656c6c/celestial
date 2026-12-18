{
  config,
  lib,
  pkgs,
  ...
}:

# Windows sits on its own disk with its own ESP, out of systemd-boot's sight:
# the firmware boots it. Windows puts itself first in the firmware's boot
# order now and then.

let
  cfg = config.host.windows;

  # the four-digit number of the firmware boot entry with this label
  entryScript = ''
    entry() {
      efibootmgr | sed -n "s/^Boot\([0-9A-F]\{4\}\)\* $1\b.*/\1/p" | head -1
    }
  '';

  linuxFirst = pkgs.writeShellApplication {
    name = "linux-boot-first";
    runtimeInputs = [
      pkgs.efibootmgr
      pkgs.gnused
      pkgs.gnugrep
      pkgs.coreutils
    ];
    text = entryScript + ''
      linux="$(entry "Linux Boot Manager")"
      [ -n "$linux" ] || { echo "no Linux Boot Manager entry"; exit 0; }
      order="$(efibootmgr | sed -n 's/^BootOrder: //p')"
      case "$order" in "$linux"*) exit 0 ;; esac
      rest="$(printf '%s\n' "$order" | tr ',' '\n' | grep -vx "$linux" | paste -sd, || true)"
      efibootmgr -q -o "$linux''${rest:+,$rest}"
      echo "boot order was $order, Linux Boot Manager is first again"
    '';
  };

  windowsNext = pkgs.writeShellApplication {
    name = "boot-windows-next";
    runtimeInputs = [
      pkgs.efibootmgr
      pkgs.gnused
      pkgs.coreutils
    ];
    text = entryScript + ''
      windows="$(entry "Windows Boot Manager")"
      [ -n "$windows" ] || { echo "no Windows Boot Manager entry" >&2; exit 1; }
      efibootmgr -q -n "$windows"
    '';
  };

  # BlueZ and Windows share the adapter's address, so a device paired in one
  # holds the other's key and refuses it. Windows' keys are copied over at
  # every boot: pair on Linux once, then in Windows, and both work.
  keysFromWindows = pkgs.writeShellApplication {
    name = "bluetooth-keys-from-windows";
    runtimeInputs = [
      pkgs.chntpw
      pkgs.coreutils
      pkgs.gawk
      pkgs.gnused
      pkgs.ntfs3g
      pkgs.util-linux
    ];
    text = ''
      work="$(mktemp -d)"
      mkdir "$work/mnt"
      trap 'umount "$work/mnt" 2>/dev/null || true; rm -rf "$work"' EXIT

      found=""
      while read -r dev; do
        mount -t ntfs3 -o ro "$dev" "$work/mnt" 2>/dev/null \
          || ntfs-3g -o ro "$dev" "$work/mnt" 2>/dev/null \
          || continue
        if [ -f "$work/mnt/Windows/System32/config/SYSTEM" ]; then
          cp "$work/mnt/Windows/System32/config/SYSTEM" "$work/SYSTEM"
          found="$dev"
        fi
        umount "$work/mnt"
        [ -n "$found" ] && break
      done < <(lsblk -rpno PATH,FSTYPE | awk '$2 == "ntfs" { print $1 }')
      [ -n "$found" ] || { echo "no Windows installation found"; exit 0; }

      reged -x "$work/SYSTEM" 'HKEY_LOCAL_MACHINE\SYSTEM' \
        '\ControlSet001\Services\BTHPORT\Parameters\Keys' "$work/keys.reg" > /dev/null || true
      [ -s "$work/keys.reg" ] || { echo "no Bluetooth keys in Windows on $found"; exit 0; }

      # "<adapter> <device> <key>" for every classic link key: a value of 16
      # bytes under Keys\<adapter>. LE devices keep theirs in subkeys.
      gawk '
        { sub(/\r$/, "") }
        /^\[/ { adapter = ""; if (match($0, /\\Keys\\([0-9a-fA-F]{12})\]$/, m)) adapter = tolower(m[1]); next }
        adapter != "" && match($0, /^"([0-9a-fA-F]{12})"=hex:(([0-9a-fA-F]{2},?){16})$/, m) {
          key = toupper(m[2]); gsub(/,/, "", key); print adapter, tolower(m[1]), key
        }
      ' "$work/keys.reg" | while read -r adapter device key; do
        adapter="$(printf '%s' "$adapter" | sed 's/../&:/g; s/:$//' | tr a-f A-F)"
        device="$(printf '%s' "$device" | sed 's/../&:/g; s/:$//' | tr a-f A-F)"
        info="/var/lib/bluetooth/$adapter/$device/info"
        if [ ! -f "$info" ]; then
          echo "$device: paired in Windows only, pair it here once too"
          continue
        fi
        current="$(sed -n '/^\[LinkKey\]/,/^\[/ s/^Key=//p' "$info")"
        if [ -z "$current" ]; then
          echo "$device: no link key here, not a classic device"
        elif [ "$current" != "$key" ]; then
          sed -i "/^\[LinkKey\]/,/^\[/ s/^Key=.*/Key=$key/" "$info"
          echo "$device: key taken from Windows"
        fi
      done
    '';
  };
in

{
  options.host.windows.enable = lib.mkEnableOption "Windows on its own disk next to NixOS: systemd-boot kept first in the firmware boot order, `reboot-windows` for one boot into Windows, and Bluetooth pairing keys taken from Windows";

  config = lib.mkIf cfg.enable {
    systemd.services.linux-boot-first = {
      description = "Put systemd-boot back first in the firmware boot order";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe linuxFirst;
      };
    };

    # the firmware's BootNext: Windows once, Linux again after it
    systemd.services.reboot-windows = {
      description = "Reboot into Windows, once";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe windowsNext;
        ExecStartPost = "${lib.getExe' pkgs.systemd "systemctl"} reboot --no-block";
      };
    };
    environment.systemPackages = [
      (pkgs.writeShellScriptBin "reboot-windows" ''
        exec systemctl start reboot-windows.service
      '')
    ];
    security.polkit.extraConfig = ''
      polkit.addRule(function (action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units"
            && action.lookup("unit") == "reboot-windows.service"
            && action.lookup("verb") == "start"
            && subject.isInGroup("wheel")) {
          return polkit.Result.YES;
        }
      });
    '';

    systemd.services.bluetooth-keys-from-windows = {
      description = "Take Windows' Bluetooth pairing keys";
      wantedBy = [ "bluetooth.service" ];
      before = [ "bluetooth.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe keysFromWindows;
      };
    };
  };
}
