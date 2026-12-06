#!/usr/bin/env bash
# Change BIOS settings without seeing the BIOS: written for io (ASUS TUF
# GAMING B550-PLUS, BIOS 3645), whose GTX 970 has no UEFI video (GOP), so the
# setup screen stays black with CSM off.
#
# The BIOS keeps its settings in variables ("Setup", "SecureBootSetup") that
# only exist before an OS starts. The EDK2 shell runs there: started once
# from systemd-boot, it runs startup.nsh from the ESP by itself and resets.
#
#   sudo blind-bios.sh dump        next boot: copy the settings to the ESP
#   sudo blind-bios.sh edit        Above 4G decoding and ReBAR off
#   sudo blind-bios.sh csm         CSM on, legacy video: the BIOS screen shows
#   sudo blind-bios.sh secureboot  CSM off, OS Type "Windows UEFI mode":
#                                  Secure Boot on with the enrolled keys
#                                  (these three change that copy; next boot
#                                  loads it and copies it again)
#   sudo blind-bios.sh check       did the BIOS take it
#   sudo blind-bios.sh status      boot entries, files on the ESP, the shell's log
#   sudo blind-bios.sh clean       remove the shell, its scripts and boot entry
#
# Offsets from IFRExtractor over the Setup module of BIOS 3645; another
# version can have them elsewhere, so the BIOS version is checked first.
# With sbctl's keys on this machine the shell is signed with them, so it
# still starts once Secure Boot is on.
set -euo pipefail

SETUP_GUID=EC87D643-EBA4-4BB5-A1E5-3F3E36B20DA9
SB_GUID=7B59104A-C00D-4158-87FF-F04D6396A915
# in Setup
ABOVE_4G=$((0x1BA))
REBAR=$((0x1BB))
CSM=$((0x1F2))
BOOT_DEVICES=$((0x1F8)) # 0 UEFI and Legacy OPROM, 1 Legacy OPROM only, 2 UEFI only
VIDEO=$((0x1FB))        # 0 Ignore, 1 UEFI only, 2 Legacy only
# in SecureBootSetup
OS_TYPE=0 # 0 Other OS, 1 Windows UEFI mode
BOARD="TUF GAMING B550-PLUS"
BIOS=3645
LABEL="Blind BIOS shell"
ESP=/boot
DIR=$ESP/EFI/blind-bios
ENTRY=blind-bios.conf
KEYS=/var/lib/sbctl/keys/db
BACKUP=/root/blind-bios

# variable: its GUID, the size of its data, its files' prefix on the ESP
declare -A GUIDS=([Setup]=$SETUP_GUID [SecureBootSetup]=$SB_GUID)
declare -A SIZES=([Setup]=514 [SecureBootSetup]=7)
declare -A FILES=([Setup]=setup [SecureBootSetup]=sbs)
VARS=(Setup SecureBootSetup)

[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
[ "$(cat /sys/class/dmi/id/board_name)" = "$BOARD" ] && [ "$(cat /sys/class/dmi/id/bios_version)" = "$BIOS" ] || {
  echo "made for $BOARD BIOS $BIOS, this is $(cat /sys/class/dmi/id/board_name) BIOS $(cat /sys/class/dmi/id/bios_version)" >&2
  exit 1
}

tools() {
  command -v efibootmgr >/dev/null \
    || PATH="$(nix build --no-link --print-out-paths nixpkgs#efibootmgr^out)/bin:$PATH"
  command -v sbverify >/dev/null \
    || PATH="$(nix build --no-link --print-out-paths nixpkgs#sbsigntool)/bin:$PATH"
}

u32() { od -An -tu4 -j "$2" -N4 "$1" | tr -d ' '; }
byte() { od -An -tu1 -j "$2" -N1 "$1" | tr -d ' '; }
# CRC32 as gBS->CalculateCrc32 makes it: gzip's trailer holds the same one
crc() { head -c "$2" "$1" | gzip -c | tail -c8 | head -c4; }
recrc() {
  local len
  len=$(($(stat -c %s "$1") - 4))
  crc "$1" "$len" | dd of="$1" bs=1 seek="$len" conv=notrunc status=none
}

# dmpstore's record: NameSize, DataSize, Name, Guid, Attributes, Data, CRC32
data_at() {
  local f=$1 ns
  ns=$(u32 "$f" 0)
  echo $((8 + ns + 16 + 4))
}

valid() {
  local f=$1 var=$2 ns ds len
  ns=$(u32 "$f" 0)
  ds=$(u32 "$f" 4)
  len=$((8 + ns + 16 + 4 + ds))
  [ "$ns" = $(((${#var} + 1) * 2)) ] || { echo "$f: the name is not $var" >&2; return 1; }
  [ "$ds" = "${SIZES[$var]}" ] || { echo "$f: $var is $ds bytes, BIOS $BIOS's is ${SIZES[$var]}" >&2; return 1; }
  [ "$(stat -c %s "$f")" = $((len + 4)) ] || { echo "$f: not one dmpstore record" >&2; return 1; }
  cmp -s <(crc "$f" "$len") <(tail -c4 "$f") || { echo "$f: CRC does not match" >&2; return 1; }
}

# The settings at one stage (before, after, check); a variable without a
# file of that stage is shown as it was before.
show() {
  local f g d e
  f=$DIR/setup-$1.bin g=$DIR/sbs-$1.bin
  [ -e "$f" ] || f=$DIR/setup-before.bin
  [ -e "$g" ] || g=$DIR/sbs-before.bin
  d=$(data_at "$f") e=$(data_at "$g")
  echo "  Above 4G decoding: $(byte "$f" $((d + ABOVE_4G)))  ReBAR: $(byte "$f" $((d + REBAR)))  CSM: $(byte "$f" $((d + CSM)))   (0 off, 1 on)"
  echo "  Video OPROM policy: $(byte "$f" $((d + VIDEO)))  Boot Device Control: $(byte "$f" $((d + BOOT_DEVICES)))   (video: 0 ignore, 1 UEFI, 2 legacy)"
  echo "  OS Type: $(byte "$g" $((e + OS_TYPE)))   (0 Other OS, 1 Windows UEFI mode: Secure Boot)"
}

secure_boot_on() {
  local v
  v=$(od -An -tu1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | awk '{ print $NF }' || true)
  [ "$v" = 1 ]
}

# With Secure Boot on only a shell signed with the enrolled db key starts
shell_can_start() {
  if secure_boot_on && ! sbverify --cert "$KEYS/db.pem" "$DIR/shellx64.efi" >/dev/null 2>&1; then
    echo "Secure Boot is on and the shell is not signed with this machine's db key: it would not start" >&2
    exit 1
  fi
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

# Secure Boot from the next boot on, behind a black BIOS screen: refuse
# unless the firmware holds this machine's keys and every boot file on the
# ESP is signed, or the next boot may find nothing it is allowed to start.
ready_for_secure_boot() {
  local status unsigned
  command -v sbctl >/dev/null || { echo "no sbctl: is host.secureboot on?" >&2; exit 1; }
  status="$(sbctl status --json)"
  grep -Eq '"setup_mode": *false' <<<"$status" \
    || { echo "the firmware is still in setup mode: enroll the keys first (scripts/secure-host.sh)" >&2; exit 1; }
  # CachyOS's EAC files carry CachyOS's own signature, also enrolled.
  # lanzaboote's kernels and initrds in EFI/nixos are unsigned: its signed
  # stub in EFI/Linux checks them by hash.
  unsigned="$(sbctl verify 2>&1 | grep '✗' | grep -v -e '/EFI/cachyos-eac/' -e '/EFI/blind-bios/' -e '/EFI/nixos/' || true)"
  [ -z "$unsigned" ] || { echo "not signed, these would not start with Secure Boot on:" >&2; echo "$unsigned" >&2; exit 1; }
  sbverify --cert "$KEYS/db.pem" "$DIR/shellx64.efi" >/dev/null 2>&1 \
    || { echo "the shell is not signed with this machine's db key: run dump again" >&2; exit 1; }
}

case "${1:-}" in
  dump)
    tools
    mkdir -p "$DIR"
    shell="$(nix build --no-link --print-out-paths nixpkgs#edk2-uefi-shell)/shell.efi"
    if [ -e "$KEYS/db.key" ]; then
      sbsign --key "$KEYS/db.key" --cert "$KEYS/db.pem" --output "$DIR/shellx64.efi" "$shell" 2>/dev/null
      echo "shell signed with this machine's db key"
    else
      install -m 0644 "$shell" "$DIR/shellx64.efi"
    fi
    shell_can_start
    rm -f "$DIR"/*.bin "$DIR"/*.log
    drop_firmware_entry
    for var in "${VARS[@]}"; do
      echo "dmpstore $var -guid ${GUIDS[$var]} -s ${FILES[$var]}-before.bin >>a run.log"
    done | write_nsh
    boot_shell_next
    echo "Reboot now. Back in NixOS: sudo blind-bios.sh edit, csm or secureboot"
    ;;
  edit | csm | secureboot)
    # variable|setting|offset|value|largest allowed
    case "$1" in
      edit) changes=("Setup|Above 4G decoding|$ABOVE_4G|0|1" "Setup|ReBAR|$REBAR|0|1") ;;
      csm) changes=("Setup|CSM|$CSM|1|1" "Setup|Boot Device Control|$BOOT_DEVICES|0|2" "Setup|Video OPROM policy|$VIDEO|2|2") ;;
      secureboot) changes=("Setup|CSM|$CSM|0|1" "SecureBootSetup|OS Type|$OS_TYPE|1|1") ;;
    esac
    tools
    shell_can_start
    for var in "${VARS[@]}"; do
      f=$DIR/${FILES[$var]}-before.bin
      [ -e "$f" ] || { echo "no copy of $var on the ESP: did the shell run? (sudo blind-bios.sh dump, reboot)" >&2; exit 1; }
      valid "$f" "$var"
    done
    [ "$1" != secureboot ] || ready_for_secure_boot
    mkdir -p "$BACKUP"
    for var in "${VARS[@]}"; do
      [ -e "$BACKUP/${FILES[$var]}-first.bin" ] || cp "$DIR/${FILES[$var]}-before.bin" "$BACKUP/${FILES[$var]}-first.bin"
    done
    echo "now:"
    show before
    differs=0
    for c in "${changes[@]}"; do
      IFS='|' read -r var name off val max <<<"$c"
      before=$DIR/${FILES[$var]}-before.bin
      [ "$(byte "$before" $(($(data_at "$before") + off)))" = "$val" ] || differs=1
    done
    [ "$differs" = 1 ] || { echo "already set: nothing to load" >&2; exit 1; }
    rm -f "$DIR"/*-after.bin "$DIR"/*-check.bin "$DIR/load.log"
    declare -A changed=()
    for c in "${changes[@]}"; do
      IFS='|' read -r var name off val max <<<"$c"
      before=$DIR/${FILES[$var]}-before.bin after=$DIR/${FILES[$var]}-after.bin
      d=$(data_at "$before")
      cur=$(byte "$before" $((d + off)))
      [ "$cur" -le "$max" ] || { echo "$name is $cur, more than $max: the layout is not what the script expects" >&2; exit 1; }
      [ "$cur" != "$val" ] || continue
      [ -e "$after" ] || cp "$before" "$after"
      changed[$var]=1
      printf %b "\\x$(printf %02x "$val")" | dd of="$after" bs=1 seek=$((d + off)) conv=notrunc status=none
    done
    for var in "${!changed[@]}"; do
      recrc "$DIR/${FILES[$var]}-after.bin"
      valid "$DIR/${FILES[$var]}-after.bin" "$var"
    done
    echo "to load:"
    show after
    echo "bytes that differ (offset, before, after):"
    for var in "${!changed[@]}"; do
      echo " $var"
      cmp -l "$DIR/${FILES[$var]}-before.bin" "$DIR/${FILES[$var]}-after.bin" || true
    done
    {
      for var in "${!changed[@]}"; do
        echo "dmpstore $var -guid ${GUIDS[$var]} -l ${FILES[$var]}-after.bin >>a load.log"
      done
      for var in "${!changed[@]}"; do
        echo "dmpstore $var -guid ${GUIDS[$var]} -s ${FILES[$var]}-check.bin >>a run.log"
      done
    } | write_nsh
    boot_shell_next
    echo "The settings as first dumped are in $BACKUP."
    echo "Reboot now. Back in NixOS: sudo blind-bios.sh check"
    ;;
  check)
    taken=1 any=0
    for var in "${VARS[@]}"; do
      after=$DIR/${FILES[$var]}-after.bin check=$DIR/${FILES[$var]}-check.bin
      [ -e "$after" ] || continue
      any=1
      [ -e "$check" ] || { echo "no copy of $var after the load: the shell did not run it" >&2; exit 1; }
      valid "$check" "$var"
      if cmp -s "$check" "$after"; then
        echo "$var: written and read back"
      else
        echo "$var: not taken as written, the BIOS may lock it"
        taken=0
      fi
    done
    [ "$any" = 1 ] || { echo "nothing to check: run edit, csm or secureboot first" >&2; exit 1; }
    echo "the BIOS holds now:"
    show check
    [ ! -e "$DIR/load.log" ] || { echo "the shell said:"; tr -d '\r' <"$DIR/load.log"; }
    if [ "$taken" = 1 ]; then
      echo "All of it applies from the next boot."
    else
      echo "Not all of it was taken: what the BIOS holds now is above."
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
    echo "shell, scripts and boot entry removed; $BACKUP stays"
    ;;
  *)
    sed -n '2,24p' "$0"
    exit 1
    ;;
esac
