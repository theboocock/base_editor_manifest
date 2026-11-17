#!/usr/bin/env Rscript
## DESIGN ARM: array -> variants -> annotation. No fitness anywhere in here.
##
## yeastedit maps each guide to the variant it installs; yeastannot annotates
## those variants (predictCoding for coding, the nearest-gene/noncoding
## classifier for the rest) and joins every feature. The result, cbe_full_export,
## is "the universe before the per-variant filter": one row per designed guide,
## fully annotated, with no estimate attached.
##
## RE-RUN WHEN THE GUIDE UNIVERSE CHANGES, not when you refit. See
## tools/RERUN_ANNOTATIONS_IF_GUIDE_UNIVERSE_CHANGES.md. This is hours; the screen
## arm is ~40 minutes and is independent of it.
##
## PROVEN AT FULL SCALE, 2026-10-22: 483,785 rows x 247 columns in 16 minutes,
## against a shipped export of 483,785 x 259. Identical guide universe (nothing
## on either side only), 202 of 244 shared columns byte-identical, and all 41
## that differ differ ONLY on noncoding rows -- zero coding rows differ in any
## column. That residue is the one deliberate change: distances are measured
## against CDS spans rather than gene bodies. The 16 shipped-only columns are the
## _narrow/_broad panels that were dropped in favour of 4 _overall ones.
##
## provean_stop_proxy agrees here and could not have agreed on a subset: it is a
## min() over the SCREENED set, so it is a function of how many other variants
## you assayed. See project-screened-features-not-per-variant. Verify with
## `make verify-design`.
source(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE),
                 value = TRUE)[1])), "_common.R"))

args <- commandArgs(trailingOnly = TRUE)
nthreads <- as.integer(if ("--nthreads" %in% args) args[match("--nthreads", args) + 1] else 1)
force    <- !("--use-cache" %in% args)
## The flag was parsed and then never used, so the Makefile's `--nthreads 16`
## did nothing at all. Spend it on data.table, which is where this arm's time
## goes: the feature joins run over the whole designed universe. Threading is
## safe here because the design arm does not fork -- the only mclapply in either
## package is in feat_pwm_delta.R, whose caches are reference-level and prebuilt.
data.table::setDTthreads(nthreads)

say("design arm: yeastedit + yeastannot, data root %s", ROOT)
say("cache: %s | %s", getOption("yeastannot.cache_dir"), getOption("yeastedit.cache_dir"))
t0 <- Sys.time()

say("[1/2] array manifest")
m <- load_array_manifest()
say("      %s twist rows | %d rguides | %s targeting | %d randomer rows",
    format(nrow(m$twist_order), big.mark = ","), length(m$rguides),
    format(length(m$targeting_guides), big.mark = ","), nrow(m$randomer_rows))

## Bystander counts are BUILT here since 2026-11-16, not linked from a hand-kept cache.
## Rebuilt 11-16 against the May 6 cache: the 16 count columns identical on all 482,717
## targeting guides; the cache's 75 extra rows were randomers the old code simulated
## on a "chromosome" named rndmer, and none reach a frozen table.
byst <- ye_cache("bystander_consequences.qs")
if (!file.exists(byst)) {
  say("[1b] bystander consequences -> %s", byst)
  invisible(build_bystander_consequences(path = byst))
}

say("[2/2] annotate the universe  (force_rebuild = %s)", force)
full <- load_cbe_full_export(
  cache_path       = file.path(OUT, "cbe_full_export.qs"),
  force_rebuild    = force,
  randomer_rows    = m$randomer_rows,
  rguides          = m$rguides,
  targeting_guides = m$targeting_guides
)
df <- get_full_export_df(full)
say("\ndesign arm done in %.0f min: %s rows, %d columns",
    as.numeric(Sys.time() - t0, units = "mins"), format(nrow(df), big.mark = ","), ncol(df))
say("wrote %s", file.path(OUT, "cbe_full_export.qs"))
