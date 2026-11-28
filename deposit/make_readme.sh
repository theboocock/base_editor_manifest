#!/usr/bin/env bash
# Write the deposit's own README.md into the upload directory.
#
#     deposit/make_readme.sh /scratch/zenodo        # the staging dir, not upload/
#
# GENERATED FROM MANIFEST.tsv, NOT HAND-WRITTEN, because the one thing this file must get
# right is the thing most likely to rot: WHERE EACH UPLOAD GOES. Bundling flattens the
# tree -- `frozen.zip` expands to `frozen/`, and nothing in the upload set says it belongs
# at ms_final5/data/frozen/. That mapping lives in MANIFEST.tsv, which stays behind in the
# staging directory and is never uploaded. So it is read from there and written out here.
# Add a file to files.tsv and re-stage, and the README gains a row by itself.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${1:-}
[ -n "$OUT" ] || { echo "usage: $0 <staging-dir>   (the one holding MANIFEST.tsv)" >&2; exit 2; }
OUT=$(cd "$OUT" && pwd)
MAN=$OUT/MANIFEST.tsv
UP=$OUT/upload
[ -f "$MAN" ] || { echo "no MANIFEST.tsv in $OUT -- run stage.sh first" >&2; exit 1; }
[ -d "$UP" ]  || { echo "no upload/ in $OUT -- run stage.sh --zip first" >&2; exit 1; }

## The upload name for a staged entry, by the same rule stage.sh --zip uses: a directory
## becomes <basename>.zip, a file keeps <parent>_<basename>.
upname() { local d=$1 isdir=$2
  if [ "$isdir" = 1 ]; then echo "$(basename "$d").zip"
  else echo "$(basename "$(dirname "$d")")_$(basename "$d")"; fi; }

{
cat <<'HEAD'
# Data for: a genome-wide base-editing screen in *Saccharomyces cerevisiae*

Processed data for the manuscript. Three archives hold this project between them:

| | holds | where |
|---|---|---|
| **NCBI SRA** | the raw sequencing reads | BioProject `PRJNA1560237` |
| **GitHub / Zenodo** | the code, pinned per component | see the paper's data-availability statement |
| **this record** | everything neither of those can take | below |

> **Placeholder notice.** The title, author list and licence of this Zenodo record are
> placeholders until the record is published. The file contents are final.

## Files

Each upload and where it belongs. Paths without a prefix are relative to the directory
holding the component checkouts (`ms_final5`, `screenfit`, ...); paths shown as
`<DATA_ROOT>/...` are relative to the pipeline data root, the tree the screen's counts
and reference data live in.

HEAD

printf '| upload | size | goes to | what it is |\n|---|---|---|---|\n'
while IFS=$'\t' read -r tier b root dest note; do
  [ "$tier" = tier ] && continue
  isdir=0; [ -d "$OUT/$dest" ] && isdir=1
  nm=$(upname "$dest" "$isdir")
  [ -e "$UP/$nm" ] || continue
  ## dest is tier<N>/<original path>; strip the tier prefix to show the real destination.
  where=${dest#tier*/}
  ## Name the tree the path is relative to. DATA entries are relative to the pipeline
  ## data root, PROJ entries to the directory holding the component checkouts.
  [ "$root" = DATA ] && where="<DATA_ROOT>/$where" 
  sz=$(numfmt --to=iec --suffix=B "$(stat -c%s "$UP/$nm")")
  if [ "$isdir" = 1 ]; then
    printf '| `%s` | %s | `%s/` | %s |\n' "$nm" "$sz" "$where" "$note"
  else
    printf '| `%s` | %s | `%s` | %s |\n' "$nm" "$sz" "$where" "$note"
  fi
done < "$MAN"

cat <<'TAIL'

A `.zip` expands to a directory of its own name: `frozen.zip` gives `frozen/`, which is
the contents of the `goes to` path. The `.qs` files are [qs2](https://cran.r-project.org/package=qs2)
R serialisations, read with `qs2::qs_read()`.

## Verifying

`CHECKSUMS` holds SHA-256 for every file in this record.

```sh
sha256sum -c CHECKSUMS
```

## Reproducing the analyses

Clone the analysis repository at the commit the paper was built from, put `frozen/` and
`external/` under `data/`, and run it. The frozen tier is the boundary by design: the 65
analysis scripts read only `data/frozen/`, so nothing above needs the upstream pipeline.

The per-sample count tables (`*_long*.qs`) sit one step further back, between the SRA
reads and the fitted effects. They are one row per guide x barcode x sample, with the
timepoint and the offset used in the count model.

## Reproducing the ADE1 red/white assay

`UNG1_KO.zip` holds the four plate photographs behind the *UNG1* editing-efficiency
result, with the segmentation overlays. `frozen/ung1_ko_colonies.csv` is the per-colony
call derived from them. To go from one to the other, install
[plate-quant](https://github.com/theboocock/plate-quant) at the pinned commit and:

```sh
platequant classify --manifest manifests/ung1_rig.csv --images ./UNG1_KO \
                    --out ./out --assay red_white --reference glucose
```

Expected: 748 / 1070 / 978 / 1154 colonies, a threshold of Da* = -6.62 (the pooled
glucose-plate mean of -10.05 plus three standard deviations), and red fractions of 88.5%
(WT, galactose) against 17.2% (*ung1*D, galactose), with both uninduced glucose controls
below 0.3%. Segmentation is exact; the colour call can differ by a single colony where
one sits on the threshold.
TAIL
} > "$UP/README.md"

echo "[readme] $(wc -l < "$UP/README.md") lines -> $UP/README.md"
echo "[readme] re-run the checksums so README.md is covered:"
echo "           $HERE/stage.sh --checksums $UP"
