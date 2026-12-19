#!/usr/bin/env bash
# Run a pipeline step inside baseeditor.sif, against the folders already on this machine.
#
#     containers/run.sh make screen NTHREADS=16
#     containers/run.sh make main CACHE_TAG=container1
#     containers/run.sh make manuscript
#     containers/run.sh bash                      # a shell in the environment
#
# What is bound, and why not baked
#   $PROJECT  the projects root holding every component and 2025_jan. The components are
#             private repos pinned per commit by manifest.tsv; baking them would put a
#             deploy key in the image and pin it to one commit of each.
#   $DATA_ROOT  the data tree (hundreds of GB on this machine).
#   $SCRATCH    where clean runs are built.
#   $VEP_CACHE  optional; only inputs/population.sh needs it.
#
# The private R packages are installed here, not in the image. yeastannot, yeastedit and
# ampliconParser are pinned by commit, so installing them into a host library
# (containers/rlib) means the package version follows the pinned commit instead of the
# image's build date. First run installs them; --refresh reinstalls after a pin changes.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
MANIFEST_DIR=$(dirname "$HERE")
PROJECT=${PROJECT:-$(dirname "$MANIFEST_DIR")}
SIF=${SIF:-$HERE/baseeditor.sif}
DATA_ROOT=${DATA_ROOT:-$PROJECT/2025_jan}
SCRATCH=${SCRATCH:-/media/theboocock/scratch}
RLIB=$HERE/rlib
VEP_CACHE=${VEP_CACHE:-}

REFRESH=0
if [ "${1:-}" = "--refresh" ]; then REFRESH=1; shift; fi
[ $# -gt 0 ] || { sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 1; }

[ -f "$SIF" ] || { echo "no image at $SIF" >&2
                   echo "build it:  apptainer build $SIF $HERE/baseeditor.def" >&2; exit 1; }
mkdir -p "$RLIB"

BINDS=(-B "$PROJECT:/project" -B "$DATA_ROOT:/data")
[ -d "$SCRATCH" ]   && BINDS+=(-B "$SCRATCH:/scratch")
[ -n "$VEP_CACHE" ] && BINDS+=(-B "$VEP_CACHE:/vep")

## The environment every in-container call needs. Three of these exist because the tree
## locates things by absolute host path, which no bind can satisfy:
##
##   MS_FINAL5_PIPELINE  freeze/_pipeline_root.R otherwise reads freeze/.pipeline_root,
##                       whose single line is this machine's path to 2025_jan. The file is
##                       deliberately untracked -- the location is a property of the
##                       machine -- and the container is a different machine, so the env
##                       var (which takes precedence) is how it gets told.
##   MS_FINAL5_BUILD     freeze/04 and freeze/06 default it to
##                       file.path(dirname(PIPE), "base_editor_manifest/build/out"). With
##                       PIPE = /data that is dirname("/data") = "/", i.e.
##                       /base_editor_manifest/build/out, which does not exist. Naming it
##                       is not optional.
##   SCREENFIT_DATA_ROOT screenfit's own data root, same reason.
CENV=(--env R_LIBS_USER=/project/base_editor_manifest/containers/rlib
      --env SCREENFIT_DATA_ROOT=/data
      --env MS_FINAL5_PIPELINE=/data
      --env MS_FINAL5_BUILD=/project/base_editor_manifest/build/out
      --env MS5_PRIMER3=/project/base_editor_manifest/containers/pylib/bin/primer3-panel
      --env PYTHONPATH=/project/base_editor_manifest/containers/pylib/lib/python3.11/site-packages)

run_in() { apptainer exec "${BINDS[@]}" "${CENV[@]}" --pwd "$1" "$SIF" "${@:2}"; }

## ---- the three pinned private packages -------------------------------------------
## Installed when absent, or on --refresh. The commit each is installed from is printed,
## so a run's log says which version of the package was used -- the same thing
## manifest.tsv asserts for the source, checked here for what is actually loaded.
##
## Expected noise: `R CMD INSTALL yeastedit` warns "problem copying data/<x>: No such file
## or directory" for every entry in yeastedit/data that is a symlink to an absolute host
## path under 2025_jan (121725_BE, CBE_GUIDES, arrays, forecast_be, ospred, svscore,
## yeast_ref). Those paths do not exist inside the container -- the data root is bound at
## /data -- so file.copy cannot follow them. It does not matter: yeastedit contains no
## system.file() call, so the installed package never reads data/, and the only thing the
## build reads from there is data/cache, which is a real directory and not a symlink.
## Binding the project at its host path as well would silence the warnings and buy
## nothing, at the cost of a bind that only works on this machine.
for pkg in yeastannot yeastedit; do
  if [ $REFRESH -eq 1 ] || [ ! -d "$RLIB/$pkg" ]; then
    [ -d "$PROJECT/$pkg" ] || { echo "missing checkout: $PROJECT/$pkg" >&2; exit 1; }
    echo "[run.sh] installing $pkg from $(git -C "$PROJECT/$pkg" rev-parse --short HEAD)"
    run_in /project R CMD INSTALL --library=/project/base_editor_manifest/containers/rlib \
      "/project/$pkg"
  fi
done
## ampliconParser is only needed for the FASTQ stage, and its own clone is not a sibling
## of the others -- skip it quietly when it is not here, so an analysis-only run works on
## a machine that never had it.
if [ $REFRESH -eq 1 ] || [ ! -d "$RLIB/ampliconParser" ]; then
  AP=${AMPLICONPARSER:-$PROJECT/josh_github/amplicon_parsing_scripts/github/ampliconParser}
  if [ -d "$AP" ]; then
    echo "[run.sh] installing ampliconParser from $AP"
    echo "[run.sh]   NOTE: the shipped tallies came from a6eb3d3 (see screenprep/environment.yml);"
    echo "[run.sh]   this clone is at $(git -C "$AP" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
    apptainer exec "${BINDS[@]}" "${CENV[@]}" -B "$AP:/ampliconParser" \
      "$SIF" R CMD INSTALL --library=/project/base_editor_manifest/containers/rlib /ampliconParser
  fi
fi

## ---- primer3-panel, the one Python package that is also a pinned component --------
## It is an editable install on the host (ms_final5/environment.yml: "-e ../primer3_panel"),
## which cannot work against a read-only image: pip would have to write an egg-link into
## site-packages. Installing it into the host library instead keeps the image fixed and
## the package tracking the checkout, the same arrangement as the R packages above.
## analysis/11_validation_panel/02_primer_design.R reaches it through $MS5_PRIMER3.
PYLIB=$HERE/pylib
if [ $REFRESH -eq 1 ] || [ ! -x "$PYLIB/bin/primer3-panel" ]; then
  if [ -d "$PROJECT/primer3_panel" ]; then
    echo "[run.sh] installing primer3-panel from $PROJECT/primer3_panel"
    mkdir -p "$PYLIB"
    run_in /project /opt/envs/analysis/bin/pip install --no-cache-dir --no-deps \
      --prefix=/project/base_editor_manifest/containers/pylib /project/primer3_panel
  fi
fi

## ---- the step itself -----------------------------------------------------------
## Run from the manifest directory, which is where every make target expects to be, with
## DATA_ROOT pointing at the bind rather than at a host path the container cannot see.
## DATA_ROOT is appended for make only: `run.sh bash` or `run.sh Rscript ...` must not
## have a make variable assignment tacked onto its argument list.
ARGS=("$@")
[ "${1:-}" = "make" ] && ARGS+=("DATA_ROOT=/data")

echo "[run.sh] $(apptainer exec "$SIF" R --version | head -1) | image $(basename "$SIF")"
exec apptainer exec "${BINDS[@]}" "${CENV[@]}" \
  --pwd /project/base_editor_manifest \
  "$SIF" "${ARGS[@]}"
