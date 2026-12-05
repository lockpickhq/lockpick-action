#!/usr/bin/env bash
# Runs `lockpick ci` with the action's inputs. Never fails the step itself:
# it records lockpick's exit code so the SARIF upload still runs, and the
# action's last step fails the job with that code.
#
# In:  LP_BIN (verified binary), LP_PATH, LP_BASELINE, LP_DIFF, LP_FAIL_ON,
#      LP_SARIF, LP_COMMENT, LP_LANG; GITHUB_TOKEN only when commenting.
# Out: exit-code, sarif (step outputs)
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"

[ -n "${LP_BIN:-}" ] || die "no verified lockpick binary"
sarif_on="${LP_SARIF:-true}" comment_on="${LP_COMMENT:-true}"
boolean sarif "$sarif_on"
boolean comment "$comment_on"

args=(ci)
if [ -n "${LP_BASELINE:-}" ] && [ -n "${LP_DIFF:-}" ]; then
  die "set baseline or diff, not both"
fi
[ -n "${LP_BASELINE:-}" ] && args+=(--baseline "$LP_BASELINE")
[ -n "${LP_DIFF:-}" ] && args+=(--diff "$LP_DIFF")
case "${LP_FAIL_ON:-}" in
  "") ;; # lockpick.toml, else high
  critical | high | medium | low | info | none) args+=(--fail-on "$LP_FAIL_ON") ;;
  *) die "input fail-on must be one of critical, high, medium, low, info, none" ;;
esac
case "${LP_LANG:-}" in
  "") ;;
  en | pt) args+=(--lang "$LP_LANG") ;;
  *) die "input lang must be en or pt" ;;
esac

sarif=""
if [ "$sarif_on" = true ]; then
  out="$(mktemp -d "${RUNNER_TEMP:-/tmp}/lockpick-out.XXXXXXXX")"
  sarif="$out/lockpick.sarif"
  args+=(--sarif "$sarif")
fi

# The token reaches lockpick only to comment on a `pull_request` run.
# `pull_request_target` runs with a write token in the base repository and is
# the wrong trigger for scanning a pull request's code: no comment there.
if [ "$comment_on" = true ] && [ "${GITHUB_EVENT_NAME:-}" = pull_request ]; then
  args+=(--comment)
else
  if [ "$comment_on" = true ] && [ "${GITHUB_EVENT_NAME:-}" = pull_request_target ]; then
    echo "::warning title=lockpick::no comment on pull_request_target; run this action on pull_request"
  fi
  unset GITHUB_TOKEN
fi

# `--` so a path that starts with a dash is still a path.
set +e
"$LP_BIN" "${args[@]}" -- "${LP_PATH:-.}"
code=$?
set -e

case "$code" in
  0) ;;
  1) echo "::error title=lockpick::new findings at or above fail-on (see the job summary)" ;;
  *) echo "::error title=lockpick::lockpick ci stopped with an error (exit $code)" ;;
esac
echo "exit-code=$code" >>"$GITHUB_OUTPUT"
if [ -n "$sarif" ] && [ -f "$sarif" ]; then
  echo "sarif=$(native_path "$sarif")" >>"$GITHUB_OUTPUT"
fi
