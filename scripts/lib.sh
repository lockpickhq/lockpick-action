# shellcheck shell=bash
# Shared by the action's scripts. Sourced, never run.

# Stops the action with an error annotation. Messages never include input
# values as given: a value could carry a workflow command (`::...::`).
die() {
  echo "::error title=lockpick::$*"
  exit 1
}

# SHA-256 of a file, lowercase hex. Hashed from stdin: given a Windows path,
# sha256sum escapes its backslashes and puts a "\" before the hash.
sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum <"$1" | cut -d' ' -f1
  else
    shasum -a 256 <"$1" | cut -d' ' -f1
  fi
}

# Downloads <url> to <file> over HTTPS only (redirects included). Prints the
# HTTP status; fails on a network error.
fetch() {
  curl --proto '=https' --proto-redir '=https' --tlsv1.2 -sSL \
    --retry 3 --connect-timeout 20 --max-time 300 \
    -o "$2" -w '%{http_code}' "$1"
}

# A path other tools on this runner can open (Windows paths on Windows).
native_path() {
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -w "$1"
  else
    printf '%s\n' "$1"
  fi
}

# Stops the action unless <value> is exactly "true" or "false".
boolean() { # boolean <input name> <value>
  case "$2" in
    true | false) ;;
    *) die "input $1 must be true or false" ;;
  esac
}
