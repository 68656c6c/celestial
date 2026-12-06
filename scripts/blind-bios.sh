#!/usr/bin/env bash
# Change BIOS settings without seeing the BIOS: written for io (ASUS TUF
# GAMING B550-PLUS, BIOS 3645), whose setup screen went black once ReBAR and
# Above 4G decoding were on with its GTX 970.
#
# The BIOS keeps its settings in the "Setup" variable, which only exists
# before an OS starts. The EDK2 shell runs there: started once from
# systemd-boot, it runs startup.nsh from the ESP by itself and resets.
#
#   sudo blind-bios.sh dump     next boot: copy Setup to the ESP, reset
#   sudo blind-bios.sh edit     Above 4G decoding and ReBAR off in that copy;
#                               next boot: load it, copy Setup again, reset
#   sudo blind-bios.sh csm      the same for CSM on, video option ROM legacy only:
#                               a card without UEFI video (GOP) shows the BIOS
#   sudo blind-bios.sh check    did the BIOS take it
#   sudo blind-bios.sh status   boot entries, files on the ESP, the shell's log
#   sudo blind-bios.sh clean    remove the shell, its scripts and boot entry
#
# Offsets from IFRExtractor over the Setup module of BIOS 3645; another
# version can have them elsewhere, so the BIOS version is checked first.
# Needs Secure Boot off: the shell is not signed.
set -euo pipefail

GUID=EC87D643-EBA4-4BB5-A1E5-3F3E36B20DA9
SIZE=514 # 0x202, the Setup varstore
ABOVE_4G=$((0x1BA))
REBAR=$((0x1BB))
CSM=$((0x1F2))
BOOT_DEVICES=$((0x1F8)) # 0 UEFI and Legacy OPROM, 1 Legacy OPROM only, 2 UEFI only
VIDEO=$((0x1FB))        # 0 Ignore, 1 UEFI only, 2 Legacy only
BOARD="TUF GAMING B550-PLUS"
BIOS=3645
LABEL="Blind BIOS shell"
ESP=/boot
DIR=$ESP/EFI/blind-bios
ENTRY=blind-bios.conf

[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
[ "$(cat /sys/class/dmi/id/board_name)" = "$BOARD" ] && [ "$(cat /sys/class/dmi/id/bios_version)" = "$BIOS" ] || {
  echo "made for $BOARD BIOS $BIOS, this is $(cat /sys/class/dmi/id/board_name) BIOS $(cat /sys/class/dmi/id/bios_version)" >&2
  exit 1
}

tools() {
  command -v efibootmgr >/dev/null \
    || PATH="$(nix build --no-link --print-out-paths nixpkgs#efibootmgr^out)/bin:$PATH"
}

u32() { od -An -tu4 -j "$2" -N4 "$1" | tr -d ' '; }
byte() { od -An -tu1 -j "$2" -N1 "$1" | tr -d ' '; }
# CRC32 as gBS->CalculateCrc32 makes it: gzip's trailer holds the same one
crc() { head -c "$2" "$1" | gzip -c | tail -c8 | head -c4; }

# dmpstore's record: NameSize, DataSize, Name, Guid, Attributes, Data, CRC32
data_at() {
  local f=$1 ns
  ns=$(u32 "$f" 0)
  echo $((8 + ns + 16 + 4))
}

valid() {
  local f=$1 ns ds len
  ns=$(u32 "$f" 0)
  ds=$(u32 "$f" 4)
  len=$((8 + ns + 16 + 4 + ds))
  [ "$ns" = 12 ] || { echo "$f: the name is not Setup" >&2; return 1; }
  [ "$ds" = "$SIZE" ] || { echo "$f: Setup is $ds bytes, BIOS $BIOS's is $SIZE" >&2; return 1; }
  [ "$(stat -c %s "$f")" = $((len + 4)) ] || { echo "$f: not one dmpstore record" >&2; return 1; }
  cmp -s <(crc "$f" "$len") <(tail -c4 "$f") || { echo "$f: CRC does not match" >&2; return 1; }
}

show() {
  local f=$1 d
  d=$(data_at "$f")
  echo "  Above 4G decoding: $(byte "$f" $((d + ABOVE_4G)))  ReBAR: $(byte "$f" $((d + REBAR)))  CSM: $(byte "$f" $((d + CSM)))   (0 off, 1 on)"
  echo "  Video OPROM policy: $(byte "$f" $((d + VIDEO)))  Boot Device Control: $(byte "$f" $((d + BOOT_DEVICES)))   (video: 0 ignore, 1 UEFI, 2 legacy)"
}

secure_boot_off() {
  local v
  v=$(od -An -tu1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | awk '{ print $NF }' || true)
  [ "$v" != 1 ] || { echo "Secure Boot is on: the shell is not signed and would not start" >&2; exit 1; }
}

# The shell runs the startup.nsh next to itself. Nested ifs find this ESP
# among the disks (Windows has its own) and stop at the first: a failed
# redirect to another disk ends the whole script.
write_nsh() {
  {
    echo "@echo -off"
    for i in 0 1 2 3 4 5 6 7 8 9; do
      printf '%*sif exist fs%s:\\EFI\\blind-bios\\shellx64.efi then\n%*sfs%s:\n%*selse\n' \
        "$i" "" "$i" "$((i + 1))" "" "$i" "$i" ""
    done
    printf '%*secho blind-bios: no disk with \\EFI\\blind-bios\n' 10 ""
    printf '%*sreset\n' 10 ""
    for i in 9 8 7 6 5 4 3 2 1 0; do
      printf '%*sendif\n' "$i" ""
    done
    cat <<'NSH'
cd \EFI\blind-bios
echo shell ran >>a run.log
cd >>a run.log
NSH
    cat
    echo "reset"
  } | sed 's/$/\r/' >"$DIR/startup.nsh"
}

# The firmware's own BootNext does not start it on this board, so systemd-boot
# does: a loader entry, picked once.
boot_shell_next() {
  printf 'title %s\nefi /EFI/blind-bios/shellx64.efi\nsort-key zzz-blind-bios\n' "$LABEL" \
    >"$ESP/loader/entries/$ENTRY"
  bootctl set-oneshot "$ENTRY"
  echo "Next boot starts the shell once, through systemd-boot, then it resets into the normal boot."
}

# the firmware entry of the first version of this script
drop_firmware_entry() {
  local entries n
  entries="$(efibootmgr)"
  n="$(sed -n "s/^Boot\([0-9A-F]\{4\}\)\*\{0,1\} $LABEL\b.*/\1/p" <<<"$entries" | head -1)"
  [ -z "$n" ] || efibootmgr -q -b "$n" -B
}

case "${1:-}" in
  dump)
    tools
    secure_boot_off
    mkdir -p "$DIR"
    install -m 0644 "$(nix build --no-link --print-out-paths nixpkgs#edk2-uefi-shell)/shell.efi" "$DIR/shellx64.efi"
    rm -f "$DIR"/setup-*.bin "$DIR"/*.log
    drop_firmware_entry
    write_nsh <<EOF
dmpstore Setup -guid $GUID -s setup-before.bin >>a run.log
EOF
    boot_shell_next
    echo "Reboot now. Back in NixOS: sudo blind-bios.sh edit (or csm)"
    ;;
  edit | csm)
    # setting=offset:value:largest allowed
    if [ "$1" = edit ]; then
      changes=("Above 4G decoding=$ABOVE_4G:0:1" "ReBAR=$REBAR:0:1")
    else
      # the GTX 970 shows nothing through UEFI (no GOP): its legacy video BIOS does
      changes=("CSM=$CSM:1:1" "Boot Device Control=$BOOT_DEVICES:0:2" "Video OPROM policy=$VIDEO:2:2")
    fi
    tools
    secure_boot_off
    [ -e "$DIR/setup-before.bin" ] || { echo "no copy of Setup on the ESP: did the shell run? (sudo blind-bios.sh dump, reboot)" >&2; exit 1; }
    valid "$DIR/setup-before.bin"
    [ -e /root/blind-bios-setup-before.bin ] || cp "$DIR/setup-before.bin" /root/blind-bios-setup-before.bin
    echo "now:"
    show "$DIR/setup-before.bin"
    d=$(data_at "$DIR/setup-before.bin")
    rm -f "$DIR/setup-check.bin" "$DIR/load.log"
    cp "$DIR/setup-before.bin" "$DIR/setup-after.bin"
    differs=0
    for c in "${changes[@]}"; do
      name=${c%%=*} rest=${c#*=}
      off=${rest%%:*} rest=${rest#*:}
      val=${rest%%:*} max=${rest#*:}
      cur=$(byte "$DIR/setup-before.bin" $((d + off)))
      [ "$cur" -le "$max" ] || { echo "$name is $cur, more than $max: the layout is not what the script expects" >&2; exit 1; }
      [ "$cur" = "$val" ] && continue
      differs=1
      printf %b "\\x$(printf %02x "$val")" | dd of="$DIR/setup-after.bin" bs=1 seek=$((d + off)) conv=notrunc status=none
    done
    [ "$differs" = 1 ] || { echo "already set: nothing to load" >&2; exit 1; }
    len=$(($(stat -c %s "$DIR/setup-after.bin") - 4))
    crc "$DIR/setup-after.bin" "$len" | dd of="$DIR/setup-after.bin" bs=1 seek="$len" conv=notrunc status=none
    valid "$DIR/setup-after.bin"
    echo "to load:"
    show "$DIR/setup-after.bin"
    echo "bytes that differ (offset, before, after):"
    cmp -l "$DIR/setup-before.bin" "$DIR/setup-after.bin" || true
    write_nsh <<EOF
dmpstore Setup -guid $GUID -l setup-after.bin >a load.log
dmpstore Setup -guid $GUID -s setup-check.bin >>a run.log
EOF
    boot_shell_next
    echo "A copy of the original is in /root/blind-bios-setup-before.bin."
    echo "Reboot now. Back in NixOS: sudo blind-bios.sh check"
    ;;
  check)
    [ -e "$DIR/setup-check.bin" ] || { echo "no setup-check.bin: the shell did not run the load" >&2; exit 1; }
    valid "$DIR/setup-check.bin"
    echo "the BIOS holds now:"
    show "$DIR/setup-check.bin"
    [ -e "$DIR/load.log" ] && { echo "the shell said:"; tr -d '\r' <"$DIR/load.log"; }
    if cmp -s "$DIR/setup-check.bin" "$DIR/setup-after.bin"; then
      echo "Written and read back. The BIOS screen should show again from the next boot."
    else
      echo "Not taken as written: the BIOS may lock Setup. Nothing else changed."
    fi
    ;;
  status)
    tools
    efibootmgr | grep -E "^Boot(Current|Next|Order)|$LABEL" || true
    echo "systemd-boot, next boot only: $(tail -c +5 /sys/firmware/efi/efivars/LoaderEntryOneShot-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f 2>/dev/null | tr -d "\000" || true)"
    ls -l "$ESP/loader/entries/$ENTRY" 2>/dev/null || true
    ls -l "$DIR" 2>/dev/null || echo "no $DIR"
    [ ! -e "$DIR/run.log" ] || { echo "the shell said:"; tr -d "\r\000" <"$DIR/run.log"; }
    ;;
  clean)
    tools
    drop_firmware_entry
    rm -rf "$DIR" "$ESP/loader/entries/$ENTRY"
    echo "shell, scripts and boot entry removed; /root/blind-bios-setup-before.bin stays"
    ;;
  *)
    sed -n '2,20p' "$0"
    exit 1
    ;;
esac
