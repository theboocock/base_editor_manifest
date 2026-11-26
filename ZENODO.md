# The Zenodo deposit

What goes with the paper, why, and how to assemble it.

Three archives hold this project between them, and they divide cleanly:

| | holds | where |
|---|---|---|
| **SRA** | the raw reads | BioProject `PRJNA1560237`, 17 runs, held until 2027-09-24 |
| **GitHub** | the code | nine repositories, pinned by `manifest.tsv` |
| **Zenodo** | everything neither of those can take | this file |

Zenodo's share is the data that is neither raw reads nor code: the frozen tables the
manuscript reads, the model outputs that cannot be cheaply recomputed, the tallies that
bridge the reads to the fits, and the container image.

```sh
deposit/stage.sh --tier 1 /scratch/zenodo       # look at the shape of it (symlinks, instant)
deposit/stage.sh --copy   /scratch/zenodo       # the real thing, ~28 GB
deposit/stage.sh --checksums /scratch/zenodo    # SHA-256 for every file
```

`deposit/files.tsv` is the list; `deposit/stage.sh` reads it and stages the tree. A path
in the list that does not exist stops the run, because a deposit missing a file nobody
noticed is worse than one that was never assembled.

## The four tiers

**Tier 1 — the manuscript's own data (231 MB).** `ms_final5/data/frozen/` (18 tables)
and `ms_final5/data/external/`. With these plus the repositories, a reader re-runs every
analysis and figure in the paper without touching the upstream pipeline. *If only one
tier is deposited, it is this one* — it is small, it is citable, and it is the tier that
makes the paper's claims checkable.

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
121725's `guide_depletion.tally.qs` and 081626's `CBE.umiCountTable.qs`. These bridge
SRA to the fits: the FASTQ → tally step is pinned code (`screenprep`), verified by
rebuilding all three batches from the FASTQs in November 2026, but it is not cheap, and
a reader who wants to start from counts rather than reads should not have to redo it.

**Tier 4 — the environment (2.8 GB).** `containers/baseeditor.sif`. Deliberately
gitignored: the recipe (`containers/baseeditor.def`) belongs in git, the built image
belongs here. The recipe pins the base image by digest, so the image can be rebuilt —
but a built artifact with a hash is what "reproducible" means to someone five years out.

**Total: about 28 GB**, which should fit one Zenodo record — confirm the per-record limit
is still 50 GB before starting. If you would rather split it, the natural seam is tier 1
on its own (small, citable, the thing the paper's data-availability statement points at)
with tiers 2–4 as a second record.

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

## Two things to settle before depositing

1. **`phyloP_332.RDS` needs attribution.** It was computed by a collaborator
   (332-species phyloP) and both the Methods and this record need their name and method.
   It is in the staged tree, but it should not go up anonymously.
2. **`provean_scores.RDS` has an unrecorded step.** The processing between the 2023 copy
   (151 MB, in the `yeast_ref` tree) and this one (106 MB) is not written down anywhere,
   so the deposit would carry a file we cannot fully describe. Either reconstruct the
   step or say plainly in the record that it is unrecorded.

Neither blocks tiers 1, 3 or 4.

## After the DOIs exist

The manuscript's data-availability statement is still a draft and names no DOI. Once
Zenodo issues them, the statement needs the DOI(s), the repository URLs (the nine
component repos are private today and must be made public or mirrored), and the SRA
accession, which is already there. `ms_final5/data/external/` is gitignored, so the
deposit is the only public copy of it.
