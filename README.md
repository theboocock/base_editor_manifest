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

`bootstrap.sh` clones the six pinned components and checks each out at its recorded
SHA, about 194 MB. If a component is missing or a SHA is not in its remote it stops,
rather than falling back to the branch tip.

## The environment (`containers/`)

The manifest answers *which code*. `containers/baseeditor.def` answers *which
environment* — one Apptainer image with the whole pipeline's dependencies installed:
R 4.5.2 and the R packages `ms_final5/requirements.txt` names, the three read tools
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

Tier 1 is the paper's own data -- the frozen tables, the external inputs, the
per-sample count tables and the container image -- 16 files and 4.0 GB. Tiers 2-4 are
archival and optional. [`ZENODO.md`](ZENODO.md) says what each holds;
`deposit/stage.sh` assembles it and `deposit/make_readme.sh` writes the record's own
README from `manifest.tsv`.

```sh
deposit/stage.sh --tier 1 /scratch/zenodo           # symlinks, instant, shows the shape
deposit/stage.sh --tier 1 --copy --zip /scratch/zenodo   # what you upload
deposit/stage.sh --checksums                        # rewrite CHECKSUMS
```

The staging directory is remembered in `deposit/.staging_path` after the first run, so
later commands take no path. A path outside it is refused unless you pass `--restage`,
which moves the record.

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
   data/frozen/             18 files, 186 MB — ships with the paper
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
  installs both from GitHub at pinned commits; its README carries the refs.
- **plate-quant** does the colony red/white classification behind figure 3B.

## What this does not pin

**Code only.** Three things a clone will not give you:

| | where |
|---|---|
| FASTQs | hoffman2 — `/data0/yeast/shen/bcls{20,22,25}/out/` |
| read-level `.R1.fst`, tallies | ~136 GB, local disks, see `screenprep/data/README.md` |
| `ms_final5/data/frozen/` | 186 MB, on Zenodo with the rest of the deposit |

So `bootstrap.sh` reproduces the *code*, not a run.

## Known gaps

- **`2025_jan` has uncommitted work** — nine modified files under `R/` and `man/`,
  plus untracked paths. It has no row in `manifest.tsv`, so `verify.sh` never visits
  it; the SHA recorded in that file's header does not fully describe the tree it names.
- **`crisprDesigner` cannot currently rebuild the array it designed.**
  `inst/original_scripts/crisprBEditorDesigner.R:335` writes `BE_array_101624.qs`;
  the packaged rewrite, `inst/scripts/design_base_editor_arrays.R`, stops at the
  filtered CBE/ABE tables and never assembles the final array.
- **`screenprep`'s 081626 starcode parameters were not recorded** — they were carried
  over from sibling batches, then confirmed by re-running that batch from FASTQ
  (`identical()` merged tally). All three configs are `verified: true`.
- **`ampliconParser` is Josh Bloom's.** It is used from a private fork,
  `theboocock/ampliconParser`, branch `be-manuscript` at the pinned SHA, and pinned in
  `screenprep/DESCRIPTION` too. The fork is not checked out here, so `verify.sh` does not
  check it.
