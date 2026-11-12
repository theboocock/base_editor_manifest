#!/usr/bin/env Rscript
## DESIGN ARM, on a subset. Same code path as 01_design_arm.R, N guides instead
## of 482,717, so a failure surfaces in minutes rather than hours.
##
## This exercises the two halves that matter: yeastannot's annotator
## (predictCoding + the noncoding classifier) and the feature joins that read the
## 42 GB. What it does NOT exercise is scale, so a pass here means "the code and
## the data paths work", not "the full build completes".
## A SUBSET DRIVER TAGS ITS CACHES. The screened caches this run writes are
## PROVEAN/SIFT/ESM restricted to 2,400 guides. Left in the shared directory
## they would be reused by the next full build, which is_cache_stale() cannot
## detect because it only compares against the static source files.
CACHE_TAG <- "subset2400"
source(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE),
                 value = TRUE)[1])), "_common.R"))

args <- commandArgs(trailingOnly = TRUE)
N    <- as.integer(if ("--n" %in% args) args[match("--n", args) + 1] else 2000)
say("design arm SUBSET: %d guides", N)
say("cache: %s", getOption("yeastannot.cache_dir"))
t0 <- Sys.time()

say("[1/3] guide table")
gt <- load_full_guide_table()
gt <- get_full_export_df(gt)
say("      %s guides in the full design", format(nrow(gt), big.mark = ","))
set.seed(1)
sub <- gt[sample(nrow(gt), min(N, nrow(gt))), , drop = FALSE]
say("      subset to %s", format(nrow(sub), big.mark = ","))

say("[2/3] annotate (yeastannot: predictCoding + noncoding classifier)")
need <- c("chr", "pos", "REF", "ALT", "gUID", "eUID", "guide")
for (n in setdiff(need, names(sub))) sub[[n]] <- NA_character_
ann <- annotated_be_coding(sub[, need], assignment = "cds")
d <- data.table::as.data.table(ann$df)
say("      %s rows | classes: %s", format(nrow(d), big.mark = ","),
    paste(sort(unique(stats::na.omit(d$CONSEQUENCE))), collapse = ", "))

say("[3/3] feature joins (the part that reads the 42 GB)")
## THE SCREENING LOADERS NEED THE VARIANT TABLE. load_esm1b(), load_mutfunc(),
## load_yeast_alignment_features() and load_synonymous_codon_scores() intersect a
## huge reference with YOUR variants; called bare they return a raw profile list
## or a 5-component list, not something joinable. The real builder passes
## full_table/df (callset_cbe_export_table.R:142,151) and so must this.
res <- list(); res_obj <- list()
reg <- function(nm, expr) {
  v <- tryCatch(expr, error = function(e) structure(list(), err = conditionMessage(e)))
  if (!is.null(attr(v, "err"))) { res[[nm]] <<- paste("FAIL:", substr(attr(v,"err"),1,44)) }
  else { res_obj[[nm]] <<- v
         res[[nm]] <<- if (is.null(v)) "NULL" else paste(format(NROW(v), big.mark=","), "rows/elems") }
  say("      %-26s %s", nm, res[[nm]])
}
fe <- ann                      # the annotated subset, the builder's `full_export`
reg("foldx",                    load_foldx())
reg("rsa",                      load_rsa())
reg("interpro",                 load_interpro())
reg("evo2",                     load_evo2())
reg("codonfm",                  load_codonfm())
reg("phylop",                   load_phylop())
reg("phastcons",                load_phastcons())
reg("sgd_orf_status",           load_sgd_orf_status())
reg("blosum",                   load_blosum())
reg("rnafold_mrna",             load_rnafold_mrna())
reg("esm",                      load_esm(full_table = fe))
reg("esm1b",                    load_esm1b(full_table = fe))
reg("provean",                  load_provean(full_table = fe))
reg("mutfunc",                  load_mutfunc(full_table = fe))
reg("codon_scores",             load_synonymous_codon_scores(full_table = fe))
reg("yeast_alignment_features", load_yeast_alignment_features(df = fe$df))

say("\nsubset design arm finished in %.1f min", as.numeric(Sys.time() - t0, units = "mins"))
ok <- !grepl("^FAIL", unlist(res))
say("loaders: %d ok, %d failed, %d NULL", sum(ok & !grepl("NULL", unlist(res))),
    sum(!ok), sum(grepl("NULL", unlist(res))))

## ── [4/4] THE JOINS, added 2026-10-21 ────────────────────────────────────────
## The block above only LOADS the references. That tests reachability and nothing
## else: the screening loaders (esm1b, esm, mutfunc, provean) either hit a cached
## screen or error, rather than doing the intersection that is their actual work.
## This runs join_full_cbe_annotations() on the subset so the joins execute, then
## compares the resulting columns against the shipped cbe_full_export for the same
## guides. That is the part that can be silently wrong.
say("\n[4/4] joining features onto the %s annotated variants", format(nrow(d), big.mark = ","))
tj <- Sys.time()
joined <- tryCatch(
  join_full_cbe_annotations(
    full_export              = ann,
    cache_path               = file.path(OUT, "subset_full_export.qs"),
    foldx                    = res_obj$foldx,
    rsa                      = res_obj$rsa,
    interpro                 = res_obj$interpro,
    evo2                     = res_obj$evo2,
    codonfm                  = res_obj$codonfm,
    codon_scores             = res_obj$codon_scores,
    rnafold_mrna             = res_obj$rnafold_mrna,
    esm_screen               = res_obj$esm,
    esm1b_screen             = res_obj$esm1b,
    phylop                   = res_obj$phylop,
    phastcons                = res_obj$phastcons,
    sgd_orf_status           = res_obj$sgd_orf_status,
    blosum_long              = res_obj$blosum,
    mutfunc                  = res_obj$mutfunc,
    provean                  = res_obj$provean,
    yeast_alignment_features = res_obj$yeast_alignment_features
  ),
  error = function(e) { say("  JOIN FAILED: %s", conditionMessage(e)); NULL })

if (!is.null(joined)) {
  jd <- data.table::as.data.table(get_full_export_df(joined))
  say("  joined: %s rows x %d columns in %.1f min", format(nrow(jd), big.mark = ","),
      ncol(jd), as.numeric(Sys.time() - tj, units = "mins"))

  ship_p <- file.path(ROOT, "data", "cache", "cbe_full_export.qs")
  if (file.exists(ship_p)) {
    sh <- data.table::as.data.table(get_full_export_df(qs2::qs_read(ship_p)))
    shared <- intersect(names(jd), names(sh))
    say("  shipped has %d columns; %d shared with ours", ncol(sh), length(shared))
    key <- if ("gUID" %in% shared) "gUID" else NULL
    if (!is.null(key)) {
      m <- merge(jd[, ..shared], sh[, ..shared], by = key, suffixes = c(".new", ".old"))
      say("  matched %s guides; comparing %d feature columns:",
          format(nrow(m), big.mark = ","), length(shared) - 1L)
      agree <- disagree <- 0L
      for (cc in setdiff(shared, key)) {
        a <- m[[paste0(cc, ".new")]]; b <- m[[paste0(cc, ".old")]]
        if (is.list(a) || is.list(b)) next
        same <- isTRUE(all.equal(a, b, tolerance = 1e-8))
        if (same) agree <- agree + 1L else {
          disagree <- disagree + 1L
          if (disagree <= 6) say("      DIFFERS: %s", cc)
        }
      }
      say("  columns identical: %d | differing: %d", agree, disagree)
    }
  }
}
