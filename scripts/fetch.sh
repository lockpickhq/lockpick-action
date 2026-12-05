#!/usr/bin/env bash
# Downloads one lockpick release for this runner: the archive, SHA256SUMS and
# whatever signatures of SHA256SUMS the release has. Trusts none of it:
# verify.sh checks everything before anything runs.
#
# In:  LP_VERSION (input `version`)
# Out: dir, version, archive, sigstore, minisig (step outputs)
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"

# Releases are published only here (see release.yml in lockpickhq/lockpick).
# Not an input: the signature checks pin this source anyway, and there is no
# reason to let a workflow point the action somewhere else.
RELEASES="https://github.com/lockpickhq/lockpick-releases/releases/download"

version="${LP_VERSION#v}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] ||
  die "input version is not a version number such as 0.2.0"

case "${RUNNER_OS:-}/${RUNNER_ARCH:-}" in
  Linux/X64) archive=lockpick-x86_64-unknown-linux-musl.tar.gz ;;
  Linux/ARM64) archive=lockpick-aarch64-unknown-linux-musl.tar.gz ;;
  macOS/X64) archive=lockpick-x86_64-apple-darwin.tar.gz ;;
  macOS/ARM64) archive=lockpick-aarch64-apple-darwin.tar.gz ;;
  Windows/X64) archive=lockpick-x86_64-pc-windows-msvc.zip ;;
  Windows/ARM64) archive=lockpick-aarch64-pc-windows-msvc.zip ;;
  *) die "no lockpick build for this runner (${RUNNER_OS:-?} ${RUNNER_ARCH:-?})" ;;
esac

dir="$(mktemp -d "${RUNNER_TEMP:-/tmp}/lockpick.XXXXXXXX")"

# get <file>: 0 downloaded, 1 not in the release; anything else stops.
get() {
  local code
  code="$(fetch "$RELEASES/v$version/$1" "$dir/$1")" || die "could not download $1 of lockpick v$version"
  case "$code" in
    200) return 0 ;;
    404) rm -f "$dir/$1"; return 1 ;;
    *) rm -f "$dir/$1"; die "downloading $1 of lockpick v$version: HTTP $code" ;;
  esac
}

get SHA256SUMS || die "lockpick v$version is not published (no SHA256SUMS)"
get "$archive" || die "lockpick v$version has no $archive"
sigstore=false minisig=false
get SHA256SUMS.sigstore.json && sigstore=true
get SHA256SUMS.minisig && minisig=true
echo "Downloaded lockpick v$version ($archive); signatures: sigstore=$sigstore minisign=$minisig"

{
  echo "dir=$dir"
  echo "version=$version"
  echo "archive=$archive"
  echo "sigstore=$sigstore"
  echo "minisig=$minisig"
} >>"$GITHUB_OUTPUT"
