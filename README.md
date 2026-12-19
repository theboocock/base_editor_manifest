# base_editor_manifest

Which commit of which repository the base-editor manuscript was built from.

Nine components went into this work, each with its own history. Six are pinned by
rows below; the other three are private, and `manifest.tsv` names them in its header
rather than giving them rows, so nothing generated from it carries a dead link.

This repository holds the two things none of them can: **which versions go
together**, and **the build that combines them** into the manuscript's main table.

```sh
./verify.sh                 # do the working copies match the manifest?
./verify.sh --update        # record where they actually are
./bootstrap.sh ~/scratch/be # clone the six pinned ones at those commits
make main CACHE_TAG=<tag>   # design arm + join -> build/out/cbe_df.qs
```

## The build (`build/`)

Two drivers, run from the pinned working copies:

| step | script | what it makes |
|---|---|---|
| design arm | `build/01_design_arm.R` | guide array → installed variant (`yeastedit`) → annotation (`yeastannot`): `cbe_full_export.qs` |
| join | `build/02_callset.R` | design arm × screen fits (`screenfit`'s meta): `cbe_df.qs` |

`ms_final5/freeze/01` freezes the paper's tables from `build/out/`. The other scripts in
`build/` are the checks that compared this build against the 2025_jan one when the
packages were split. `build/links.sh` makes the per-machine symlinks the packages still
need into 2025_jan's `data/` and `results/`. Set `CACHE_TAG` on any run that must not
reuse variant-level caches built by other code (see `build/_common.R`).

`bootstrap.sh` was last run end to end on 2026-11-10, when all nine still had rows:
**nine of nine** cloned and checked out at the pinned SHAs, 194 MB. It now clones the
six that remain. If a component is missing or a SHA is not in
its remote, it stops rather than falling back to the branch tip.

## The environment (`containers/`)

The manifest answers *which code*. `containers/baseeditor.def` answers *which
environment* — one Apptainer image with the whole pipeline's dependencies installed:
R 4.5.2 and the 48 packages `ms_final5/requirements.txt` names, the three read tools
`ampliconParser` shells out to, bcftools and VEP for the population inputs, and the
Python side (openpyxl, primer3-py, PyMOL).

```sh
cd containers && apptainer build baseeditor.sif baseeditor.def   # ~1 h, 2.9 GB
./run.sh make main CACHE_TAG=container1                          # against this machine's folders
./run.sh bash                                                    # a shell in the environment
```

`run.sh` binds the project root and `DATA_ROOT` rather than baking them in, so a
container run uses the folders already here. It also installs `yeastannot`, `yeastedit`,
`ampliconParser` and `primer3-panel` into a host library, because those are pinned *per
commit* by `manifest.tsv` — baking them would freeze the image to one commit of each and
put a deploy key in the build.

Two things the image is not. It is **not** a guarantee of identical numbers: a
container's BLAS differs from this machine's OpenBLAS, so compare a containerised run
with `all.equal(tolerance = 1e-8)`, not `cmp`. And it is **not** committed here —
`*.sif` is gitignored; the recipe is the artifact that belongs in git, the image belongs
in the Zenodo deposit.

## The deposit (`deposit/`)

The deposit is the paper's own data: the frozen tables, the external inputs and the
per-sample count tables, about 1.2 GB. Tiers 2-4 are archival and optional.
[`ZENODO.md`](ZENODO.md) says what and why; `deposit/stage.sh` assembles it.

```sh
deposit/stage.sh --tier 1 /scratch/zenodo           # symlinks, instant, shows the shape
deposit/stage.sh --tier 1 --copy /scratch/zenodo    # the real tree
```

## Why a manifest and not submodules

Submodules answer the same question and cost more: detached HEADs, a pointer-bump
commit in here every time any of them moves, and `--recursive` that people
forget. `2025_jan` already carries `plate_quant` as a submodule and the dirty-submodule
cleanup was its own small project.

A monorepo is worse again — the components have genuinely different lifecycles, and
`ampliconParser` is not ours to absorb.

This is the pattern already used inside the tree, made global: `ms_final5` vendors
`yeastannot` and `yeastedit` at pinned SHAs, and `screenprep` pins `ampliconParser` in
its `DESCRIPTION`.

## The chain

```
   FASTQ  (hoffman2: bcls20, bcls22, bcls25 — not in any repo)
     │
     │  screenprep          flash2 merge → regex parse → starcode → tally
     ▼
   .R1.fst, .tally.qs       ~136 GB, on disk only
     │
     │  screenfit           fepois(value ~ t, offset = off), HC3 sandwich,
     ▼                      then inverse-variance meta across the two screens
   per-guide estimate + std.error
     │
     │  2025_jan            caches, annotation, the exploratory tree
     ▼
   data/cache/*.qs
     │
     │  ms_final5/freeze/   crosses the boundary once
     ▼
   data/frozen/             18 files, 189 MB — ships with the paper
     │
     │  ms_final5           67 analysis scripts → figures → workbook → knit
     ▼
   manuscript
```

Off to one side, feeding in rather than following on:

- **crisprDesigner** designs the guide/repair-template array the screens use. It does
  not consume screen data. *(`yeastedit` consumes the designed array and recomputes
  the variants actually installed — it does not design anything.)*
- **yeastannot** and **yeastedit** are called by namespace from `ms_final5`, which
  also vendors both under `packages/` at the SHAs listed here.
- **plate-quant** does the colony red/white classification behind figure 3B.

## What this does not pin

**Code only.** Three things a clone will not give you:

| | where |
|---|---|
| FASTQs | hoffman2 — `/data0/yeast/shen/bcls{20,22,25}/out/` |
| read-level `.R1.fst`, tallies | ~136 GB, local disks, see `screenprep/data/README.md` |
| `ms_final5/data/frozen/` | 189 MB, distributed alongside the manuscript |

So `bootstrap.sh` reproduces the *code*, not a run. It answers "which code", which is
the question that previously had no answer anywhere.

## Known gaps, recorded rather than hidden

- **`2025_jan` has uncommitted work** — nine modified files under `R/` and `man/`,
  plus untracked paths. It has no row in `manifest.tsv`, so `verify.sh` never visits
  it; the SHA recorded in that file's header does not fully describe the tree it names.
- **`crisprDesigner` cannot currently rebuild the array it designed.**
  `inst/original_scripts/crisprBEditorDesigner.R:335` writes `BE_array_101624.qs`;
  the packaged rewrite, `inst/scripts/design_base_editor_arrays.R`, stops at the
  filtered CBE/ABE tables and never assembles the final array.
- **`screenprep`'s 081626 config is `verified: false`** — its starcode parameters were
  carried over from sibling batches, not recorded. And `verify_batch()` has never run
  for any batch, because that needs the FASTQs.
- **`ampliconParser` is Josh Bloom's.** It is used from a private fork,
  `theboocock/ampliconParser`, branch `be-manuscript` at the pinned SHA, and pinned in
  `screenprep/DESCRIPTION` too. The fork is not checked out here, so `verify.sh` does not
  check it.
