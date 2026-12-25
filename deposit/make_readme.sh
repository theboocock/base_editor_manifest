#!/usr/bin/env bash
# Write the deposit's own README.md into the upload directory.
#
#     deposit/make_readme.sh /scratch/zenodo        # the staging dir, not upload/
#
# Generated from MANIFEST.tsv, not hand-written, because the one thing this file must get
# right is the thing most likely to rot: where each upload goes. Bundling flattens the
# tree -- `frozen.zip` expands to `frozen/`, and nothing in the upload set says it belongs
# at ms_final5/data/frozen/. That mapping lives in MANIFEST.tsv, which stays behind in the
# staging directory and is never uploaded. So it is read from there and written out here.
# Add a file to files.tsv and re-stage, and the README gains a row by itself.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${1:-}
## Same record stage.sh keeps, for the same reason: with no argument this used to exit,
## so every run named a directory by hand and nothing said which one was the deposit.
if [ -z "$OUT" ] && [ -s "$HERE/.staging_path" ]; then
  OUT=$(cat "$HERE/.staging_path")
  echo "[readme] staging directory: $OUT (from deposit/.staging_path)"
fi
[ -n "$OUT" ] || { echo "usage: $0 [staging-dir]   (the one holding MANIFEST.tsv)" >&2
                   echo "none given and none recorded; pass one once and it is remembered" >&2
                   exit 2; }
OUT=$(cd "$OUT" && pwd)
MAN=$OUT/MANIFEST.tsv
UP=$OUT/upload
[ -f "$MAN" ] || { echo "no MANIFEST.tsv in $OUT -- run stage.sh first" >&2; exit 1; }
[ -d "$UP" ]  || { echo "no upload/ in $OUT -- run stage.sh --zip first" >&2; exit 1; }

## The upload name for a staged entry, by the same rule stage.sh --zip uses: a directory
## becomes <basename>.zip, a file keeps <parent>_<basename>.
## An `as` column in MANIFEST.tsv overrides both rules: stage.sh honours it when it
## names the upload, so this must honour it too, or the README would list names the
## upload directory does not contain and every row for them would be silently skipped.
upname() { local d=$1 isdir=$2 as=${3:-}
  if [ -n "$as" ]; then echo "$as"
  elif [ "$isdir" = 1 ]; then echo "$(basename "$d").zip"
  else echo "$(basename "$(dirname "$d")")_$(basename "$d")"; fi; }

## The trace archives use publication names. The analysis reads the same
## files under the input directory names below.
install_path() {
  case "$1" in
    table_S8_sanger_traces.zip) echo "ms_final5/data/external/sanger/ab1" ;;
    table_S16_sanger_traces.zip) echo "ms_final5/data/external/sanger/nov0326_ipl1_hdr" ;;
    *) echo "${2#tier*/}" ;;
  esac
}

## The title is read from the manuscript, not typed here: a paraphrase typed by hand
## ("a genome-wide base-editing screen ...") is not the paper's title, and drifts from it.
MS=${MS_RMD:-$(dirname "$HERE")/../ms_final5/manuscript.Rmd}
[ -f "$MS" ] || { echo "no manuscript at $MS -- set MS_RMD" >&2; exit 1; }
TITLE=$(sed -n 's/^title: *"\(.*\)" *$/\1/p' "$MS" | head -1)
[ -n "$TITLE" ] || { echo "no title: line in $MS" >&2; exit 1; }

## Repository links come from manifest.tsv, the pinned list, so each link points at the
## commit the deposit was built against rather than at a branch that will move.
## ssh remotes are rewritten to https, which is what a reader can click.
MANIFEST=$(dirname "$HERE")/manifest.tsv
[ -f "$MANIFEST" ] || { echo "no manifest.tsv at $MANIFEST" >&2; exit 1; }
https() { echo "$1" | sed -E 's#^git@github.com:#https://github.com/#; s#\.git$##'; }
repo_url() { awk -F'\t' -v n="$1" '$2==n {print $3}' "$MANIFEST"; }
repo_sha() { awk -F'\t' -v n="$1" '$2==n {print $5}' "$MANIFEST"; }
pinned() { echo "$(https "$(repo_url "$1")")/tree/$(repo_sha "$1")"; }

{
echo "# Data for: $TITLE"
cat <<'HEAD'

Processed data for the manuscript. Three archives hold this project between them:

| | holds | where |
|---|---|---|
| **NCBI SRA** | the raw sequencing reads | BioProject `PRJNA1560237` |
| **GitHub** | the code, pinned per component | [Code](#code), below |
| **this record** | everything neither of those can take | below |

## Files

Each upload and where it belongs. Paths without a prefix are relative to the directory
holding the component checkouts (`ms_final5`, `screenfit`, ...); paths shown as
`<DATA_ROOT>/...` are relative to the pipeline data root, the tree the screen's counts
and reference data live in.

HEAD

printf '| upload | size | goes to | what it is |\n|---|---|---|---|\n'
while IFS=$'\t' read -r tier b root dest note as; do
  [ "$tier" = tier ] && continue
  isdir=0; [ -d "$OUT/$dest" ] && isdir=1
  nm=$(upname "$dest" "$isdir" "$as")
  [ -e "$UP/$nm" ] || continue
  ## dest is tier<N>/<original path>; strip the tier prefix to show the real destination.
  where=$(install_path "$nm" "$dest")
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

cat <<'MID'

A `.zip` expands to a directory of its own name: `frozen.zip` gives `frozen/`, which is
the contents of the `goes to` path. The `.qs` files are [qs2](https://cran.r-project.org/package=qs2)
R serialisations, read with `qs2::qs_read()`.

## Putting the files where they go

Download everything into one directory, `cd` into it, and run the following. It is
written out in full so nothing has to be worked out from the table above. `DATA_ROOT` is
the pipeline data tree; if you only want to re-run the paper's analyses you do not need
it, and can skip the lines that use it.

```sh
PROJ=/path/to/checkouts        # the directory holding ms_final5, screenfit, ...
DATA_ROOT=/path/to/pipeline    # only needed for the per-sample count tables

MID

## The placement commands, generated by the same rule as the table so the two cannot
## disagree. A directory is unzipped into its PARENT (the archive supplies the last
## component); a file is moved back to its ORIGINAL basename, undoing the batch prefix
## the flat upload directory forced on it.
while IFS=$'\t' read -r tier b root dest note as; do
  [ "$tier" = tier ] && continue
  isdir=0; [ -d "$OUT/$dest" ] && isdir=1
  nm=$(upname "$dest" "$isdir" "$as")
  [ -e "$UP/$nm" ] || continue
  rel=$(install_path "$nm" "$dest")
  parent=$(dirname "$rel")
  if [ "$root" = DATA ]; then base='"$DATA_ROOT"'; else base='"$PROJ"'; fi
  if [ "$isdir" = 1 ]; then
    printf 'mkdir -p %s/%s && unzip -q %s -d %s/%s\n' "$base" "$parent" "$nm" "$base" "$parent"
    if [ "$(basename "$dest")" != "$(basename "$rel")" ]; then
      printf 'mv -T %s/%s/%s %s/%s\n' "$base" "$parent" "$(basename "$dest")" "$base" "$rel"
    fi
  else
    printf 'mkdir -p %s/%s && cp %s %s/%s\n' "$base" "$parent" "$nm" "$base" "$rel"
  fi
done < "$MAN"

## Counted from the staged tree, not typed: hand-written figures like "18 .qs tables" or
## "198 files" go wrong (12 of the 18 are .qs; `ls external` lists 9 directories), and a
## reader running the check would conclude their download was broken.
nfz=$(find "$OUT"/tier1/ms_final5/data/frozen -type f | wc -l)
nex=$(find "$OUT"/tier1/ms_final5/data/external -type f | wc -l)
cat <<CHECK
\`\`\`

Then check that the tree looks right:

\`\`\`sh
find "\$PROJ"/ms_final5/data/frozen -type f | wc -l     # $nfz
find "\$PROJ"/ms_final5/data/external -path '*/sanger' -prune -o -type f -print | wc -l   # $nex
\`\`\`
CHECK
cat <<'TAIL'

## Verifying

`CHECKSUMS` holds SHA-256 for every file in this record.

```sh
sha256sum -c CHECKSUMS
```

TAIL
## The software environment, described only if the image is in this upload set, so a
## deposit staged without it does not advertise a file it lacks.
SIFUP=containers_baseeditor.sif
VERUP=containers_environment_versions.txt
if [ -e "$UP/$SIFUP" ]; then
  R_VER=$(sed -n 's/^R version \([0-9.]*\).*/\1/p' "$UP/$VERUP" 2>/dev/null | head -1)
  N_R=$(awk '/^## R packages/{f=1;next} /^##/{f=0} f&&NF' "$UP/$VERUP" 2>/dev/null | wc -l)
  cat <<ENV
## Software environment

\`$SIFUP\` is an [Apptainer](https://apptainer.org) image holding the whole software
environment: R ${R_VER:-4.5.2} with Bioconductor 3.22 and $N_R R packages from a dated CRAN
snapshot, plus three conda environments (\`analysis\`, \`reads\`, \`popgen\`) for Python and the
command-line read and population-genetics tools.

**To see what is in it without downloading it**, read \`$VERUP\`. It lists every
package in the image with its version: R packages, each conda environment (conda and pip
installs listed separately), and the system packages. It was generated from the built
image, not from the recipe, so it shows what was actually installed.

**To use it:**

\`\`\`sh
apptainer exec $SIFUP R --version
apptainer exec $SIFUP Rscript -e 'packageVersion("fixest")'
apptainer shell $SIFUP                       # an interactive shell in the environment
\`\`\`

The image holds software only, no code or data. The project's own packages (screenfit,
yeastannot, yeastedit, ampliconParser, primer3-panel) are not baked in; \`containers/run.sh\`
in [base_editor_manifest]($(https "$(git -C "$(dirname "$HERE")" remote get-url origin)")) installs them from the
commits pinned below and binds the code and data folders into the container. The recipe
that built the image is \`containers/baseeditor.def\` in the same repository, with its
Bioconductor base image pinned by digest; the image's SHA-256 is recorded at the top of
\`$VERUP\`.

The analyses in the paper were developed on R 4.5.1; the image, built afterwards, runs R
4.5.2. The count model was checked to give identical results in both (estimates, standard
errors, test statistics, p-values and dispersions over 60 guides, maximum absolute
difference 0).

ENV
fi
echo '## Code'
echo
echo 'Every component, linked at the commit this record was built against.'
echo
printf '| repository | commit | role |\n|---|---|---|\n'
awk -F'\t' '!/^#/ && NF>=6' "$MANIFEST" | while IFS=$'\t' read -r ord name url ref sha role; do
  u=$(https "$url")
  ## "; private fork" is an internal note about where the fork lives, not something a
  ## reader of the record needs.
  role=${role/; private fork/}
  printf '| [%s](%s) | [`%s`](%s/tree/%s) | %s |\n' "$name" "$u" "${sha:0:7}" "$u" "$sha" "$role"
done
echo
## The manifest repository itself is not a row of manifest.tsv (it is the file's home), but
## the manuscript cites it, so the record links it too.
echo "The commits above are pinned in [base_editor_manifest]($(https "$(git -C "$(dirname "$HERE")" remote get-url origin)")), which rebuilds the analysis from the deposited count tables to the manuscript."
echo
cat <<REPRO
## Reproducing the analyses

Clone [the analysis repository]($(pinned ms_final5)) at the recorded commit.
Follow its [installation instructions]($(pinned ms_final5)/README.md), place the
four analysis archives using the commands above, and run \`Rscript run_all.R\`
from that checkout. This workflow starts with the deposited frozen tables and
external inputs, including the Sanger traces.
REPRO
cat <<'TAIL'

The per-sample count tables (`*_long*.qs`) sit one step further back, between the SRA
reads and the fitted effects. They are one row per guide x barcode x sample, with the
timepoint and the offset used in the count model.

## Reproducing the ADE1 red/white assay

`UNG1_KO.zip` holds the four plate photographs behind the *UNG1* editing-efficiency
result, with the segmentation overlays. `frozen/ung1_ko_colonies.csv` is the per-colony
call derived from them. To go from one to the other, install
TAIL
echo "[plate-quant]($(pinned plate-quant)) at the pinned commit and:"
cat <<'TAIL'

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
