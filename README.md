# Reproducing the yeast base-editing study

To reproduce the manuscript, figures and tables, follow the
[manuscript README](https://github.com/theboocock/base_editor_ms_final5) and run
`Rscript run_all.R` with the processed analysis inputs from the
[Zenodo deposit](https://doi.org/10.5281/zenodo.24613840). Use this repository
to find the exact software revisions and trace how those inputs were built.
The deposited per-sample count tables support upstream guide-level refitting.

## Find a component

| Component | Role in the study |
| --- | --- |
| [screenprep](https://github.com/theboocock/screenprep) | Converts paired-end sequencing reads into counts for each guide and barcode. |
| [screenfit](https://github.com/theboocock/screenfit) | Estimates guide fitness effects and combines the two discovery screens. |
| [yeastedit](https://github.com/theboocock/yeastedit) | Maps the designed guides to predicted edits and calculates guide-level covariates. |
| [yeastannot](https://github.com/theboocock/yeastannot) | Annotates variants against the yeast reference genome. |
| [plate-quant](https://github.com/theboocock/plate-quant) | Counts colonies and classifies red and white colonies in plate photographs. |
| [primer3-panel](https://github.com/theboocock/primer3-panel) | Generates candidate primer pairs for the manuscript’s Sanger genotyping panel. |
| [ms_final5](https://github.com/theboocock/base_editor_ms_final5) | Produces the analyses, figures, supplementary workbook and manuscript. |

[manifest.tsv](manifest.tsv) records a commit for each of these seven repositories.
Its header also identifies three private sources: crisprDesigner produced the
guide array, ampliconParser supplied the read-parsing routines included in
screenprep, and the original 2025_jan pipeline supplied data and cached results.

## Check out the recorded versions

From this repository, give the bootstrap script a new directory. It clones the
seven components and checks out the recorded commits. The primer3-panel checkout is named
`primer3_panel` to match the manuscript’s Conda environment. It skips existing
checkouts in the destination.

```sh
./bootstrap.sh ~/scratch/base-editor-study
```

In a workspace with the component repositories alongside this one, use
`./verify.sh` to compare the working copies with the manifest.

## Trace the main screen table

The build brings together two inputs. The screen fits supply a growth estimate
and standard error for each guide. The guide array supplies its expected edit
and annotation. [build/02_callset.R](build/02_callset.R) joins them in
`build/out/cbe_df.qs`. The manuscript’s freeze scripts select the data used
for publication.

| Target | What it builds |
| --- | --- |
| `make screen` | Long-format counts from tallies, guide-level fits, combined discovery estimates, and glucose and depletion results. |
| `make main` | The annotated design, its join to existing screen fits, and off-target counts. |
| `make manuscript` | Frozen manuscript inputs from upstream results, followed by analyses, figures, workbook and rendered paper. |

These targets use the pipeline data tree and companion checkouts.
[INPUTS.md](INPUTS.md) lists the required files, their origins and which
ones can be regenerated. The [Makefile](Makefile) records the individual
steps. For a build that needs a separate variant cache, supply a distinct
`CACHE_TAG` to `make main`.

## Software environment and deposited files

The [Apptainer recipe](containers/baseeditor.def) defines the software
environment. [containers/run.sh](containers/run.sh) binds the local project
and data directories and installs companion packages from the host checkouts.
The Zenodo record includes the built image and its package list.

[ZENODO.md](ZENODO.md) describes the deposit tiers.
[deposit/files.tsv](deposit/files.tsv) lists the files staged for upload,
including the two supplementary Sanger trace archives. For the files and
placement instructions needed by a manuscript reader, see the
[manuscript README](https://github.com/theboocock/base_editor_ms_final5).

## Rebuilding from the original inputs

The packaged crisprDesigner script stops after filtering the CBE and ABE
tables. The original script assembled the final array, so the build starts
from the saved `BE_array_101624.qs`. The manifest records a revision for
the original 2025_jan pipeline, but its working tree also contained local
changes. [INPUTS.md](INPUTS.md) documents the provenance of the individual
inputs, including annotation and model outputs.

To prepare a deposit, `deposit/stage.sh --tier 1 /path/to/staging` stages
links for inspection. The `--copy --zip` options assemble uploadable files.
