#!/usr/bin/env bash
# Moves every app in diy-packages/nvfetcher.toml to its newest upstream
# release and rewrites diy-packages/_sources, one app at a time, so one that
# fails stays where it was and the rest still move. Then gives pangolin-cli
# the Go dependency hash nvfetcher cannot compute. Prints "<name>: <old> ->
# <new>" for each one that moved and exits 1 if any did not. Names given as
# arguments limit it to those apps.
set -euo pipefail

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
DIR="$REPO_ROOT/diy-packages"
SOURCES="$DIR/_sources"
PIN="$DIR/pangolin-cli.json"

work="$(mktemp -d)"
old_pin="$(cat "$PIN")"
pin_written=0
# shellcheck disable=SC2329  # run by the EXIT trap
cleanup() {
  if [ "$pin_written" -eq 1 ]; then printf '%s\n' "$old_pin" >"$PIN"; fi
  rm -rf "$work"
}
trap cleanup EXIT

# nvchecker asks the GitHub API, which rate-limits anonymous callers hard
nvfetcher_args=(-c nvfetcher.toml -o _sources)
token="$(github_token)"
if [ -n "$token" ]; then
  (
    umask 077
    printf '[keys]\ngithub = "%s"\n' "$token" >"$work/keys.toml"
  )
  nvfetcher_args+=(-k "$work/keys.toml")
fi

if [ "$#" -gt 0 ]; then
  apps=("$@")
else
  mapfile -t apps < <(grep -oP '^\[\K[^]]+(?=\]$)' "$DIR/nvfetcher.toml")
fi

nvfetcher="$(nix_cmd build --no-link --print-out-paths --inputs-from "$REPO_ROOT" nixpkgs#nvfetcher)/bin/nvfetcher"
rc=0
for app in "${apps[@]}"; do
  rm -rf "$work/before"
  [ -d "$SOURCES" ] && cp -r "$SOURCES" "$work/before"
  : >"$work/changes"
  if ! (cd "$DIR" && "$nvfetcher" "${nvfetcher_args[@]}" -f "^${app}\$" -l "$work/changes" >"$work/log" 2>&1); then
    echo "$app: nvfetcher failed, left where it was" >&2
    tail -20 "$work/log" >&2
  # Versions end up in URLs and Nix strings; anything but a plain version (or
  # an encoded +, as Epic's build paths have it) is refused
  elif ! jq -e --arg app "$app" '.[$app].version | test("^[A-Za-z0-9]([A-Za-z0-9._+-]|%2B)*$")' "$SOURCES/generated.json" >/dev/null; then
    echo "$app: '$(jq -r --arg app "$app" '.[$app].version' "$SOURCES/generated.json")' is not a plain version, left where it was" >&2
  else
    # pangolin-cli's line is printed below, once its build pin has moved
    sed 's/ → / -> /' "$work/changes" | grep -v '^pangolin-cli: ' || true
    continue
  fi
  rc=1
  rm -rf "$SOURCES"
  if [ -d "$work/before" ]; then cp -r "$work/before" "$SOURCES"; fi
done

# pangolin-cli builds from pangolin-cli.json, which only takes nvfetcher's
# version once the Go dependency hash for it is known: it is read off a build
# made to fail on purpose. Until then the old version keeps building.
read -r version hash < <(jq -r '."pangolin-cli" | "\(.version) \(.src.sha256)"' "$SOURCES/generated.json")
current="$(jq -r .version "$PIN")"
[ "$version" = "$current" ] && exit "$rc"

write_pin() {
  jq -n --arg v "$1" --arg h "$2" --arg vh "$3" '{version: $v, hash: $h, vendorHash: $vh}' >"$PIN"
}
host="$(nix_cmd eval --raw --no-write-lock-file "$REPO_ROOT#nixosConfigurations" --apply 'ns: builtins.head (builtins.attrNames ns)')"
pin_written=1
write_pin "$version" "$hash" "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
log="$(nix_cmd build --no-link --no-write-lock-file "$REPO_ROOT#nixosConfigurations.$host.pkgs.pangolin-cli.goModules" 2>&1 || true)"
vendor="$(printf '%s\n' "$log" | grep -oP 'got:\s+\Ksha256-[A-Za-z0-9+/]+=*' | head -1 || true)"
if [ -z "$vendor" ]; then
  echo "pangolin-cli: no Go dependency hash for $version in the build output, $current stays" >&2
  printf '%s\n' "$log" | tail -20 >&2
  exit 1
fi
write_pin "$version" "$hash" "$vendor"
pin_written=0
echo "pangolin-cli: $current -> $version"
exit "$rc"
