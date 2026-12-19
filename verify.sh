#!/usr/bin/env bash
# Compare the working copies on this machine against manifest.tsv.
#
#     ./verify.sh              report drift
#     ./verify.sh --update     rewrite the commit column to match the working copies
#
# `--update` is how the manifest is maintained: move the repos, run it, read the diff,
# commit. Never hand-edit a SHA -- the whole value of this file is that it was
# measured rather than typed.
#
# Working copies are found by name under the search root (default: the parent of this
# repository, override with $BE_ROOT). Two exceptions, because their directory name
# differs from their component name: crisprDesigner lives at
# crispr_designer/crisprDesigner, and plate-quant is a sibling of baseeditor/.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BE_ROOT:-$(dirname "$HERE")}"
UPDATE=0
[[ "${1:-}" == "--update" ]] && UPDATE=1

locate() {
  case "$1" in
    crisprDesigner) echo "$ROOT/crispr_designer/crisprDesigner" ;;
    plate-quant)    echo "$(dirname "$ROOT")/plate-quant" ;;
    ampliconParser) echo "" ;;   # external: installed, not checked out here
    *)              echo "$ROOT/$1" ;;
  esac
}

drift=0
tmp="$(mktemp)"
while IFS= read -r line; do
  ## Comments and blank lines are copied whole. Splitting them on tabs first keeps only
  ## the first field, which would cut the column header "# order<TAB>name<TAB>..." down
  ## to "# order" on every --update.
  if [[ "$line" =~ ^#|^$ ]]; then
    printf '%s\n' "$line" >> "$tmp"; continue
  fi
  IFS=$'\t' read -r order name url ref commit role <<< "$line"

  dir="$(locate "$name")"
  if [[ -z "$dir" ]]; then
    printf '%-16s %s\n' "$name" "EXTERNAL -- pinned in screenprep/DESCRIPTION, not checked here"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$order" "$name" "$url" "$ref" "$commit" "$role" >> "$tmp"
    continue
  fi
  if [[ ! -d "$dir/.git" ]]; then
    printf '%-16s %s\n' "$name" "MISSING at $dir"
    drift=1
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$order" "$name" "$url" "$ref" "$commit" "$role" >> "$tmp"
    continue
  fi

  actual="$(git -C "$dir" rev-parse HEAD)"
  dirty=""
  [[ -n "$(git -C "$dir" status --porcelain)" ]] && dirty=" +dirty"

  if [[ "$actual" == "$commit" ]]; then
    printf '%-16s %s%s\n' "$name" "ok ${actual:0:12}" "$dirty"
    use="$commit"
  else
    printf '%-16s %s\n' "$name" "DRIFT manifest ${commit:0:12} -> working ${actual:0:12}$dirty"
    drift=1
    use="$([[ $UPDATE -eq 1 ]] && echo "$actual" || echo "$commit")"
  fi
  [[ -n "$dirty" ]] && drift=1
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$order" "$name" "$url" "$ref" "$use" "$role" >> "$tmp"
done < "$HERE/manifest.tsv"

if [[ $UPDATE -eq 1 ]]; then
  mv "$tmp" "$HERE/manifest.tsv"
  echo
  echo "manifest.tsv updated. Review with git diff before committing."
  echo "A '+dirty' component means uncommitted work -- its SHA does not describe the tree."
else
  rm -f "$tmp"
  echo
  [[ $drift -eq 0 ]] && echo "Clean: every component matches the manifest." \
                     || echo "Drift or uncommitted work above. ./verify.sh --update to record it."
fi
exit 0
