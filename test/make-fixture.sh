#!/usr/bin/env bash
# make-fixture.sh <safe example app> <out>
#
# A git repository with two commits:
#   base  a clean app plus one secret that was already there;
#   head  base plus one new secret.
# `lockpick ci --diff base` on head must report the new secret, and only it.
# The keys are random and made here, so no key-shaped string is committed to
# this repository (secret scanning would rightly flag it).
set -euo pipefail
src="$1" out="$2"
key() { printf 'sk_live_51%s' "$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 40)"; }

cp -R "$src" "$out"
cd "$out"
git init -q -b main
git config core.autocrlf false
git config user.name fixture
git config user.email fixture@example.invalid
printf 'export const legacyKey = "%s";\n' "$(key)" >lib/legacy.ts
git add -A
git commit -q -m base
git tag base
printf 'export const stripeKey = "%s";\n' "$(key)" >lib/payments.ts
git add -A
git commit -q -m "add one secret"
