# lockpick-action

The official GitHub Action for [Lockpick](https://github.com/lockpickhq/lockpick),
the security scanner for AI-built apps. On every push and pull request it:

- downloads the lockpick release you pinned and runs it **only if** it
  verifies (see [Verification](#verification));
- runs `lockpick ci`: on a pull request, only the findings **new** in that
  pull request count;
- uploads SARIF to code scanning;
- writes a job summary and, on a pull request, one comment kept up to date;
- fails the job on new findings at or above `fail-on`.

Your code never leaves the runner: lockpick scans locally and sends nothing
anywhere. The only network calls are the release download and, if enabled,
the SARIF upload and the pull request comment, both to GitHub.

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
      security-events: write  # SARIF upload (sarif: true)
      pull-requests: write    # PR comment (comment: true)
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
          fetch-depth: 0 # the pull request's target branch, to compare with
      - uses: lockpickhq/lockpick-action@b4e40507737dad98c8e659aad57622d3f3f4d12c # v1
        with:
          fail-on: high
```

- **Pin by commit SHA** with the tag in a comment, as above, for this action
  and every other one: a tag can be moved, a commit cannot. Renovate and
  Dependabot keep pinned SHAs up to date.
- `permissions: {}` at the top, and only what the job needs below it. Drop
  `security-events: write` with `sarif: false`, and `pull-requests: write`
  with `comment: false`.
- Use `pull_request`, **never `pull_request_target`**: the action needs no
  secret, and a fork's code must never run with a write token. On
  `pull_request_target` the action does not comment.
- `fetch-depth: 0` lets lockpick compare a pull request with its target
  branch. Without it every finding counts, not only the new ones.

On a fork's pull request GitHub gives a read-only token: the scan, the job
summary and the pass/fail still work; the comment is skipped and a failed
SARIF upload does not fail the job.

### Inputs

| Input | Default | |
|---|---|---|
| `path` | `.` | Folder to scan. |
| `version` | `0.2.0` | lockpick version to download, 0.2.0 or later (the first with `lockpick ci`). |
| `fail-on` | from `lockpick.toml`, else `high` | `critical`, `high`, `medium`, `low`, `info` or `none`. |
| `baseline` | from `lockpick.toml` | Report only findings not in this baseline: a git ref (`origin/main`) or a file from `lockpick ci --write-baseline`. On a pull request with no baseline, the target branch. |
| `diff` | | Report only findings new since the branch forked off this ref. Not together with `baseline`. |
| `sarif` | `true` | Write SARIF and upload it to code scanning. |
| `comment` | `true` | On a `pull_request` run, comment the summary on the pull request. |
| `lang` | runner locale | `en` or `pt`. |
| `github-token` | `${{ github.token }}` | Only used for the comment, and only passed to lockpick on a `pull_request` run with `comment: true`. |

### Outputs

| Output | |
|---|---|
| `exit-code` | `0` nothing new at or above `fail-on`, `1` new findings, `2` error. |
| `sarif-file` | Path of the SARIF file (with `sarif: true`). |
| `version` | lockpick version that ran. |

### A baseline for an existing project

A project that already has findings can record them once and fail only on
new ones, on every branch:

```sh
lockpick ci --write-baseline .lockpick-baseline.json
git add .lockpick-baseline.json
```

```yaml
      - uses: lockpickhq/lockpick-action@b4e40507737dad98c8e659aad57622d3f3f4d12c # v1
        with:
          baseline: .lockpick-baseline.json
```

## Verification

The action fails closed: if any check fails, nothing runs.

1. It downloads, from `lockpickhq/lockpick-releases`, the archive for the
   runner (Linux, macOS, Windows; x64 and arm64), `SHA256SUMS` and the
   signatures of `SHA256SUMS`.
2. Every signature the release has must verify, and there must be at least
   one:
   - **Sigstore** (`SHA256SUMS.sigstore.json`), with `cosign verify-blob`:
     the signer must be lockpick's release workflow,
     `https://github.com/lockpickhq/lockpick/.github/workflows/release.yml`,
     **on the tag of the version you asked for**, as issued by GitHub
     Actions' OIDC provider;
   - **minisign** (`SHA256SUMS.minisig`, from lockpick 0.2.0), with the
     official release key built into the CLI:
     `RWTS5HlR6ektwBx9vvR4GweEQz/idn22NTeJliehDGUr1mNCSKc9pygS`.
     minisign 0.12 itself is downloaded from its author's release and
     checked against a pinned SHA-256.
3. The archive must match its line in `SHA256SUMS`.
4. The binary must report the version you asked for and have `lockpick ci`.

Third-party actions used inside (all pinned by commit SHA):
`sigstore/cosign-installer` (v3.10.1) and
`github/codeql-action/upload-sarif` (v4.39.4).

Not yet: checking the release's SLSA build provenance with
`gh attestation verify` (plan v0.2 § 3.4) is left for a later version.

## Development

`.github/workflows/test.yml` tests the action on every pull request:

- shellcheck, actionlint and zizmor (`.github/zizmor.yml`);
- verification on Linux (x64 and arm64), macOS and Windows against a
  published release, and refusal of a tampered archive, a `SHA256SUMS`
  changed after signing, an unsigned release, another tag's signature, bad
  version inputs and a release without `lockpick ci`;
- `lockpick ci` on a fixture with one old and one new secret, which must fail
  for the new one only, and on a pull request one comment kept up to date.

Until lockpick 0.2.0 is published, the `lockpick ci` tests use lockpick
built from a pinned commit of `lockpickhq/lockpick`; then they switch to
`uses: ./` with the release.

## License

MIT. Lockpick itself is AGPL-3.0; see its repository.
