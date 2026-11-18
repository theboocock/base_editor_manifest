## Shared setup for the build drivers in base_editor_manifest/build/. These are the
## two steps that turn the pinned components into the manuscript's main table:
##   01_design_arm.R   guide array -> installed variant (yeastedit) -> annotation
##                     (yeastannot): cbe_full_export.qs
##   02_callset.R      design arm x screen fits (screenfit's meta): cbe_df.qs
## The rest of this directory are the checks that compared these against the 2025_jan
## build when the packages were split (moved here from the untracked baseeditor/pipeline/
## on 2026-11-11).
##
## The CODE comes from the sibling working copies the manifest pins (load_all on
## ../../yeastannot and ../../yeastedit -- run ../verify.sh first); the DATA still comes
## from 2025_jan through the symlink tree links.sh makes, because neither package has had
## its literal data paths repointed yet (SPLIT_PLAN.md step 6).
##
## P is the projects root that holds every component (two levels up from this file).
## BUILD is this directory. Both come from --file= when a driver is run; `Rscript -e`
## has no --file=, so fall back to this file's own location.
BUILD <- local({
  f <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(f)) dirname(sub("^--file=", "", f[1]))
       else if (!is.null(sys.frame(1)$ofile)) dirname(sys.frame(1)$ofile)
       else getwd()
  normalizePath(d, mustWork = TRUE)
})
P <- normalizePath(file.path(BUILD, "..", ".."), mustWork = TRUE)
ROOT <- Sys.getenv("SCREENFIT_DATA_ROOT", file.path(P, "2025_jan"))
## THE CWD MUST BE build/. The packages still carry relative default paths
## ("data/CBE_GUIDES/CBE_filtered.qs", "results/esm1b/..."), resolved against the
## working directory, and the symlink tree that satisfies them (links.sh) lives here.
## Pinning it means a driver behaves the same however it was invoked; relative outputs
## written from whatever cwd happened to be current is what once left stray
## pipeline/pipeline/ and pipeline/NA directories behind.
if (!dir.exists(file.path(BUILD, "data")))
  stop("build/data is missing: run build/links.sh first", call. = FALSE)
setwd(BUILD)
OUT  <- file.path(BUILD, "out")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
suppressWarnings(suppressMessages({
  devtools::load_all(file.path(P, "yeastannot"), quiet = TRUE)
  devtools::load_all(file.path(P, "yeastedit"),  quiet = TRUE)
  library(data.table)
}))
## The packages resolve their own data now (inst/extdata for the reference,
## the symlink tree for features), so the build does not have to stand in a package
## directory. Scope the cache per run: the default is one directory per user,
## which would let two variant sets overwrite each other's screened caches.
##
## ONE DIRECTORY EACH, AND THEY ARE NOT INTERCHANGEABLE. yeastannot caches variant
## annotations (a reference feature intersected with a variant set); yeastedit
## caches CRISPR artifacts keyed by gUID (bystander counts, guide efficiency
## flags, crisprScore output). Pointing both at one path is what silently dropped
## 23 columns from the callset on 2026-10-21: yeastedit went looking for its own
## data in yeastannot's directory, found none, and skipped the joins without
## failing.
##
## AND ONE DIRECTORY PER VARIANT SET, which is what CACHE_TAG is for. A screened
## cache is a reference feature intersected with the caller's variants, so it is
## only valid for the variant set that built it -- but is_cache_stale() compares
## it against its STATIC SOURCE (provean_scores.RDS, the mutfunc tsvs), which
## never changes. A screen built from 2,400 guides therefore reports "fresh"
## forever, and a later full-scale run reuses it verbatim: 357,350 guides
## annotated from a 941-row PROVEAN screen, succeeding in hours and silently
## wrong. On 2026-10-22 that state was live -- 26 of yeastannot's 35 caches and
## 14 of yeastedit's 17 were subset-scale, two of them empty.
##
## A driver that does not build the full universe sets CACHE_TAG before sourcing
## this file and gets its own directories. Untagged means the real thing.
CACHE_TAG <- if (exists("CACHE_TAG", inherits = FALSE)) CACHE_TAG else
  Sys.getenv("PIPELINE_CACHE_TAG", "")
##
## NOT EVERY CACHE IS VARIANT-SCOPED, and the ones that are not are the expensive
## ones. pwm_delta_snv.qs is 208 MB of per-site PWM deltas over the reference
## genome; yeast_var_annot_summary.qs is 96 MB. Those are keyed by genome
## position or by gene, identical whatever you assayed, and rebuilding them per
## tag would cost more than the tagging saves. They are linked into the tagged
## directory instead, so one copy on disk serves every tag. Anything NOT on this
## list is assumed variant-scoped and is rebuilt per tag, which is the safe
## default: a wrong rebuild costs time, a wrong reuse costs correctness.
REFERENCE_CACHES <- list(
  yeastannot = c("pwm_delta_mnv.qs", "pwm_delta_snv.qs", "pwm_thresholds.qs",
                 "yeast_var_annot_summary.qs", "yeast_var_annot_gene_summary.qs",
                 "gene_pnps.qs", "ng_site_counts.qs",
                 "esm1b_proteome_scan_gene_stat.qs", "esm2_proteome_scan_gene_stat.qs"),
  ## yeastedit's are keyed by the full guide array rather than by a variant set,
  ## so a subset run reuses them untouched and correctly. ospred_scores.qs is a
  ## symlink to the shipped copy: OSpred comes from an external model and
  ## load_ospred_scores() has no build path, so it is upstream data on the same
  ## footing as the data/ tree, not something this build regenerates.
  ## guide_efficiency_flags.csv is not here: build/00_guide_efficiency.R builds it into
  ## the tagged cache (2026-11-16).
  ## bystander_consequences.qs is built by 01_design_arm.R (2026-11-16).
  ## crispr_tool_scores.csv is not here either: `make crispr-scores` builds it into
  ## build/out, and it is linked from there (BUILT_INPUTS, 2026-11-17).
  yeastedit  = c("ospred_scores.qs")
)
## Built by an earlier make step into OUT and linked into the tagged cache, where the
## package looks for them.
BUILT_INPUTS <- list(yeastannot = character(0), yeastedit = c("crispr_tool_scores.csv"))
cache_dir_for <- function(pkg) {
  base <- file.path(P, pkg, "data", "cache")
  if (!nzchar(CACHE_TAG)) { dir.create(base, recursive = TRUE, showWarnings = FALSE); return(base) }
  d <- file.path(base, paste0("_tag_", CACHE_TAG))
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
  for (f in REFERENCE_CACHES[[pkg]]) {
    src <- file.path(base, f); dst <- file.path(d, f)
    if (file.exists(src) && !file.exists(dst)) file.symlink(src, dst)
  }
  for (f in BUILT_INPUTS[[pkg]]) {
    src <- file.path(OUT, f); dst <- file.path(d, f)
    if (file.exists(src) && !file.exists(dst)) file.symlink(src, dst)
  }
  ## yeastedit's reference caches are inputs to this build, not outputs of it. A
  ## missing one used to surface only as a warning mid-run ("bystander cache missing
  ## ... skipping the join") and the build wrote a cbe_df without those columns --
  ## which ms_final5's 06_syn_nonsyn_robustness.R would read, by grep(), as zero
  ## bystanders everywhere. A clean checkout has none (data/ is gitignored): link them
  ## in from a working copy's cache. Stop here rather than build a smaller table.
  if (pkg == "yeastedit") {
    need <- c(REFERENCE_CACHES[[pkg]], BUILT_INPUTS[[pkg]])
    miss <- need[!file.exists(file.path(d, need))]
    if (length(miss))
      stop("[build] yeastedit reference cache(s) missing from ", base, ": ",
           paste(miss, collapse = ", "),
           "\n  crispr_tool_scores.csv: run `make crispr-scores`; the others are inputs ",
           "to make main, not built by it: link them in from a working copy's ",
           "yeastedit/data/cache", call. = FALSE)
  }
  d
}
options(yeastannot.cache_dir = cache_dir_for("yeastannot"),
        yeastedit.cache_dir  = cache_dir_for("yeastedit"))
rq <- function(p) tryCatch(qs2::qs_read(p), error = function(e) qs::qread(p))
say <- function(...) message(sprintf(...))
