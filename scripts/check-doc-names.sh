#!/usr/bin/env bash
# Lists the code names that new documentation lines mention but the code does not contain.
# Reads the lines added under docs/ and feature-index/, takes every `backticked` identifier
# (snake_case, camelCase, UPPER_CASE) and file path, and looks for each in the tracked files
# outside docs/, feature-index/, specs/ and product/.
# Usage: scripts/check-doc-names.sh            uncommitted changes, new files included
#        scripts/check-doc-names.sh <commit>   the lines one commit added, against the code at that commit
# Prints one unknown name per line. Exit 0: none. Exit 1: some. Exit 2: usage or git error.
# It proves only that a name exists, not that the sentence around it is true.

set -u
cd "$(git rev-parse --show-toplevel)" || exit 2
rev="${1:-}"

added() {
  if [ -n "$rev" ]; then
    git show --format= -U0 "$rev" -- docs feature-index
  else
    git diff HEAD -U0 -- docs feature-index
    git ls-files --others --exclude-standard -- docs feature-index | while IFS= read -r f; do
      sed 's/^/+/' "$f"
    done
  fi | grep '^+' | grep -v '^+++ ' | sed 's/^+//'
}

if [ -n "$rev" ]; then
  git rev-parse -q --verify "$rev^{commit}" >/dev/null || { echo "not a commit: $rev" >&2; exit 2; }
fi

spans=$(added | grep -oE '`[^`]+`' | tr -d '`' | sort -u)
[ -n "$spans" ] || exit 0

tmp=$(mktemp -d "${TMPDIR:-/tmp}/check-doc-names.XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT

# Every identifier in the code, once. One pass, so a long doc costs the same as a short one.
code_words() {
  if [ -n "$rev" ]; then
    git grep -hIoE '[A-Za-z_][A-Za-z0-9_]{3,}' "$rev" -- . ':!docs' ':!feature-index' ':!specs' ':!product'
  else
    git grep -hIoE '[A-Za-z_][A-Za-z0-9_]{3,}' -- . ':!docs' ':!feature-index' ':!specs' ':!product'
  fi
}
code_words | LC_ALL=C sort -u > "$tmp/code"
[ -s "$tmp/code" ] || { echo "no code to compare with" >&2; exit 2; }
if [ -n "$rev" ]; then git ls-tree -r --name-only "$rev"; else git ls-files; fi > "$tmp/files"

is_file() { # a tracked path, or the end of one
  awk -v p="$1" '$0 == p || (length($0) > length(p) && substr($0, length($0) - length(p)) == "/" p) { found = 1 } END { exit !found }' "$tmp/files"
}

unknown=$(
  # Paths: something/with.ext, no wildcard, placeholder or URL.
  printf '%s\n' "$spans" | grep -E '^[A-Za-z0-9_.@-]+(/[A-Za-z0-9_.@-]+)+\.[A-Za-z0-9]+$' |
    while IFS= read -r p; do is_file "$p" || printf '%s\n' "$p"; done
  # Identifiers inside every other span, arguments of a signature included.
  printf '%s\n' "$spans" | grep -vE '^[A-Za-z0-9_.@-]+(/[A-Za-z0-9_.@-]+)+\.[A-Za-z0-9]+$' |
    grep -oE '[A-Za-z_][A-Za-z0-9_]{3,}\*?' | grep -v '\*$' |
    grep -E '[a-z0-9]_[a-z0-9]|[A-Z0-9]_[A-Z0-9]|[a-z][A-Z]' | grep -vE '_$' | LC_ALL=C sort -u |
    LC_ALL=C comm -23 - "$tmp/code"
)
[ -n "$unknown" ] || exit 0
printf '%s\n' "$unknown" | sort -u
exit 1
