#!/usr/bin/env bash
# minisign-verify.sh <public key> <file> <signature>
#
# Verifies a minisign signature with minisign 0.12, downloaded from its
# author's release and checked against the SHA-256 pinned below (each
# archive's own minisign signature was checked against the author's key,
# RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3, when it was
# pinned). A minisign already on the runner is never used.
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"

[ $# -eq 3 ] || die "usage: minisign-verify.sh <public key> <file> <signature>"
key="$1" file="$2" sig="$3"

URL="https://github.com/jedisct1/minisign/releases/download/0.12"
case "${RUNNER_OS:-}/${RUNNER_ARCH:-}" in
  Linux/X64) pkg=minisign-0.12-linux.tar.gz member=minisign-linux/x86_64/minisign
    sum=9a599b48ba6eb7b1e80f12f36b94ceca7c00b7a5173c95c3efc88d9822957e73 ;;
  Linux/ARM64) pkg=minisign-0.12-linux.tar.gz member=minisign-linux/aarch64/minisign
    sum=9a599b48ba6eb7b1e80f12f36b94ceca7c00b7a5173c95c3efc88d9822957e73 ;;
  macOS/*) pkg=minisign-0.12-macos.zip member=minisign
    sum=89000b19535765f9cffc65a65d64a820f433ef6db8020667f7570e06bf6aac63 ;;
  Windows/X64) pkg=minisign-0.12-win64.zip member=minisign-win64/x86_64/minisign.exe
    sum=37b600344e20c19314b2e82813db2bfdcc408b77b876f7727889dbd46d539479 ;;
  Windows/ARM64) pkg=minisign-0.12-win64.zip member=minisign-win64/aarch64/minisign.exe
    sum=37b600344e20c19314b2e82813db2bfdcc408b77b876f7727889dbd46d539479 ;;
  *) die "no minisign build for this runner (${RUNNER_OS:-?} ${RUNNER_ARCH:-?})" ;;
esac

tmp="$(mktemp -d "${RUNNER_TEMP:-/tmp}/minisign.XXXXXXXX")"
code="$(fetch "$URL/$pkg" "$tmp/$pkg")" || die "could not download minisign"
[ "$code" = 200 ] || die "downloading minisign: HTTP $code"
[ "$(sha256 "$tmp/$pkg")" = "$sum" ] || die "minisign download does not match its pinned SHA-256"
case "$pkg" in
  *.tar.gz) tar -xzf "$tmp/$pkg" -C "$tmp" "$member" 2>/dev/null ;;
  *.zip) unzip -q -o "$tmp/$pkg" "$member" -d "$tmp" ;;
esac
bin="$tmp/$member"
chmod +x "$bin"

"$bin" -V -q -P "$key" -m "$file" -x "$sig" || die "minisign signature of $(basename "$file") does not verify"
