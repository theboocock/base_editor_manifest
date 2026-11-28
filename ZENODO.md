# The Zenodo deposit

What goes with the paper, why, and how to assemble it.

Three archives hold this project between them, and they divide cleanly:

| | holds | where |
|---|---|---|
| **SRA** | the raw reads | BioProject `PRJNA1560237`, 17 runs, held until 2027-09-24 |
| **GitHub** | the code | nine repositories, pinned by `manifest.tsv` |
| **Zenodo** | everything neither of those can take | this file |

**The deposit is tier 1: about 1.2 GB.** Tiers 2–4 are archival and optional, kept here
because the question of what else *could* go up is worth having answered.

Tier 1's scope is not a judgement call — the manuscript's own statement fixes it:

> Processed data, including **the per-sample guide and barcode count tables**, **the
> guide- and variant-level effect estimates**, and **the frozen inputs from which every
> figure, table and number in this paper is generated**, are deposited at Zenodo.

Three things named, three things deposited. Nothing else in the statement points at
Zenodo: the reads go to SRA, the code to GitHub.

```sh
deposit/stage.sh --tier 1 /scratch/zenodo                  # look at it (symlinks, instant)
deposit/stage.sh --tier 1 --copy --zip /scratch/zenodo     # what you upload
deposit/stage.sh --checksums /scratch/zenodo/upload        # SHA-256 for each
```

## What the upload actually is: six files

Tier 1 is 220 files, and a Zenodo record listing 220 files is one nobody can read. It is
also not *one* archive — that would make a reader who wants the 328 MB glucose arm
download 1.2 GB. `--zip` splits them the way the data already does: each staged
directory becomes one `.zip`, each staged file stays as it is.

| upload | | |
|---|---|---|
| `frozen.zip` | 176 MB | 18 tables, incl. the effect estimates |
| `external.zip` | 23 MB | 198 files: Sanger, wet-lab, plate-reader, PDB, published sources |
| `121725_BE_CBE_longdata.qs` | 230 MB | per-sample guide × barcode counts |
| `042326_BE_CBE_longdata.qs` | 249 MB | per-sample guide × barcode counts |
| `081626_BE_CBE_GLUafterGAL_long.qs` | 328 MB | glucose arm |
| `depletion_guide_depletion_longdata.qs` | 146 MB | guide-depletion arm |

The count tables are prefixed with their batch because the upload directory is flat and
their basenames are not unique — two batches both produce `CBE_longdata.qs`. The prefix
is also the only thing telling a reader which batch a file is, since a Zenodo listing
shows nothing but names.

**ZIP, not tar.gz**, because Zenodo previews a `.zip` in the browser: a reader sees the
file tree without downloading 176 MB to learn what is in it. Compression is secondary
and is not uniform — `external` goes 46 → 23 MB (153 of its files are Sanger `.ab1`
traces), `frozen` only 186 → 176 MB, because `.qs` is already zstd-compressed. The count
tables are left loose for that same reason: zipping them would gain nothing and hide
their names.

`deposit/files.tsv` is the list; `deposit/stage.sh` reads it and stages the tree. A path
in the list that does not exist stops the run, because a deposit missing a file nobody
noticed is worse than one that was never assembled.

## Tier 1 — the deposit (1.2 GB)

| | | |
|---|---|---|
| `ms_final5/data/frozen/` | 186 MB | the 18 tables every analysis and figure reads, including the guide- and variant-level effect estimates |
| `ms_final5/data/external/` | 45 MB | wet-lab, Sanger, plate-reader, PDB and published-source inputs |
| the four `*_long*.qs` | 953 MB | the per-sample guide and barcode count tables |
| `UNG1_KO.zip` | 24 MB | the ADE1 red/white plate images and segmentation overlays |

With these plus the repositories, a reader re-runs every analysis and figure in the
paper without touching the upstream pipeline.

**The count tables are the longdata, not the tallies**, and the distinction is worth
getting right. The longdata is gRNA × barcode × sample × count with timepoint and
offset — 353,268 guides for 121725 — which is precisely what "per-sample guide and
barcode count tables" names. The tally objects in tier 3 are 14 GB rather than 1 GB
because they additionally carry read-level data that nothing downstream reads. The
small file is the better answer to the sentence, not a compromise on it.

**The plate images are in because the call alone is not checkable.** `data/frozen/`
carries `ung1_ko_colonies.csv`, the per-colony red/white classification behind the
88.5%-vs-17.2% claim, but a reader given only that can re-read the answer, not test it.
With the four plates, the pinned `plate-quant` reproduces it: verified 2026-11-27,
segmentation exact on all four (748/1070/978/1154), the published threshold exact
(pooled glucose mean -10.05, +3 SD = -6.62), and red calls within one colony per
galactose plate.

The earlier iPhone set of the same assay (2026-09-26) is deliberately **not** deposited.
It is a genuine independent replication and it agrees -- 74.0% vs 10.2% against the rig's
88.5% vs 17.2%, near-zero glucose controls in both -- but the paper reports the rig, and
a record containing an experiment the paper never mentions raises a question it does not
answer.

One to note: `ms_final5/data/external/` is gitignored, so after publication the deposit
is its only public copy.

## Tiers 2–4 — archival, not required by the paper

**Tier 2 — the inputs that rebuild the frozen tier (11 GB).** Everything in
[`INPUTS.md`](INPUTS.md). Six files are most of the bulk: the ESM1b and ESM2 proteome
scans (2.0 GB each), the VEP output (4.0 GB), CodonFM (427 MB), the alignment profiles
(357 MB) and mutfunc v2 (994 MB).

This tier exists because most of it cannot be made again. Evo2 was about 120 H200
GPU-hours; FoldX needs a licence; phyloP came from a collaborator and is not ours to
rerun. And for the two pinned downloads the deposited file *is* the record: UniProt's
REST endpoint serves only the current release, so re-running the download script in 2027
returns that year's release and not the 2026_01 the paper used. BioGRID 5.0.257 is
pinned by checksum against that release's archive, which is the stronger case — but the
file is deposited for the same reason.

**Tier 3 — the tallies (14 GB).** `CBE.tally.qs` for all three batches, plus
121725's `guide_depletion.tally.qs` and 081626's `CBE.umiCountTable.qs`. These sit
between SRA and the tier 1 count tables. The FASTQ → tally step is pinned code
(`screenprep`), verified by rebuilding all three batches from the FASTQs in November
2026, so this tier is recomputable — just not quickly.

**Tier 4 — the environment (2.8 GB).** `containers/baseeditor.sif`. Deliberately
gitignored: the recipe (`containers/baseeditor.def`) belongs in git, the built image
belongs here. The recipe pins the base image by digest, so the image can be rebuilt —
but a built artifact with a hash is what "reproducible" means to someone five years out.

**Tiers 1–4 together are about 28 GB**, which should fit one Zenodo record if you ever
want all of it — confirm the per-record limit is still 50 GB before starting.

The case for depositing tier 2 some day is that most of it cannot be made again: the
GPU-hours, the FoldX licence, the collaborator's phyloP, and the two pinned downloads
whose releases are no longer retrievable. That is an argument for *backing it up*, which
is a separate problem from publishing it — none of it is needed to check the paper, and
a reader who wants to rebuild the frozen tier from scratch is better served by asking.

## What is deliberately not deposited

**`data/3000/output_multi_allelic.vcf.gz` (25 GB)** — the 1011/3000-genomes VCF. It is
published by someone else, so it is cited rather than redeposited, and depositing it
would nearly double the record. `freeze/05`'s header ends "After this runs, nothing here
needs it", and the one thing it produces, `population_zygosity.tsv`, is in tier 1.

**The read-level `.R1.fst` files and per-amplicon tallies (136 GB)** — intermediates
between the FASTQs and the tallies. The FASTQs are on SRA and the tallies are tier 3;
everything between them is pinned code.

**`data/ospred/` and the yeastannot `pwm_delta` caches** — `INPUTS.md` marks both "not
used by the paper".

## Two things to settle, both in tier 2 only

Neither blocks the tier 1 deposit.

1. **`phyloP_332.RDS` needs attribution.** It was computed by a collaborator
   (332-species phyloP) and both the Methods and any record carrying it need their name
   and method. It should not go up anonymously. Note the Methods attribution is owed
   regardless of whether the file is ever deposited.
2. **`provean_scores.RDS` has an unrecorded step.** The processing between the 2023 copy
   (151 MB, in the `yeast_ref` tree) and this one (106 MB) is not written down anywhere,
   so a deposit would carry a file we cannot fully describe.

## After the DOIs exist

The manuscript's data-availability statement is still a draft and names no DOI. Once
Zenodo issues them, the statement needs the data DOI, the code DOI (it promises both —
"All code is available on GitHub and archived at Zenodo"), and the repository URLs. The
nine component repositories are private today and have to be made public before any of
that sentence is true; the SRA accession is already in place, but its release is held
until 2027-09-24 and NCBI has to be told to release it on publication.
