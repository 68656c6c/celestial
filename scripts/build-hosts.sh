#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHES="$REPO_ROOT/caches.json"
CACHE_NAME="${ATTIC_CACHE:-$(jq -er .attic.cache "$CACHES")}"
DO_PUSH="${PUSH:-1}"
FULL="${FULL:-0}"
# caches.json has the cachix URL, a push takes the name: https://<name>.cachix.org
CACHIX_NAME="${CACHIX_CACHE:-$(jq -er '.cachix.url | ltrimstr("https://") | split(".")[0]' "$CACHES")}"
CACHIX_URL="https://$CACHIX_NAME.cachix.org"
# cachix is 5 GB: only what takes long to build goes there, not whole hosts
CACHIX_PACKAGES="${CACHIX_PACKAGES:-nlohmann_json millennium stremio lzbt-systemd}"
HAVE_ATTIC="${ATTIC_UP:-true}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

HAVE_CACHIX=0
if [ -n "${CACHIX_AUTH_TOKEN:-}" ] || [ -s "$CONFIG_HOME/cachix/cachix.dhall" ]; then
  HAVE_CACHIX=1
fi

usage() {
  cat >&2 <<EOF
Usage: $0 [host...]

Builds what each host needs that no cache has, leaving out the glue every
host builds for itself (units, etc, system-path), and pushes it to the attic
cache. With no arguments, does every host.

Environment:
  CACHIX_AUTH_TOKEN  when set, or after \`cachix authtoken\`, the packages named in
                   CACHIX_PACKAGES also go to the public cachix cache
  CACHIX_PACKAGES  package names for cachix    (default: $CACHIX_PACKAGES)
  CACHIX_CACHE     cachix cache name           (default: from caches.json)
  ATTIC_CACHE      cache name for attic push   (default: from caches.json)
  ATTIC_UP         set to false when attic is out of reach: packages are still built,
                   the CACHIX_PACKAGES among them go to cachix, and the run fails at the end (default: true)
  PUSH             set to 0 to build without pushing anything  (default: 1)
  FULL             set to 1 to also build each host's whole system, glue included,
                   to prove it assembles. The glue is not pushed  (default: 0)
EOF
  exit 1
}

[ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] && usage

warn() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    echo "::warning::$*"
  else
    echo "    $*" >&2
  fi
}

has_narinfo() {
  local url="$1" hash="${2#/nix/store/}"
  hash="${hash%%-*}"
  local code
  code="$(
    curl -sS --retry 3 --retry-all-errors --connect-timeout 10 -m 30 \
      -o /dev/null -w '%{http_code}' "$url/$hash.narinfo"
  )" || return 1
  [ "$code" = "200" ]
}

# What the built paths refer to goes first, they go last. attic uploads in no
# particular order: pushed in one go, a push that dies halfway can leave a
# package there without its references, and a host would take it.
push_attic() {
  local closure deps
  closure="$(nix-store -qR "$@")" || return 1
  deps="$(grep -vxF -f <(printf '%s\n' "$@") <<<"$closure")" || [ $? = 1 ] || return 1
  if [ -n "$deps" ]; then
    attic push --stdin --no-closure "$CACHE_NAME" <<<"$deps" || return 1
  fi
  attic push --no-closure "$CACHE_NAME" "$@"
}

# The named packages among the built paths' closure that cachix lacks.
# cachix leaves out what cache.nixos.org has, so their dependencies cost
# nothing there.
push_cachix() {
  local path
  local -a missing=()
  while IFS= read -r path; do
    has_narinfo "$CACHIX_URL" "$path" || missing+=("$path")
  done < <(nix-store -qR "$@" | grep -E "^/nix/store/[a-z0-9]+-(${CACHIX_PACKAGES// /|})" || true)
  [ "${#missing[@]}" -gt 0 ] || return 0
  printf '    %s\n' "${missing[@]}"
  nix run --inputs-from "$REPO_ROOT" nixpkgs#cachix -- push "$CACHIX_NAME" "${missing[@]}"
}

# The safety net: the system as a host would assemble it. Fetches the whole
# closure, so only on request.
assemble() {
  echo "==> $1: assembling the system"
  if ! nix build --no-link "${caches[@]}" "$2^*"; then
    echo "    system failed to assemble" >&2
    phase "$1" "assemble (failed)"
    return 1
  fi
  phase "$1" assemble
}

hosts=("$@")
if [ "${#hosts[@]}" -eq 0 ]; then
  all_hosts="$(
    nix eval --raw --no-write-lock-file "$REPO_ROOT#nixosConfigurations" \
      --apply 'ns: builtins.concatStringsSep " " (builtins.attrNames ns)'
  )"
  read -r -a hosts <<<"$all_hosts"
fi

# One line per phase in the log and on the run page: where the time goes
phase() {
  echo "    $2 took ${SECONDS}s"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    echo "| $1 | $2 | $SECONDS |" >>"$GITHUB_STEP_SUMMARY"
  fi
  SECONDS=0
}
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '| host | phase | seconds |\n| --- | --- | --- |\n' >>"$GITHUB_STEP_SUMMARY"
fi

if [ "$DO_PUSH" = 1 ] && [ "$HAVE_ATTIC" != true ] && [ "$HAVE_CACHIX" = 0 ]; then
  echo "attic is out of reach and there is no cachix token: nowhere to push, nothing built" >&2
  exit 1
fi
if [ "$DO_PUSH" = 1 ] && [ "$HAVE_CACHIX" = 0 ]; then
  warn "no cachix token, nothing goes to $CACHIX_URL"
fi

built=()
skipped=()
failed=()
not_on_attic=()
not_on_cachix=()

for host in "${hosts[@]}"; do
  attr="$REPO_ROOT#nixosConfigurations.$host.config.system.build.toplevel"

  echo "==> $host: evaluating"
  SECONDS=0
  # As an installable, not `nix eval --apply`: on a clean tree the eval
  # cache answers a second run of the same commit at once.
  if ! drv="$(nix path-info --derivation --no-write-lock-file "$attr")"; then
    echo "    evaluation failed" >&2
    failed+=("$host")
    continue
  fi
  # The host's own caches (nyx only where it is used); attic is set up by
  # the caller, it needs the tailnet first
  host_caches="$(
    nix eval --json --no-write-lock-file "$REPO_ROOT#nixosConfigurations.$host.config.nix.settings.substituters" |
      jq -r --arg attic "$(jq -er .attic.server "$CACHES")" '[.[] | select(startswith($attic) | not)] | join(" ")'
  )" || host_caches=""
  caches=(--option extra-substituters "$host_caches")
  phase "$host" evaluate

  # What no cache has, and of that only the real builds. The glue (units,
  # etc, system-path) is preferLocalBuild and allowSubstitutes = false:
  # every host builds its own on upgrade, and building it here would pull in
  # the whole closure.
  if ! dry="$(nix build --dry-run "${caches[@]}" "$drv^*" 2>&1)"; then
    echo "$dry" >&2
    echo "    dry run failed" >&2
    failed+=("$host")
    continue
  fi
  mapfile -t missing < <(sed -n 's|^  \(/nix/store/.*\.drv\)$|\1|p' <<<"$dry")
  targets=()
  if [ "${#missing[@]}" -gt 0 ]; then
    mapfile -t targets < <(nix derivation show "${missing[@]}" | jq -r -f "$REPO_ROOT/scripts/real-builds.jq")
  fi
  echo "    ${#missing[@]} derivations missing, ${#targets[@]} of them real builds"
  phase "$host" "dry run"
  if [ "${#targets[@]}" -eq 0 ]; then
    if [ "$FULL" = 1 ] && ! assemble "$host" "$drv"; then
      failed+=("$host")
      continue
    fi
    skipped+=("$host")
    continue
  fi
  printf '      %s\n' "${targets[@]}"

  echo "==> $host: building"
  # by derivation: the flake is not evaluated a second time
  if ! nix build --no-link --print-build-logs "${caches[@]}" "${targets[@]/%/^*}"; then
    echo "    build failed" >&2
    phase "$host" "build (failed)"
    failed+=("$host")
    continue
  fi
  phase "$host" build
  mapfile -t outs < <(nix-store --query --outputs "${targets[@]}")

  if [ "$DO_PUSH" = 1 ]; then
    attic_ok=1
    if [ "$HAVE_ATTIC" = true ]; then
      echo "==> $host: pushing"
      if ! push_attic "${outs[@]}"; then
        echo "    push failed" >&2
        attic_ok=0
      fi
      phase "$host" "attic push"
    else
      attic_ok=0
    fi
    # The slow builds also go to cachix, which answers without the lab
    # network. Not fatal, attic is the real one.
    if [ "$HAVE_CACHIX" = 1 ]; then
      echo "==> $host: slow packages to cachix"
      if ! push_cachix "${outs[@]}"; then
        not_on_cachix+=("$host")
      fi
      phase "$host" "cachix push"
    fi
    if [ "$attic_ok" = 0 ]; then
      not_on_attic+=("$host")
      continue
    fi
  fi

  if [ "$FULL" = 1 ] && ! assemble "$host" "$drv"; then
    failed+=("$host")
    continue
  fi
  built+=("$host")
done

echo
echo "==> summary"
[ "${#built[@]}" -gt 0 ] && echo "    built:   ${built[*]}"
[ "${#skipped[@]}" -gt 0 ] && echo "    skipped: ${skipped[*]}"
[ "${#failed[@]}" -gt 0 ] && echo "    failed:  ${failed[*]}"
[ "${#not_on_attic[@]}" -gt 0 ] && echo "    not on attic: ${not_on_attic[*]}"
[ "${#not_on_cachix[@]}" -gt 0 ] && warn "not on cachix: ${not_on_cachix[*]}"

[ "${#failed[@]}" -eq 0 ] && { [ "$DO_PUSH" != 1 ] || [ "${#not_on_attic[@]}" -eq 0 ]; }
