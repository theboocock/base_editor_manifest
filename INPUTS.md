# Inputs: every file the build reads that it does not make

This file lists everything `make screen`, `make main` and `make manuscript` read but do
not produce. For each input it records where the file came from and whether it can be
made again. Everything else is rebuilt by pinned code (see `manifest.tsv`).

Paths are relative to `2025_jan/` (`DATA_ROOT`) unless they say otherwise. The build sees
them through the symlink tree that `build/links.sh` makes. `data/yeast_ref` is itself a
symlink to `projects/all_yeast_alignment/align_avaliable_yeast_genomes_2022/data/VariantAnnotation/yeast_ref`,
which is not in git.

Classes:
- **D**: published data, downloaded.
- **M**: output of a model or tool we ran.
- **U**: upstream lab data whose producing step is not recorded.

Last audited 2026-11-17. Everything in this file goes to Zenodo alongside
`ms_final5/data/frozen` and `ms_final5/data/external`. That deposit is now specified
rather than planned: see [`ZENODO.md`](ZENODO.md) for what goes up and why, and
`deposit/files.tsv` for the file list `deposit/stage.sh` assembles (about 28 GB).

## 1. Sequencing counts

| Input | Class | Producer | Status |
|---|---|---|---|
| `data/{121725,042326,081626}_BE/*.tally.qs` (CBE, guide_depletion) | M | screenprep from FASTQ (SRA) | **Verified**: rebuilt from FASTQ 2026-11-12/13, identical |
| `data/081626_BE/CBE.umiCountTable.qs` | M | `tally$UMIs` (Josh's 081626_modeling.R) | Default `make glu_unfiltered` only; `make screen` reads the tally instead |

## 2. Array design

| Input | Class | Producer | Status |
|---|---|---|---|
| `data/arrays/BE_array_101624.qs` | M | crisprDesigner (pinned) | Upstream design object |
| `data/arrays/base_editor_random_feb9.RDS` | M | crisprDesigner | Random-guide (rguide) design |
| `data/twist_order_oct18.tsv` | M | the Twist order | As ordered |
| `yeastedit/inst/extdata/rguide_names.txt` | M | from the above | In git |

## 3. Variant annotation inputs (yeastannot / yeastedit loaders)

Model outputs marked "proteome-wide" do not depend on the guide set. Those marked
"screen universe" were scored on the designed variants, so they must be rerun if the
array changes.

| Columns | Input | Class | Producer | Can it be regenerated? |
|---|---|---|---|---|
| sift_score, has_tfbs_disruption, tfbs_score_diff | `data/mutfunc/mutfunc_v2/{sift,tfbs}.tab.gz` | D | mutfunc v2 | Download |
| essential, orf_classification | `yeastannot/inst/extdata/{Essential_ORFs.txt,SGD_features.tab}` | D | SGD | In git |
| costanzo_* | `data/constanza_2021_gx/Costanzo_et_al_Data_File_1*.xlsx` | D | Costanzo et al. supplement | Download |
| gene_gal_2pct_log2_mean_fpkm | `data/gene_expr/gal/GSM381423{2,3,4}_*_FPKM.txt.gz` | D | GEO GSE131702 | Download (the download script is in gitignored `data/`) |
| phastcons_score | `data/yeast_ref/sacCer3.phastCons7way.bw` | D | UCSC sacCer3 7-way | Download |
| has_strict_domain_hit | `data/interpro/yeast_uniprot_domains.tsv` | D | UniProt REST UP000002311, `yeastannot/tools/uniprot_domains/01_download.sh` | **Release 2026_01** (28-Jan-2026), from the 2026-04-06 download date. The REST endpoint serves only the current release, so a re-run gets today's and the script records which; the deposited file is the record |
| ppi_* | `data/biogrid/biogrid_yeast.tab3.tsv` | D | BioGRID, `yeastannot/tools/biogrid/01_download.sh` | **Release 5.0.257**, pinned and verified: the yeast file in that release's archive is byte-identical to the shipped copy |
| esm1b_mean_llr, esm1b_score_min, gene_esm1b_* | `results/esm1b/esm1b_proteome_scan.tsv` (2.0 GB) | M | `tools/esm1b/02_score_proteome_scan.sh` (2025_jan) | GPU (24 GB), fair-esm. Proteome-wide |
| esm_score_min | `results/esm2/esm2_proteome_scan.tsv` (2.0 GB) | M | `tools/esm2/05_score_proteome_scan.{py,sh}` (2025_jan) | GPU, conda `esmfold`. Proteome-wide |
| rsa, secondary_structure | `results/rsa/af2_rsa.tsv` | M | `tools/alphafold_rsa/01_compute_rsa.py` (DSSP on AlphaFold PDBs) | Cheap |
| *_overall alignment features | `results/yeast_alignments/yeast_alignment_profiles_overall.qs` | M | `tools/yeast_alignments/02-07` (Y1000+ OrthoFinder, MAFFT) | CPU; the OrthoFinder tables sit in the ungitted yeast_ref tree |
| foldx_ddg | `results/foldx/foldx_ddg_all.tsv` | M | `tools/foldx/01-06` (2025_jan) | Licensed FoldX, AlphaFold PDBs, Hoffman2 array. Screen universe |
| evo2_delta_score | `results/evo2/variants_scored.csv` | M | `tools/evo2/01-05` (2025_jan) | evo2_7b, about 120 H200 GPU-hours. Screen universe |
| codonfm_delta_score | `results/codonfm/codonfm_synonymous_scores.tsv` | M | `tools/codonfm/score_synonymous_variants.py` (2025_jan; vendored model untracked) | GPU. Screen universe |
| forecast_be_score | `data/forecast_be/forecast_be_scores_cbe.csv` | M | `tools/forecast_be` (2025_jan; vendored FORECasT-BE untracked) | Given FORECasT-BE. Screen universe |
| provean_score_min | `data/provean/provean_scores.RDS` | U/M | `tools/formatAA_for_provean.R`, run on Bloom-lab servers | **Partly**: hard-coded server paths, needs BLAST nr. The step from the 2023 copy (151 MB, in yeast_ref) to this one (106 MB) is not recorded |
| phylop_score | `data/variant_annotations/phyloP_332.RDS` | U | Computed by a collaborator (332-species phyloP); crisprDesigner reads it too | Not ours to rerun. Deposit the file and cite the collaborator |
| AC, AN, MAF, in_yeast_population* | `data/yeast_population/af.txt` | M | `inputs/population.sh`: bcftools norm, rename, query on the 3,039-isolate SNP matrix | Yes, CPU. Recovered 2026-11-17 from the VCF headers; chr I reproduced byte for byte |
| n_syn, n_nonsyn (gene_pnps) | `data/yeast_population/variant_effect_output.txt` (4.0 GB) | M | `inputs/population.sh`: VEP 115.2 `--cache --everything`, 2026-01-28 | Yes, about 2 h with the VEP cache. Command from VEP's own summary.html |
| OSpred | `yeastedit/data/cache/ospred_scores.qs` (symlink to 2025_jan cache) | M | base values from `BE_array_101624.qs`; the rest from `data/ospred/llassoBE.RDS` via `tools/ospred/01_score_guides.R` (2025_jan) | Partly. Not used by the paper |
| pwm_* (not in the paper) | `yeastannot/data/cache/pwm_delta_{snv,mnv}.qs`, `pwm_thresholds.qs` | M | yeastannot `build_pwm_delta_*`; driver `2025_jan/tools/pwm_delta/01_build_pwm_delta.R` | Code in yeastannot; driver in 2025_jan |

The other reference caches (`yeast_var_annot_*`, `gene_pnps`, `ng_site_counts`,
`esm*_proteome_scan_gene_stat`) are rebuilt by yeastannot code from the inputs above
whenever they are missing.

## 4. Read directly by ms_final5/freeze

| freeze | Input | Class | Status |
|---|---|---|---|
| 02 | `data/yeast_ref/S288C_reference_genome_R64-5-1_20240529` | D | SGD R64-5-1 |
| 05 | `data/3000/output_multi_allelic.vcf.gz` (symlink into `projects/3000`) | D | 1011/3000 genomes VCF |
| 06 | `results/rnafold_ncrna/ncrna_fold_scores.tsv` | M | `tools/rnafold_ncrna/02_score_ncrna_fold.py` (2025_jan) |
| 08 | `results/08_plate_imaging/UNG1_KO/colonies_classified.csv` | M | plate-quant (pinned) on the plate images |
| 10 | `data/foldx/uniprot_orf_map.tsv`, `data/interpro/yeast_uniprot_domains.tsv` | D | UniProt |

Download releases pinned 2026-11-19: BioGRID 5.0.257 (confirmed by checksum against
that release's archive) and UniProt 2026_01. Both download scripts moved out of the
unpinned 2025_jan into `yeastannot/tools/`, with the checksums in them.

freeze/04's two tables are built since 2026-11-18: `offtarget_load.qs` by `make
offtarget-load` (`yeastedit/tools/offtarget_load/01_scan.R`; its original July script
was lost, the scan was reconstructed and checked against the shipped table) and
`cbe_gene_stat_joint.qs` by `build/02_callset.R`.

## Open gaps, worst first

1. **phyloP_332.RDS** was made by a collaborator: add their name and method for the
   Methods and the Zenodo record. (af.txt and the VEP table: done, `inputs/population.sh`.)
2. **provean_scores.RDS**: the processing step between the 2023 and 2026 files is unknown.
3. **Model-run scripts** (ESM1b/2, FoldX, Evo2, CodonFM, FORECasT-BE, RSA, alignments)
   are tracked only in the unpinned 2025_jan repo. Move each into a pinned repo (for
   example `yeastannot/tools/`), as was done for the CRISPR scores, even where rerunning
   is impractical.
