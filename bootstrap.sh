#!/usr/bin/env bash
# Clone every component at the exact commit in manifest.tsv.
#
#     ./bootstrap.sh <target-dir>
#
# The result is a directory of detached-HEAD checkouts: the state the manuscript was
# built from, not whatever those branches have moved on to. That is the point.
#
# What this does not get you. Code only. The three things it cannot clone:
#
#   * the FASTQs            -- hoffman2, see screenprep/data/README.md
#   * the read-level data   -- ~136 GB of .R1.fst, not in any repo
#   * ms_final5/data/       -- 189 MB frozen tier, distributed alongside
#
# A fresh clone therefore builds nothing on its own. It tells you which code, and
# that is the question this repository exists to answer.
set -euo pipefail

TARGET="${1:-}"
if [[ -z "$TARGET" ]]; then
  echo "usage: $0 <target-dir>" >&2
  exit 2
fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "$TARGET"
TARGET="$(cd "$TARGET" && pwd)"

fail=0
while IFS=$'\t' read -r order name url ref commit role; do
  [[ "$order" =~ ^#|^$ ]] && continue
  dest="$TARGET/$name"
  if [[ -d "$dest/.git" ]]; then
    echo "== $name: already present, skipping"
    continue
  fi
  echo "== $name  <- $url"
  if ! git clone --quiet "$url" "$dest"; then
    echo "   FAILED to clone $name. If it is private, check your access." >&2
    fail=1
    continue
  fi
  if ! git -C "$dest" checkout --quiet --detach "$commit" 2>/dev/null; then
    echo "   FAILED to check out $commit -- it is not in that remote." >&2
    echo "   The manifest and the remote disagree. Do not proceed on the branch tip." >&2
    fail=1
    continue
  fi
  echo "   at $(git -C "$dest" rev-parse --short HEAD)  ($role)"
done < "$HERE/manifest.tsv"

echo
if [[ $fail -ne 0 ]]; then
  echo "BOOTSTRAP INCOMPLETE -- see the failures above." >&2
  exit 1
fi
echo "All components checked out into $TARGET."
echo "Data is separate; see the header of this script."
