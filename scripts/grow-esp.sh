#!/usr/bin/env bash
# A bigger ESP for a host whose swap partition is the last on the disk, made
# while it runs: swap gives up its end, a new ESP goes there, takes over the
# old one's files, its partition label and its firmware entry. Root is not
# touched. The old ESP stays, as "disk-main-ESP-old" with a firmware entry
# "Old ESP" last in the boot order, until a boot from the new one worked.
#
#   sudo grow-esp.sh move [size]   new ESP of size (default 4G), /boot on it
#   sudo grow-esp.sh finish        after booting from it: drop "Old ESP"
set -euo pipefail

ESP_LABEL="disk-main-ESP"
OLD_LABEL="disk-main-ESP-old"
SWAP_LABEL="disk-main-swap"
LINUX="Linux Boot Manager"
FALLBACK="Old ESP"

[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
for t in sgdisk mkfs.vfat; do
  command -v "$t" >/dev/null || {
    echo "missing $t: nix shell nixpkgs#gptfdisk nixpkgs#dosfstools -c sudo $0 $*" >&2
    exit 1
  }
done

part() { readlink -f "/dev/disk/by-partlabel/$1"; }
num() { cat "/sys/class/block/$(basename "$1")/partition"; }
entry() { sed -n "s/^Boot\([0-9A-F]\{4\}\)\* $1\b.*/\1/p" <<<"$2" | head -1; }

case "${1:-}" in
  move)
    size=${2:-4G}
    esp_mib=$(numfmt --from=iec "$size")
    esp_mib=$((esp_mib / 1048576))
    [ -e "/dev/disk/by-partlabel/$OLD_LABEL" ] && { echo "$OLD_LABEL exists already: moved before? (finish)" >&2; exit 1; }
    esp=$(part $ESP_LABEL) swap=$(part $SWAP_LABEL)
    [ -b "$esp" ] && [ -b "$swap" ] || { echo "no $ESP_LABEL or $SWAP_LABEL partition" >&2; exit 1; }
    disk=/dev/$(lsblk -no PKNAME "$swap")
    [ "/dev/$(lsblk -no PKNAME "$esp")" = "$disk" ] || { echo "ESP and swap on different disks" >&2; exit 1; }
    sn=$(num "$swap") en=$(num "$esp")
    sys=/sys/class/block/$(basename "$swap")
    start=$(cat "$sys/start") sectors=$(cat "$sys/size")
    # swap must be the last partition: the new one goes behind it
    for p in /sys/class/block/"$(basename "$disk")"*/start; do
      [ "$(cat "$p")" -le "$start" ] || { echo "a partition lies behind swap: $(dirname "$p")" >&2; exit 1; }
    done
    swap_mib=$((sectors * 512 / 1048576 - esp_mib - 1))
    [ "$swap_mib" -ge 1024 ] || { echo "swap is too small to give up $size" >&2; exit 1; }
    used_kib=$(awk -v s="$swap" '$1 == s { print $4 }' /proc/swaps)
    free_kib=$(awk '/^MemAvailable:/ { print $2 }' /proc/meminfo)
    [ "${used_kib:-0}" -lt $((free_kib / 2)) ] || { echo "too much in swap to turn it off now" >&2; exit 1; }
    new=$(($(sgdisk -p "$disk" | awk '/^ +[0-9]+ / { n = $1 } END { print n }') + 1))
    echo "disk $disk: swap p$sn ${swap_mib}MiB from now on, new ESP p$new of ${esp_mib}MiB behind it, old ESP p$en stays"

    swapoff "$swap"
    sgdisk -d "$sn" -n "$sn:$start:+${swap_mib}M" -t "$sn:8200" -c "$sn:$SWAP_LABEL" \
      -n "$new:0:0" -t "$new:EF00" -c "$new:$ESP_LABEL-new" "$disk" >/dev/null
    partx -u "$disk" 2>/dev/null || true
    partx -a "$disk" 2>/dev/null || true
    udevadm settle
    newp=$(part "$ESP_LABEL-new")
    [ -b "$newp" ] || { echo "the kernel does not see the new partition: stop here, swap is off and the table is changed" >&2; exit 1; }
    mkswap -q -L swap "$swap"
    swapon "$swap"
    mkfs.vfat -F 32 -n ESP "$newp" >/dev/null

    ls /boot >/dev/null # an automounted ESP mounts on use
    tmp=$(mktemp -d)
    mount "$newp" "$tmp"
    cp -r --preserve=timestamps /boot/. "$tmp/"
    diff -r /boot "$tmp" >/dev/null || { umount "$tmp"; echo "the copy differs from /boot" >&2; exit 1; }
    umount "$tmp"
    rmdir "$tmp"
    echo "files copied"

    sgdisk -c "$en:$OLD_LABEL" -c "$new:$ESP_LABEL" "$disk" >/dev/null
    partx -u "$disk" 2>/dev/null || true
    udevadm trigger --subsystem-match=block --action=change
    udevadm settle
    [ "$(part $ESP_LABEL)" = "$newp" ] || { echo "$ESP_LABEL does not point at $newp yet" >&2; exit 1; }
    umount /boot 2>/dev/null || true
    ls /boot >/dev/null 2>&1 || mount /boot
    [ "$(readlink -f "$(findmnt -no SOURCE -t vfat /boot)")" = "$newp" ] || { echo "/boot is not on $newp" >&2; exit 1; }
    echo "/boot is the new ESP"

    # lanzaboote's signed systemd-boot
    loader='\EFI\systemd\systemd-bootx64.efi'
    [ -e /boot/EFI/systemd/systemd-bootx64.efi ] || { echo "no /boot/EFI/systemd/systemd-bootx64.efi" >&2; exit 1; }
    entries="$(efibootmgr)"
    old=$(entry "$LINUX" "$entries")
    [ -n "$old" ] || { echo "no \"$LINUX\" firmware entry" >&2; exit 1; }
    efibootmgr -q -b "$old" -B
    efibootmgr -q -c -d "$disk" -p "$en" -L "$FALLBACK" -l "$loader"
    efibootmgr -q -c -d "$disk" -p "$new" -L "$LINUX" -l "$loader"
    # the new entry first, the fallback last
    entries="$(efibootmgr)"
    first=$(entry "$LINUX" "$entries") last=$(entry "$FALLBACK" "$entries")
    rest=$(sed -n 's/^BootOrder: //p' <<<"$entries" | tr ',' '\n' | awk -v a="$first" -v b="$last" 'NF && $0 != a && $0 != b' | paste -sd,)
    efibootmgr -q -o "$first${rest:+,$rest},$last"
    # the EAC entry points at the old ESP: eac-boot makes it again on the new
    eac=$(entry "NixOS EAC" "$entries")
    [ -z "$eac" ] || { efibootmgr -q -b "$eac" -B; systemctl restart eac-boot.service || true; }
    efibootmgr | grep -E '^Boot(Order|[0-9A-F]{4}\* )'
    df -h /boot
    echo "Reboot. Back in NixOS: sudo grow-esp.sh finish"
    ;;
  finish)
    entries="$(efibootmgr)"
    current=$(sed -n 's/^BootCurrent: //p' <<<"$entries")
    [ "$current" = "$(entry "$LINUX" "$entries")" ] || { echo "this boot did not come through \"$LINUX\" (BootCurrent $current): keep the old ESP" >&2; exit 1; }
    ls /boot >/dev/null
    [ "$(readlink -f "$(findmnt -no SOURCE -t vfat /boot)")" = "$(part $ESP_LABEL)" ] || { echo "/boot is not $ESP_LABEL" >&2; exit 1; }
    fb=$(entry "$FALLBACK" "$entries")
    [ -z "$fb" ] || efibootmgr -q -b "$fb" -B
    echo "done: \"$FALLBACK\" removed. $OLD_LABEL ($(part $OLD_LABEL)) is unused from here on"
    ;;
  *)
    sed -n '2,10p' "$0"
    exit 1
    ;;
esac
