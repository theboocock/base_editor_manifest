#!/usr/bin/env bash
# Run a pipeline step inside baseeditor.sif, against the folders already on this machine.
#
#     containers/run.sh make screen NTHREADS=16
#     containers/run.sh make main CACHE_TAG=container1
#     containers/run.sh make manuscript
#     containers/run.sh bash                      # a shell in the environment
#
# WHAT IS BOUND, AND WHY NOT BAKED
#   $PROJECT  the projects root holding every component and 2025_jan. The components are
#             private repos pinned per commit by manifest.tsv; baking them would put a
#             deploy key in the image and pin it to one commit of each.
#   $DATA_ROOT  the data tree (hundreds of GB on this machine).
#   $SCRATCH    where clean runs are built.
#   $VEP_CACHE  optional; only inputs/population.sh needs it.
#
# THE PRIVATE R PACKAGES ARE INSTALLED HERE, NOT IN THE IMAGE. yeastannot, yeastedit and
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

run_in() { apptainer exec "${BINDS[@]}" \
             --env R_LIBS_USER=/project/base_editor_manifest/containers/rlib \
             --env SCREENFIT_DATA_ROOT=/data \
             --pwd "$1" "$SIF" "${@:2}"; }

## ---- the three pinned private packages -------------------------------------------
## Installed when absent, or on --refresh. The commit each is installed from is printed,
## so a run's log says which version of the package was used -- the same thing
## manifest.tsv asserts for the source, checked here for what is actually loaded.
##
## EXPECTED NOISE: `R CMD INSTALL yeastedit` warns "problem copying data/<x>: No such file
## or directory" for every entry in yeastedit/data that is a symlink to an absolute HOST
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
    apptainer exec "${BINDS[@]}" -B "$AP:/ampliconParser" \
      --env R_LIBS_USER=/project/base_editor_manifest/containers/rlib \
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
exec apptainer exec "${BINDS[@]}" \
  --env R_LIBS_USER=/project/base_editor_manifest/containers/rlib \
  --env SCREENFIT_DATA_ROOT=/data \
  --env MS5_PRIMER3=/project/base_editor_manifest/containers/pylib/bin/primer3-panel \
  --env PYTHONPATH=/project/base_editor_manifest/containers/pylib/lib/python3.11/site-packages \
  --pwd /project/base_editor_manifest \
  "$SIF" "${ARGS[@]}"
