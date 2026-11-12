#!/usr/bin/env Rscript
## DESIGN ARM via the REAL builder, on a subset INPUT.
##
## 01b_design_subset.R reimplemented load_cbe_full_export()'s middle by hand and
## got it wrong three times: it passed the wrong shape to the screening loaders,
## then passed a variant table that lacked aa_pos because the builder adds that
## between annotating and joining. Reconstructing a 250-line function from the
## outside is the wrong approach.
##
## This instead subsets the INPUT -- a 2,400-guide CBE_filtered.qs -- and runs the
## real function unmodified. Whatever it does internally is then exactly what the
## full build does, and the only difference is how many rows go in.
## A SUBSET DRIVER TAGS ITS CACHES. The screened caches this run writes are
## PROVEAN/SIFT/ESM restricted to 2,400 guides. Left in the shared directory
## they would be reused by the next full build, which is_cache_stale() cannot
## detect because it only compares against the static source files.
CACHE_TAG <- "subset2400"
source(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE),
                 value = TRUE)[1])), "_common.R"))

GUIDES <- file.path(OUT, "CBE_filtered_subset.qs")
if (!file.exists(GUIDES)) stop("build the subset design first: ", GUIDES)

say("design arm via the real builder, subset input")
say("cache: %s", getOption("yeastannot.cache_dir"))
t0 <- Sys.time()

m <- load_array_manifest()
say("manifest: %s twist | %d rguides", format(nrow(m$twist_order), big.mark=","), length(m$rguides))

## The guides_path hook already exists on load_full_cbe_export_table(), defined
## inside load_cbe_full_export() at callset_cbe_export_table.R:292. It is just not
## exposed on the outer function, so temporarily rebind the inner default.
full <- local({
  ns <- asNamespace("yeastedit")
  orig <- get("load_full_guide_table", envir = ns)
  patched <- function(guides_path = GUIDES, ...) orig(guides_path = GUIDES, ...)
  unlockBinding("load_full_guide_table", ns)
  assign("load_full_guide_table", patched, envir = ns)
  on.exit({ assign("load_full_guide_table", orig, envir = ns); lockBinding("load_full_guide_table", ns) })
  load_cbe_full_export(
    cache_path       = file.path(OUT, "cbe_full_export_subset.qs"),
    force_rebuild    = TRUE,
    randomer_rows    = m$randomer_rows,
    rguides          = m$rguides,
    targeting_guides = m$targeting_guides
  )
})

d <- data.table::as.data.table(get_full_export_df(full))
say("\nBUILT: %s rows x %d columns in %.1f min", format(nrow(d), big.mark=","), ncol(d),
    as.numeric(Sys.time()-t0, units="mins"))
say("classes: %s", paste(sort(unique(stats::na.omit(d$CONSEQUENCE))), collapse=", "))

## The comparison lives in 03_compare_subset.R. It used to be inline here and
## merged on gUID alone, which cross-products the 993 rguides (all gUID = NA)
## into 986,049 rows and dies in vecseq(). Keeping it separate also means the
## comparison can be re-run without repeating the build.
say("\ncompare with:  Rscript --vanilla 03_compare_subset.R")
