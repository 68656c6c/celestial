#!/usr/bin/env bash
# A bigger ESP for a host whose swap partition is the last on the disk, made
# while it runs: swap gives up its end, a new ESP goes there, takes over the
# old one's files, its partition label and its firmware entry. Root is not
# touched. The old ESP stays, as "disk-main-ESP-old" with a firmware entry
# "Old ESP" second in the boot order, until a boot from the new one worked.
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
needs=(efibootmgr)
[ "${1:-}" != move ] || needs+=(sgdisk mkfs.vfat)
for t in "${needs[@]}"; do
  command -v "$t" >/dev/null || {
    echo "missing $t: nix shell nixpkgs#gptfdisk nixpkgs#dosfstools nixpkgs#efibootmgr -c sudo $0 $*" >&2
    exit 1
  }
done

part() { readlink -f "/dev/disk/by-partlabel/$1"; }
num() { cat "/sys/class/block/$(basename "$1")/partition"; }
entry() { sed -n "s/^Boot\([0-9A-F]\{4\}\)\*\{0,1\} $1\b.*/\1/p" <<<"$2" | head -1; }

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
    # a run that stopped after partitioning carries on from there
    resume=0
    [ ! -e "/dev/disk/by-partlabel/$ESP_LABEL-new" ] || resume=1
    if [ "$resume" = 0 ]; then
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
    fi
    # everything that could refuse, before anything changes
    [ "$(cat "/sys/block/$(basename "$disk")/queue/logical_block_size")" = 512 ] || { echo "not 512-byte sectors: sysfs and sgdisk would count apart" >&2; exit 1; }
    ls /boot >/dev/null # an automounted ESP mounts on use
    # lanzaboote's signed systemd-boot
    loader='\EFI\systemd\systemd-bootx64.efi'
    [ -e /boot/EFI/systemd/systemd-bootx64.efi ] || { echo "no /boot/EFI/systemd/systemd-bootx64.efi" >&2; exit 1; }
    entries="$(efibootmgr)"
    [ "$(grep -c "^Boot[0-9A-F]\{4\}\*\{0,1\} $LINUX\b" <<<"$entries")" = 1 ] || { echo "not exactly one \"$LINUX\" firmware entry" >&2; exit 1; }
    old=$(entry "$LINUX" "$entries")

    if [ "$resume" = 0 ]; then
      new=$(($(sgdisk -p "$disk" | awk '/^ +[0-9]+ / { n = $1 } END { print n }') + 1))
      echo "disk $disk: swap p$sn ${swap_mib}MiB from now on, new ESP p$new of ${esp_mib}MiB behind it, old ESP p$en stays"
      swapoff "$swap"
      sgdisk -d "$sn" -n "$sn:$start:+${swap_mib}M" -t "$sn:8200" -c "$sn:$SWAP_LABEL" \
        -n "$new:0:0" -t "$new:EF00" -c "$new:$ESP_LABEL-new" "$disk" >/dev/null
      partx -u "$disk" || true
      partx -a "$disk" 2>/dev/null || true
      udevadm settle
    else
      echo "the partitions are made already, carrying on from there"
    fi
    newp=$(part "$ESP_LABEL-new")
    [ -b "$newp" ] || { echo "the kernel does not see the new partition: stop here, swap is off and the table is changed" >&2; exit 1; }
    new=$(num "$newp")
    # sgdisk may end swap a few sectors short, so the next partition is aligned
    gpt_size=$(sgdisk -i "$sn" "$disk" | awk '/^Partition size:/ { print $3 }')
    [ "$(cat "$sys/size")" = "$gpt_size" ] || { echo "the kernel's swap size ($(cat "$sys/size")) is not the table's ($gpt_size): stop here" >&2; exit 1; }
    if ! awk -v s="$swap" '$1 == s { found = 1 } END { exit !found }' /proc/swaps; then
      mkswap -q -L swap "$swap"
      udevadm settle
      swapon "$swap"
    fi
    mkfs.vfat -F 32 -n ESP "$newp" >/dev/null

    tmp=$(mktemp -d)
    trap 'umount "$tmp" 2>/dev/null || true; rmdir "$tmp" 2>/dev/null || true' EXIT
    mount "$newp" "$tmp"
    cp -r --preserve=timestamps /boot/. "$tmp/"
    diff -r /boot "$tmp" >/dev/null || { echo "the copy differs from /boot" >&2; exit 1; }
    umount "$tmp"
    echo "files copied"

    # Firmware entries before the relabel: if a step after them stops, a
    # reboot finds firmware and fstab both on the new ESP. The fallback comes
    # second, ahead of Windows.
    efibootmgr -q -c -d "$disk" -p "$en" -L "$FALLBACK" -l "$loader"
    efibootmgr -q -c -d "$disk" -p "$new" -L "$LINUX" -l "$loader"
    efibootmgr -q -b "$old" -B
    entries="$(efibootmgr)"
    first=$(entry "$LINUX" "$entries") second=$(entry "$FALLBACK" "$entries")
    [ -n "$first" ] && [ -n "$second" ] || { echo "the new firmware entries are missing" >&2; exit 1; }
    rest=$(sed -n 's/^BootOrder: //p' <<<"$entries" | tr ',' '\n' | awk -v a="$first" -v b="$second" 'NF && $0 != a && $0 != b' | paste -sd,)
    efibootmgr -q -o "$first,$second${rest:+,$rest}"
    # the EAC entry points at the old ESP: eac-boot makes it again on the new
    eac=$(entry "NixOS EAC" "$entries")
    [ -z "$eac" ] || efibootmgr -q -b "$eac" -B

    # one write: from here fstab's label is on the new ESP as well
    sgdisk -c "$en:$OLD_LABEL" -c "$new:$ESP_LABEL" "$disk" >/dev/null
    udevadm trigger --action=change "$esp" "$newp"
    udevadm settle
    remounted=0
    if [ "$(part $ESP_LABEL)" = "$newp" ] && umount /boot; then
      ls /boot >/dev/null 2>&1 || mount /boot
      [ "$(readlink -f "$(findmnt -no SOURCE -t vfat /boot)")" != "$newp" ] || remounted=1
    fi
    efibootmgr | grep -E '^Boot(Order|[0-9A-F]{4}\*? )'
    if [ "$remounted" = 1 ]; then
      systemctl restart eac-boot.service 2>/dev/null || true
      df -h /boot
      echo "/boot is the new ESP. Reboot. Back in NixOS: sudo grow-esp.sh finish"
    else
      echo "/boot did not move over while running; firmware and partition labels are done. Reboot now, before any rebuild. Back in NixOS: sudo grow-esp.sh finish"
    fi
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
