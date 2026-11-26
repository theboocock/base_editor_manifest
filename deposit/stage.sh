#!/usr/bin/env bash
# Assemble the Zenodo deposit into one directory, from deposit/files.tsv.
#
#     deposit/stage.sh /media/theboocock/scratch/zenodo            # all four tiers
#     deposit/stage.sh --tier 1 /path/to/out                       # just the paper's data
#     deposit/stage.sh --tier 1,3,4 --copy /path/to/out            # real files, not links
#     deposit/stage.sh --checksums /path/to/out                    # (re)write CHECKSUMS
#
# SYMLINKS BY DEFAULT, because the full deposit is about 28 GB and this is meant to be
# run, looked at, and run again. Links let you see the shape of the deposit in a second
# without moving a byte. Zenodo's uploader needs real files, so pass --copy for the run
# you actually upload -- or point rsync -L at the linked tree, which is cheaper to resume.
#
# WHAT IT DOES NOT DO: upload. Depositing is a one-way, outward-facing act with a DOI on
# the other side, and it needs a human looking at the record. This script gets the files
# into one place and tells you what is there.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
MANIFEST_DIR=$(dirname "$HERE")
PROJ=${PROJECT:-$(dirname "$MANIFEST_DIR")}
DATA=${DATA_ROOT:-$PROJ/2025_jan}
LIST=$HERE/files.tsv

MODE=link
TIERS=1,2,3,4
ONLY_SUMS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --copy)      MODE=copy; shift ;;
    --tier)      TIERS=$2; shift 2 ;;
    --checksums) ONLY_SUMS=1; shift ;;
    -h|--help)   sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 0 ;;
    -*)          echo "unknown option: $1" >&2; exit 2 ;;
    *)           OUT=$1; shift ;;
  esac
done
[ -n "${OUT:-}" ] || { sed -n '2,8p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 2; }

[ -f "$LIST" ] || { echo "no file list at $LIST" >&2; exit 1; }
[ -d "$DATA" ] || { echo "DATA_ROOT does not exist: $DATA" >&2; exit 1; }

mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

if [ $ONLY_SUMS -eq 1 ]; then
  echo "[stage] checksumming $OUT (this reads every byte)"
  ( cd "$OUT" && find . -type f ! -name CHECKSUMS ! -name MANIFEST.tsv -print0 \
      | sort -z | xargs -0 sha256sum > CHECKSUMS )
  echo "[stage] $(wc -l < "$OUT/CHECKSUMS") files -> $OUT/CHECKSUMS"
  exit 0
fi

## ---- stage ----------------------------------------------------------------------
## A missing path is fatal. The whole value of a deposit is that it is complete, and a
## run that quietly skipped three files looks exactly like one that did not.
printf 'tier\tbytes\tdest\tnote\n' > "$OUT/MANIFEST.tsv"
n=0; miss=0; total=0
while IFS=$'\t' read -r tier root path note; do
  case "$tier" in ''|\#*) continue ;; esac
  case ",$TIERS," in *",$tier,"*) ;; *) continue ;; esac

  case "$root" in
    DATA) src=$DATA/$path ;;
    PROJ) src=$PROJ/$path ;;
    *)    echo "unknown root '$root' for $path" >&2; exit 1 ;;
  esac
  if [ ! -e "$src" ]; then
    echo "  MISSING  $root/$path" >&2; miss=$((miss+1)); continue
  fi

  ## Destination mirrors tier/root/path, so the deposit explains its own layout and two
  ## files with the same basename in different batches cannot collide.
  dest=$OUT/tier$tier/$path
  mkdir -p "$(dirname "$dest")"
  rm -rf "$dest"
  if [ "$MODE" = copy ]; then cp -rL "$src" "$dest"; else ln -s "$(cd "$(dirname "$src")" && pwd)/$(basename "$src")" "$dest"; fi

  b=$(du -sLb "$src" 2>/dev/null | cut -f1)
  printf '%s\t%s\t%s\t%s\n' "$tier" "$b" "tier$tier/$path" "$note" >> "$OUT/MANIFEST.tsv"
  printf '  %-6s %8s  %s\n' "tier$tier" "$(numfmt --to=iec --suffix=B "$b")" "$path"
  n=$((n+1)); total=$((total+b))
done < "$LIST"

echo
echo "[stage] $n entries, $(numfmt --to=iec --suffix=B "$total"), mode=$MODE -> $OUT"
echo "[stage] manifest: $OUT/MANIFEST.tsv"
if [ $miss -gt 0 ]; then
  echo "[stage] $miss MISSING -- the deposit is incomplete, see the lines above" >&2
  exit 1
fi
[ "$MODE" = copy ] && echo "[stage] now: $0 --checksums $OUT" || \
  echo "[stage] links only. For the upload: rsync -aL $OUT/ <dest>/   (or re-run with --copy)"
