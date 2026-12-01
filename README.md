# Lockpick GitHub Action

Finds the security holes AI-built apps ship with (leaked keys, Supabase
tables without RLS, open Firebase rules, unverified Stripe webhooks,
vulnerable packages) on every push and pull request.

- **Verified binary.** The action downloads the Lockpick release you pin and
  runs it only if the Sigstore signature of `SHA256SUMS` was made by
  [lockpickhq/lockpick](https://github.com/lockpickhq/lockpick)'s release
  workflow **for that exact version tag**, and the archive matches that
  signed checksum. A changed byte stops the job before the binary runs.
- **Only what the PR adds.** On a pull request it scans the base commit too
  and counts only new findings (by stable fingerprint), so 20 old findings
  do not fail a PR that adds none.
- **Where you look.** SARIF in code scanning, one PR comment kept up to date
  (never one per push), and a job summary.
- **Reads, never runs.** Lockpick only reads files: no `npm install`, no
  build, no code from the PR runs.

## Usage

```yaml
# .github/workflows/lockpick.yml
name: lockpick
on:
  pull_request:
  push:
    branches: [main]

permissions: {}

jobs:
  lockpick:
    runs-on: ubuntu-latest
    permissions:
      contents: read          # check out the code
      security-events: write  # SARIF upload (code scanning)
      pull-requests: write    # the PR comment
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: lockpickhq/lockpick-action@<commit-sha> # v1
        with:
          fail-on: high
```

Pin the action by commit SHA (the tag goes in the comment), as above: a tag
can be moved, a SHA cannot. Renovate and Dependabot keep the SHA current.

Use `on: pull_request`, **never `pull_request_target`**: the action does not
need secrets, and `pull_request_target` would hand a write token to a job
that reads a fork's code. On forks the token is read-only, so the comment is
skipped and the summary and SARIF still work.

## Inputs

| Input | Default | |
|---|---|---|
| `version` | tested release | Exact Lockpick version to run, like `0.1.2` |
| `path` | `.` | Folder to scan, relative to the workspace |
| `fail-on` | `high` | `critical`, `high`, `medium`, `low`, `info` or `none` |
| `new-only` | `true` | On PRs, count only findings the PR adds |
| `baseline` | | Path to a Lockpick JSON report whose findings never count |
| `sarif` | `true` | Upload SARIF to code scanning |
| `comment` | `true` | Keep one PR comment with the new findings |
| `summary` | `true` | Write the job summary |
| `lang` | `en` | `en` or `pt` |

## Outputs

`findings` (total), `new-findings` (counted), `blocking` (counted at or above
`fail-on`), `report` (JSON report path), `sarif-file`.

## Baseline

To adopt Lockpick on a project with known findings, save a report once and
commit it:

```sh
lockpick scan . --json -o .lockpick/baseline.json --fail-on none
```

```yaml
      - uses: lockpickhq/lockpick-action@<commit-sha> # v1
        with:
          baseline: .lockpick/baseline.json
```

## Coming next

- `lockpick ci` (stable exit codes, `--baseline <ref>`) replaces the scripted
  diff once released.
- The "Verified by Lockpick" attestation: a signed, expiring record of a
  clean check, emitted from this action.

## License

MIT. Lockpick itself is AGPL-3.0; this action only downloads and runs the
released binary.
