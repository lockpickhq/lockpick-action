#!/usr/bin/env bash
# Verifies what fetch.sh downloaded, and fails closed:
#   1. every signature of SHA256SUMS the release has must verify, and there
#      must be at least one:
#        - Sigstore (cosign): signed by lockpickhq/lockpick's release workflow
#          for exactly this tag;
#        - minisign: by the official release key (the one built into the CLI,
#          crates/cli/src/update.rs in lockpickhq/lockpick);
#   2. the archive must match its line in SHA256SUMS;
#   3. the binary must report this version and have `lockpick ci`.
#
# In:  LP_DIR, LP_VERSION, LP_ARCHIVE (fetch.sh outputs)
# Out: bin (step output): path of the verified lockpick binary
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$here/lib.sh"

# The official minisign release key of lockpick.
MINISIGN_KEY="RWTS5HlR6ektwBx9vvR4GweEQz/idn22NTeJliehDGUr1mNCSKc9pygS"
# The identity that signs releases with Sigstore: release.yml on the tag.
SIGNER="https://github.com/lockpickhq/lockpick/.github/workflows/release.yml@refs/tags/v$LP_VERSION"
ISSUER="https://token.actions.githubusercontent.com"

cd "$LP_DIR"
signed=0
if [ -f SHA256SUMS.sigstore.json ]; then
  command -v cosign >/dev/null 2>&1 || die "cosign is not installed"
  cosign verify-blob --bundle SHA256SUMS.sigstore.json \
    --certificate-identity "$SIGNER" --certificate-oidc-issuer "$ISSUER" \
    SHA256SUMS ||
    die "the Sigstore signature of SHA256SUMS does not verify for $SIGNER"
  echo "ok: SHA256SUMS signed by $SIGNER (Sigstore)"
  signed=1
fi
if [ -f SHA256SUMS.minisig ]; then
  bash "$here/minisign-verify.sh" "$MINISIGN_KEY" SHA256SUMS SHA256SUMS.minisig
  echo "ok: SHA256SUMS signed by the lockpick release key (minisign)"
  signed=1
fi
[ "$signed" = 1 ] || die "lockpick v$LP_VERSION has no signature of SHA256SUMS; refusing to run it"

# Exactly one line must name the archive (sha256sum writes "<hash>  <name>"
# or, in binary mode, "<hash> *<name>").
lines="$(awk -v f="$LP_ARCHIVE" '$2 == f || $2 == "*" f' SHA256SUMS)"
if [ -z "$lines" ] || [ "$(printf '%s\n' "$lines" | wc -l)" -ne 1 ]; then
  die "SHA256SUMS does not have exactly one entry for $LP_ARCHIVE"
fi
expected="${lines%% *}"
[[ "$expected" =~ ^[0-9a-f]{64}$ ]] || die "SHA256SUMS entry for $LP_ARCHIVE is not a SHA-256"
actual="$(sha256 "$LP_ARCHIVE")"
[ "$actual" = "$expected" ] || die "$LP_ARCHIVE does not match SHA256SUMS (expected $expected, got $actual)"
echo "ok: $LP_ARCHIVE matches SHA256SUMS ($actual)"

mkdir bin
case "$LP_ARCHIVE" in
  *.zip) unzip -q "$LP_ARCHIVE" lockpick.exe -d bin; exe=bin/lockpick.exe ;;
  *) tar -xzf "$LP_ARCHIVE" -C bin lockpick; exe=bin/lockpick ;;
esac
chmod +x "$exe"
exe="$LP_DIR/$exe"

got="$("$exe" --version 2>/dev/null | tr -d '\r')" || die "the lockpick binary does not run on this runner"
[ "$got" = "lockpick $LP_VERSION" ] || die "the binary says it is '$got', expected lockpick $LP_VERSION"
"$exe" ci --help >/dev/null 2>&1 ||
  die "lockpick $LP_VERSION has no 'lockpick ci'; this action needs 0.2.0 or later (input version)"

echo "bin=$(native_path "$exe")" >>"$GITHUB_OUTPUT"
