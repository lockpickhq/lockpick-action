#!/usr/bin/env bash
# Scans the workspace, works out which findings count (new ones on a pull
# request, minus a baseline), writes the summary and the PR comment, and
# hands the gate result to the next step. The scanned code is never run:
# Lockpick only reads files.
set -euo pipefail

die() { echo "::error title=Lockpick::$*" >&2; exit 1; }

bin="${LP_BIN:?}"
path="${LP_PATH:-.}"
fail_on="${LP_FAIL_ON:-high}"
lang="${LP_LANG:-en}"
case "$fail_on" in critical|high|medium|low|info|none) ;; *) die "fail-on must be critical, high, medium, low, info or none" ;; esac
case "$lang" in en|pt) ;; *) die "lang must be en or pt" ;; esac
ws="${GITHUB_WORKSPACE:?}"
# The scanned folder must stay inside the workspace.
case "/$path/" in */../*) die "path must stay inside the workspace" ;; esac
case "$path" in /*|[A-Za-z]:*) die "path must be relative to the workspace" ;; esac
target="$ws/$path"
[ -d "$target" ] || die "path '$path' is not a folder"

out="${RUNNER_TEMP:?}/lockpick"
rm -rf "$out"
mkdir -p "$out"
report="$out/report.json"
sarif="$out/lockpick.sarif"

scan() { # folder, format flag, output file
  set +e
  "$bin" scan "$1" "$2" --fail-on none --lang "$lang" -o "$3"
  local code=$?
  set -e
  [ "$code" -eq 0 ] || die "lockpick scan failed (exit $code)"
}
scan "$target" --json "$report"
scan "$target" --sarif "$sarif"

# Fingerprints that do not count: the base commit's findings on a pull
# request, and the baseline's.
known="$out/known.txt"
: > "$known"
compared=""
if [ "$LP_EVENT" = pull_request ]; then
  if [ "${LP_NEW_ONLY:-true}" = true ] && [[ "${LP_BASE_SHA:-}" =~ ^[0-9a-f]{40,64}$ ]]; then
    base_dir="$out/base"
    mkdir -p "$base_dir"
    # The token goes through git's environment config, not the command line.
    if GIT_CONFIG_COUNT=1 \
       GIT_CONFIG_KEY_0=http.https://github.com/.extraheader \
       GIT_CONFIG_VALUE_0="AUTHORIZATION: basic $(printf 'x-access-token:%s' "${GH_TOKEN:-}" | base64 | tr -d '\n')" \
       git -C "$ws" -c core.fsmonitor=false fetch --quiet --no-tags --depth=1 origin "$LP_BASE_SHA" 2>/dev/null \
       && git -C "$ws" -c core.fsmonitor=false archive --format=tar "$LP_BASE_SHA" | tar -x -C "$base_dir"; then
      # A folder the pull request creates had no findings before it.
      if [ -d "$base_dir/$path" ]; then
        scan "$base_dir/$path" --json "$out/base.json"
        jq -r '.findings[].fingerprint' "$out/base.json" >> "$known"
      fi
      compared="${LP_BASE_SHA:0:12}"
    else
      echo "::warning title=Lockpick::could not read the base commit; every finding counts"
    fi
  fi
fi
if [ -n "${LP_BASELINE:-}" ]; then
  case "/$LP_BASELINE/" in */../*) die "baseline must stay inside the workspace" ;; esac
  [ -f "$ws/$LP_BASELINE" ] || die "baseline '$LP_BASELINE' not found"
  jq -r '.findings[].fingerprint' "$ws/$LP_BASELINE" >> "$known" || die "baseline is not a Lockpick JSON report"
fi

# Counted findings, worst first, with text made safe for Markdown: no HTML,
# no table breaks, no @mentions, no links.
jq --rawfile known "$known" --arg fail "$fail_on" '
  def rank: {"critical":4,"high":3,"medium":2,"low":1,"info":0}[.] // 0;
  def md: tostring | gsub("[\r\n]+"; " ") | gsub("<"; "&lt;") | gsub(">"; "&gt;")
    | gsub("\\|"; "\\|") | gsub("`"; "'"'"'") | gsub("\\["; "\\[") | gsub("\\]"; "\\]")
    | gsub("@"; "@​") | .[0:200];
  ($known | split("\n") | map(select(length > 0) | {(.): true}) | add // {}) as $k
  | [.findings[] | select($k[.fingerprint] | not)]
  | sort_by(-(.severity | rank), .rule_id, .file, .line)
  | map({rule_id, severity, title: (.title | md), file: (.file | md), line,
         blocks: ($fail != "none" and (.severity | rank) >= ($fail | rank))})
' "$report" > "$out/counted.json"

total="$(jq '.findings | length' "$report")"
counted="$(jq 'length' "$out/counted.json")"
blocking="$(jq '[.[] | select(.blocks)] | length' "$out/counted.json")"

table() { # max rows
  jq -r --argjson n "$1" '
    (.[0:$n][] | "| \(.severity) | `\(.rule_id)` | \(.title) | \(.file):\(.line) |"),
    (if length > $n then "\n…and \(length - $n) more (see the code scanning alerts)." else empty end)
  ' "$out/counted.json"
}

scope="all findings"
[ -n "$compared" ] && scope="new since $compared"
[ -n "${LP_BASELINE:-}" ] && scope="$scope, minus baseline"

body="$out/body.md"
{
  echo "<!-- lockpick-action -->"
  if [ "$counted" -eq 0 ]; then
    echo "### Lockpick: nothing to fix ($scope)"
    echo
    echo "$total finding(s) in total; none counts for this check."
  else
    echo "### Lockpick: $counted finding(s) ($scope), $blocking at or above \`$fail_on\`"
    echo
    echo "| Severity | Rule | Finding | Where |"
    echo "|---|---|---|---|"
    table 30
    echo
    echo "Run \`lockpick explain <rule>\` for how to fix each one, or \`lockpick fix --dry-run\` for a verified patch."
  fi
} > "$body"

if [ "${LP_SUMMARY:-true}" = true ] && [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  sed 1d "$body" >> "$GITHUB_STEP_SUMMARY"
fi

# One comment per pull request, kept up to date; none is created for a
# clean run. Forks get a read-only token: skip quietly.
if [ "${LP_COMMENT:-true}" = true ] && [ "$LP_EVENT" = pull_request ] && [[ "${LP_PR_NUMBER:-}" =~ ^[0-9]+$ ]]; then
  if [ "${LP_PR_REPO:-}" != "${GITHUB_REPOSITORY:-}" ]; then
    echo "Pull request from a fork: no comment (read-only token)."
  else
    api="repos/$GITHUB_REPOSITORY/issues"
    id="$(gh api --paginate "$api/$LP_PR_NUMBER/comments" \
      --jq '.[] | select(.user.type == "Bot" and (.body | startswith("<!-- lockpick-action -->"))) | .id' 2>/dev/null | head -n1 || true)"
    payload="$(jq -Rs '{body: .}' "$body")"
    if [ -n "$id" ]; then
      echo "$payload" | gh api -X PATCH "$api/comments/$id" --input - >/dev/null \
        || echo "::warning title=Lockpick::could not update the PR comment (needs pull-requests: write)"
    elif [ "$counted" -gt 0 ]; then
      echo "$payload" | gh api -X POST "$api/$LP_PR_NUMBER/comments" --input - >/dev/null \
        || echo "::warning title=Lockpick::could not comment on the PR (needs pull-requests: write)"
    fi
  fi
fi

{
  echo "findings=$total"
  echo "new-findings=$counted"
  echo "blocking=$blocking"
  echo "report=$report"
  echo "sarif-file=$sarif"
} >> "$GITHUB_OUTPUT"
echo "Lockpick: $total finding(s), $counted counted ($scope), $blocking at or above $fail_on."
