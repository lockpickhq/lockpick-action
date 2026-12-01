#!/usr/bin/env bash
# Downloads one Lockpick release and installs it only if
#   1. the Sigstore signature of SHA256SUMS was made by lockpickhq/lockpick's
#      release workflow, for exactly this version's tag, and
#   2. the archive's SHA-256 is the one in that signed SHA256SUMS.
# Anything else stops the job before a single byte of the binary runs.
set -euo pipefail

die() { echo "::error title=Lockpick install::$*" >&2; exit 1; }

version="${LP_VERSION:-}"
repo="${LP_RELEASES_REPO:-lockpickhq/lockpick-releases}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] \
  || die "version must be an exact release like 0.1.2, got '$version'"
[[ "$repo" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] \
  || die "releases-repo must look like owner/name, got '$repo'"

case "${RUNNER_OS:-}/${RUNNER_ARCH:-}" in
  Linux/X64) target=x86_64-unknown-linux-musl ext=tar.gz ;;
  Linux/ARM64) target=aarch64-unknown-linux-musl ext=tar.gz ;;
  macOS/X64) target=x86_64-apple-darwin ext=tar.gz ;;
  macOS/ARM64) target=aarch64-apple-darwin ext=tar.gz ;;
  Windows/X64) target=x86_64-pc-windows-msvc ext=zip ;;
  Windows/ARM64) target=aarch64-pc-windows-msvc ext=zip ;;
  *) die "no Lockpick build for ${RUNNER_OS:-?}/${RUNNER_ARCH:-?}" ;;
esac
asset="lockpick-$target.$ext"
base="https://github.com/$repo/releases/download/v$version"
dir="${RUNNER_TEMP:?}/lockpick-$version"
rm -rf "$dir"
mkdir -p "$dir/bin"

fetch() {
  # LP_ASSET_DIR: take the release files from a folder (an air-gapped
  # mirror, or the tamper tests). They are verified exactly the same way.
  if [ -n "${LP_ASSET_DIR:-}" ]; then
    cp "$LP_ASSET_DIR/$1" "$dir/$1" || die "$1 not found in $LP_ASSET_DIR"
    return
  fi
  curl --proto '=https' --proto-redir '=https' --tlsv1.2 -fsSL \
    --retry 3 --retry-delay 2 -o "$dir/$1" "$base/$1" \
    || die "could not download $base/$1"
}
fetch "$asset"
fetch SHA256SUMS
fetch SHA256SUMS.sigstore.json

identity="https://github.com/lockpickhq/lockpick/.github/workflows/release.yml@refs/tags/v$version"
cosign verify-blob \
  --bundle "$dir/SHA256SUMS.sigstore.json" \
  --certificate-identity "$identity" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  "$dir/SHA256SUMS" >/dev/null 2>"$dir/cosign.log" \
  || { cat "$dir/cosign.log" >&2; die "the signature of SHA256SUMS is not from Lockpick's release workflow for v$version"; }

expected="$(awk -v f="$asset" '$2 == f || $2 == "*" f { print $1; exit }' "$dir/SHA256SUMS")"
[ -n "$expected" ] || die "SHA256SUMS has no entry for $asset"
# Hash from stdin: with a file name, sha256sum on Windows escapes the
# backslashes in the path and prefixes the hash with "\".
if command -v sha256sum >/dev/null 2>&1; then
  actual="$(sha256sum < "$dir/$asset" | awk '{print $1}')"
else
  actual="$(shasum -a 256 < "$dir/$asset" | awk '{print $1}')"
fi
[ "$expected" = "$actual" ] || die "checksum mismatch for $asset (expected $expected, got $actual)"

if [ "$ext" = zip ]; then
  if command -v unzip >/dev/null 2>&1; then
    unzip -q -o "$dir/$asset" -d "$dir/bin"
  else
    7z x -y -o"$dir/bin" "$dir/$asset" >/dev/null
  fi
  bin="$dir/bin/lockpick.exe"
else
  tar -xzf "$dir/$asset" -C "$dir/bin"
  bin="$dir/bin/lockpick"
fi
[ -f "$bin" ] || die "the archive has no lockpick binary"
chmod +x "$bin" 2>/dev/null || true

echo "Lockpick $version verified: signed by lockpickhq/lockpick release.yml@v$version, sha256 $actual"
echo "bin=$bin" >> "$GITHUB_OUTPUT"
