#!/usr/bin/env bash
# Make the symlink tree the build drivers read through (build/data, build/results).
#
# yeastannot and yeastedit still resolve some inputs by RELATIVE path
# ("data/CBE_GUIDES/...", "results/esm1b/..."), so the drivers run with build/ as the
# working directory and these links stand in for 2025_jan's data/ and results/. The
# links are a property of the machine, so they are made here and git-ignored.
#
#     build/links.sh              links against ../../2025_jan
#     DATA_ROOT=/x build/links.sh links against /x
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
DATA_ROOT="${DATA_ROOT:-$ROOT/2025_jan}"

DATA=(121725_BE 3000 arrays biogrid bloom CBE_GUIDES constanza_2021_gx esm forecast_be
      gene_expr interpro mutfunc ospred provean svscore twist_order_oct18.tsv
      variant_annotations yeast_population yeast_ref yetfasco)
RESULTS=(codonfm esm1b esm2 evo2 foldx rnafold_guide rnafold_mrna rsa yeast_alignments)

mkdir -p "$HERE/data" "$HERE/results"
miss=0
link() {  # link <target> <name>
  if [[ ! -e "$1" ]]; then echo "MISSING $1"; miss=1; return; fi
  ln -sfn "$1" "$2"
}
for d in "${DATA[@]}";    do link "$DATA_ROOT/data/$d"    "$HERE/data/$d"; done
for d in "${RESULTS[@]}"; do link "$DATA_ROOT/results/$d" "$HERE/results/$d"; done
# yeastannot's cache is read as data/cache by the design arm
link "$ROOT/yeastannot/data/cache" "$HERE/data/cache"
[[ $miss -eq 0 ]] && echo "links made under $HERE (data root $DATA_ROOT)" || { echo "some targets missing"; exit 1; }
