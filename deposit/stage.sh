#!/usr/bin/env bash
# Assemble the Zenodo deposit into one directory, from deposit/files.tsv.
#
#     deposit/stage.sh /media/theboocock/scratch/zenodo            # all four tiers
#     deposit/stage.sh --tier 1 /path/to/out                       # just the paper's data
#     deposit/stage.sh --tier 1,3,4 --copy /path/to/out            # real files, not links
#     deposit/stage.sh --tier 1 --copy --zip /path/to/out          # what you upload
#     deposit/stage.sh --checksums /path/to/out                    # (re)write CHECKSUMS
#
#
# With no path, the directory recorded in deposit/.staging_path is used; the first run
# with an explicit path records it, and a different path later is refused unless you
# pass --restage. That record exists because without it this deposit came to exist
# twice -- 4.3 GB staged under scratch/zenodo and another 4.3 GB under
# Data/zenodo_upload, the older one two hours stale in two files, with nothing in the
# tree naming either as the real one. The script required a path and took whatever it
# was given, so a typo or a second habit made a second deposit in silence.
# Symlinks by default, because the full deposit is about 28 GB and this is meant to be
# run, looked at, and run again. Links let you see the shape of the deposit in a second
# without moving a byte. Zenodo's uploader needs real files, so pass --copy for the run
# you actually upload -- or point rsync -L at the linked tree, which is cheaper to resume.
#
# --zip bundles each directory and leaves single files alone. Tier 1 is 220 files, and a
# Zenodo record listing 220 files is one nobody can read. It is also not one archive:
# that would force a reader who wants the 328 MB glucose arm to download 1.2 GB. The rule
# splits them the way the data already does -- data/frozen (18 files) and data/external
# (31, since the Sanger traces ship as the two per-table archives) become one .zip
# each, the four count tables stay as named files. Six entries.
#
# Zip rather than tar.gz, for one reason that matters here: Zenodo previews a .zip in the
# browser, so a reader sees the file tree without downloading 176 MB to find out what is
# in it. A .tar.gz is opaque until fetched. Compression is a side issue and is not
# uniform -- measured before the Sanger split, data/external went 46 -> 23 MB (153 of
# its 198 files were .ab1 traces); it is 7.8 MB now. data/frozen goes 186 -> 176 MB,
# because .qs is
# already zstd-compressed. The count tables are left loose for the same reason: zipping
# them would gain nothing and only hide their names.
#
# What it does not do: upload. Depositing is a one-way, outward-facing act with a DOI on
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
ZIP=0
RESTAGE=0
FROM_RECORD=0
## Where the deposit is staged, remembered across runs. Gitignored: it is a fact about
## this machine, not about the deposit.
STAGE_RECORD=$HERE/.staging_path
while [ $# -gt 0 ]; do
  case "$1" in
    --copy)      MODE=copy; shift ;;
    --zip)       ZIP=1; shift ;;
    --tier)      TIERS=$2; shift 2 ;;
    --checksums) ONLY_SUMS=1; shift ;;
    --restage)   RESTAGE=1; shift ;;
    -h|--help)   sed -n '2,39p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 0 ;;
    -*)          echo "unknown option: $1" >&2; exit 2 ;;
    *)           OUT=$1; shift ;;
  esac
done
## --zip reads what it archives, so it needs real files, not links into the source trees.
## Zipping a tree of symlinks stores the links themselves and produces an archive full of
## broken paths -- silently, which is the worst way for this to go wrong.
if [ $ZIP -eq 1 ] && [ "$MODE" != copy ]; then
  echo "--zip requires --copy: zipping a symlink tree archives the links, not the data" >&2
  exit 2
fi
if [ -z "${OUT:-}" ]; then
  if [ -s "$STAGE_RECORD" ]; then
    OUT=$(cat "$STAGE_RECORD")
    ## --checksums writes the file that ships, so it means upload/, not the staging
    ## root above it. Defaulting to the root silently checksummed the symlinked tier
    ## trees as well and wrote a CHECKSUMS covering files nobody uploads.
    if [ $ONLY_SUMS -eq 1 ] && [ -d "$OUT/upload" ]; then OUT=$OUT/upload; fi
    FROM_RECORD=1
    echo "[stage] staging directory: $OUT (from deposit/.staging_path)"
  else
    sed -n '2,8p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'
    echo
    echo "No path given and none recorded yet. Pass one once; it is remembered after that."
    exit 2
  fi
fi

[ -f "$LIST" ] || { echo "no file list at $LIST" >&2; exit 1; }
[ -d "$DATA" ] || { echo "DATA_ROOT does not exist: $DATA" >&2; exit 1; }

## Refuse a second staging area. Staging the same deposit somewhere else does not fail,
## it succeeds -- and leaves two complete copies with nothing saying which is current.
## That is how this deposit came to exist twice, 4.3 GB each, differing in two files.
if [ -s "$STAGE_RECORD" ] && [ $FROM_RECORD -eq 0 ]; then
  RECORDED=$(cat "$STAGE_RECORD")
  ## At or under the recorded root is the same staging area -- upload/ lives there.
  ## Anywhere else is a second one.
  INSIDE=0
  case "$OUT" in "$RECORDED"|"$RECORDED"/*) INSIDE=1 ;; esac
  if [ $INSIDE -eq 0 ] && [ $RESTAGE -eq 0 ]; then
    echo "refusing: the deposit is staged at" >&2
    echo "    $RECORDED" >&2
    echo "and you asked for" >&2
    echo "    $OUT" >&2
    echo >&2
    echo "Staging it twice is how two 4.3 GB copies came to exist with nothing naming" >&2
    echo "the real one. Use the recorded path, or pass --restage to move the record" >&2
    echo "here -- which does not delete the old directory; do that yourself." >&2
    exit 2
  fi
fi

## Only now create it. Checking after mkdir meant a refused run still left an empty
## directory behind -- making the very mess it refused to make.
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
## Record only a genuinely new root, never a subdirectory of the one already recorded.
if [ $FROM_RECORD -eq 0 ] && [ "${INSIDE:-0}" -eq 0 ]; then
  printf '%s\n' "$OUT" > "$STAGE_RECORD"
fi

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
## `root` is carried through because the staged path alone is ambiguous: data/121725_BE/..
## is relative to DATA_ROOT while ms_final5/data/frozen is relative to the projects root,
## and a reader told only "goes to data/121725_BE/" cannot tell which tree that is.
## The fifth column, `as`, is optional and overrides the upload filename. It exists
## because two of the names the manuscript promises a reader cannot be derived from the
## path: `table_S8_sanger_traces.zip` is a directory of the same name, and the two oversized
## supplementary tables would otherwise be prefixed with their results directory
## (06_guide_array_table_table_S5_guide_array.tsv.gz). A name a paper prints has to be
## the name in the record, and deriving it was the only thing stopping these three from
## being staged like everything else.
printf 'tier\tbytes\troot\tdest\tnote\tas\n' > "$OUT/MANIFEST.tsv"
n=0; miss=0; total=0
while IFS=$'\t' read -r tier root path note as ex; do
  case "$tier" in ''|\#*) continue ;; esac
  case ",$TIERS," in *",$tier,"*) ;; *) continue ;; esac

  ## A `-` in the `as` column means "no override", and it has to exist. IFS=$'\t' makes tab
  ## an IFS *whitespace* character, so bash collapses runs of tabs and strips them at the
  ## ends: a row written `path<TAB>note<TAB><TAB>sanger` to leave `as` empty is read with
  ## as=sanger and ex empty, and the staging then tries to build an archive called
  ## `sanger`. An empty column between two filled ones cannot be expressed this way, so
  ## a row that needs `ex` but not `as` writes `-` and we clear it here.
  [ "${as:-}" = "-" ] && as=""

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
  ## An entry with an exclusion is always copied, whatever the mode. In link mode
  ## $dest would be a symlink to the real tree and "rm -rf $dest/$ex" would delete the
  ## source -- here, the actual data/external/sanger with every raw trace in it. Link
  ## mode stays the default for everything else, so this costs one directory copy.
  if [ "$MODE" = copy ] || [ -n "${ex:-}" ]; then
    cp -rL "$src" "$dest"
  else
    ln -s "$(cd "$(dirname "$src")" && pwd)/$(basename "$src")" "$dest"
  fi

  ## Sixth column, `ex`: a path inside the staged directory to drop, relative to it.
  ## It exists for one case. sanger/ would otherwise ship twice -- once as the
  ## per-table archives, which are the curated 130 traces behind the calls in tables
  ## S8 and S16, and again inside external.zip, which carries all 152 raw reads
  ## including the superseded re-reads and the ones that produced no call. Two archives
  ## under two names disagreeing about what "the Sanger traces" are is worse than
  ## either alone, so external.zip drops its copy and the per-table archives are the
  ## one answer. The raw reads stay in data/external/sanger, which is where lab history
  ## belongs; they are simply not deposited twice.
  ##
  ## Excluding is done here, not at zip time, so `du` below measures what actually
  ## ships. Measuring before the exclusion would put a byte count in MANIFEST.tsv that
  ## no file in the upload has, and MANIFEST.tsv is what CHECKSUMS is checked against.
  if [ -n "${ex:-}" ]; then
    ## Belt and braces: the copy above is unconditional for these entries, so $dest
    ## cannot be a symlink here. If it ever is, stop rather than delete the source.
    [ -L "$dest" ] && { echo "  refusing to prune a symlinked $path" >&2; exit 1; }
    if [ ! -e "$dest/$ex" ]; then
      echo "  EXCLUDE MISSING  $path/$ex -- the rule is stale" >&2; miss=$((miss+1)); continue
    fi
    rm -rf "$dest/$ex"
    printf '  %-6s %8s  %s\n' "" "excluded" "$path/$ex"
  fi

  ## $dest, not $src: after an exclusion they differ, and it is $dest that is uploaded.
  b=$(du -sLb "$dest" 2>/dev/null | cut -f1)
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$tier" "$b" "$root" "tier$tier/$path" "$note" "$as" >> "$OUT/MANIFEST.tsv"
  printf '  %-6s %8s  %s\n' "tier$tier" "$(numfmt --to=iec --suffix=B "$b")" "$path"
  n=$((n+1)); total=$((total+b))
done < "$LIST"

echo
echo "[stage] $n entries, $(numfmt --to=iec --suffix=B "$total"), mode=$MODE -> $OUT"
if [ $miss -gt 0 ]; then
  echo "[stage] $miss MISSING -- the deposit is incomplete, see the lines above" >&2
  exit 1
fi

## ---- bundle ---------------------------------------------------------------------
## Each staged directory becomes one .zip named after it; staged files are left alone.
## The zip is built from inside the tier directory so its internal paths start at the
## directory's own name (frozen/..., not tier1/ms_final5/data/frozen/...), which is what
## a reader expanding it expects.
if [ $ZIP -eq 1 ]; then
  echo "[stage] bundling directories"
  zips=$OUT/upload; rm -rf "$zips"; mkdir -p "$zips"
  command -v zip >/dev/null || { echo "zip is not installed" >&2; exit 1; }
  while IFS=$'\t' read -r tier b root dest note as; do
    [ "$tier" = tier ] && continue
    src=$OUT/$dest
    if [ -d "$src" ]; then
      ## Same collision check as the file branch below, for the same reason: the upload
      ## directory is flat, two staged directories can share a basename (qc/ is the
      ## obvious one -- several image sets have one), and `zip` APPENDS to an existing
      ## archive rather than failing, so a collision here would silently merge two
      ## different directories into one .zip.
      dir=$(basename "$dest")
      ## The archive's name may be overridden; its internal top directory is always the
      ## staged directory's own name, so table_S8_sanger_traces.zip expands to a
      ## directory of that name, which is the path the README tells the reader to unzip
      ## it into.
      name=${as:-$dir.zip}
      [ -e "$zips/$name" ] && { echo "name collision in the upload set: $name" >&2; exit 1; }
      ( cd "$(dirname "$src")" && zip -qr "$zips/$name" "$dir" )
      printf '  %8s -> %-8s %s\n' "$(numfmt --to=iec --suffix=B "$b")" \
        "$(numfmt --to=iec --suffix=B "$(stat -c%s "$zips/$name")")" "$name"
    else
      ## Prefixed with the parent directory, because the upload directory is flat and
      ## basenames are not unique: 121725_BE/CBE_longdata.qs and 042326_BE/CBE_longdata.qs
      ## are different batches with the same filename, and without the prefix one would
      ## silently overwrite the other -- six staged entries would become five uploaded
      ## files. The prefix also makes the name say which batch it is, which is the only
      ## thing a reader sees in a Zenodo file listing.
      name=${as:-$(basename "$(dirname "$dest")")_$(basename "$dest")}
      [ -e "$zips/$name" ] && { echo "name collision in the upload set: $name" >&2; exit 1; }
      ln "$src" "$zips/$name" 2>/dev/null || cp "$src" "$zips/$name"
      printf '  %8s    %-8s %s\n' "$(numfmt --to=iec --suffix=B "$b")" "(as is)" "$name"
    fi
  done < "$OUT/MANIFEST.tsv"
  ## The count is asserted, not just printed: a bundling step that loses a file to a name
  ## collision looks exactly like one that worked.
  nz=$(find "$zips" -maxdepth 1 -type f | wc -l)
  [ "$nz" -eq "$n" ] || { echo "[stage] bundled $nz files from $n entries -- something was lost" >&2; exit 1; }
  echo "[stage] $nz files to upload, $(du -sh "$zips" | cut -f1) -> $zips"
fi

echo "[stage] manifest: $OUT/MANIFEST.tsv"
if [ $ZIP -eq 1 ]; then echo "[stage] now: $0 --checksums $OUT/upload"
elif [ "$MODE" = copy ]; then echo "[stage] now: $0 --checksums $OUT"
else echo "[stage] links only. For the upload: rsync -aL $OUT/ <dest>/   (or re-run with --copy)"; fi
