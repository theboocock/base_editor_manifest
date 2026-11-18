#!/usr/bin/env Rscript
## THE JOIN: design arm (annotated universe) x screen arm (per-guide fits) -> cbe_df.
##
## derive_cbe_tables_from_full() takes one argument from each arm, which is the
## clearest statement that this is not a linear pipeline.
##
## merge_experimental_data_into_full() joins on `guide`, and the filters
## downstream need two columns the screenfit meta deliberately does not carry,
## because they are annotation rather than model:
##   is_rguide    now free: screenfit derives the rguide whitelist itself
##   good_guide   from guide_depletion, statistic < -3
source(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE),
                 value = TRUE)[1])), "_common.R"))

FULL <- file.path(OUT, "cbe_full_export.qs")
META <- file.path(P, "screenfit", "results", "meta", "CBE_screen_meta.qs")
RGL  <- file.path(P, "screenfit", "results", "rguides_only.csv")
GDR  <- file.path(OUT, "guide_depletion_raw.qs")       # build/00_guide_efficiency.R
for (f in c(FULL, META, RGL, GDR))
  if (!file.exists(f)) stop("missing input: ", f, "\n  run `make screen` and `make design` first", call. = FALSE)

say("loading design arm: %s", basename(FULL));  full <- rq(FULL)
say("loading screen arm: %s", basename(META));  meta <- as.data.table(rq(META))

## rebuild the two annotation columns the join needs
rg <- fread(RGL)$guide
meta[, is_rguide := guide %chin% rg]
## From this build's guide-efficiency step, not 2025_jan's cache (until 2026-11-16).
gd_raw <- rq(GDR)
gd <- as.data.table(gd_raw)[, .(guide, good_guide)]
meta <- merge(meta, gd, by = "guide", all.x = TRUE)
## LEAVE THE UNMATCHED ONES NA. This used to coerce them to FALSE, which was the
## only coding-row disagreement left in the callset: 119 rows, every one of them
## ours FALSE against shipped NA, and every one a guide absent from
## guide_depletion.qs altogether. good_guide means "statistic < -3", so a guide
## with no depletion record has no truth value rather than a false one.
## Filtering is unaffected (data.table drops NA from `i`); counting is not.
say("screen stats: %s guides | %d rguides | %s good_guide | %d with no depletion record",
    format(nrow(meta), big.mark = ","), sum(meta$is_rguide),
    format(sum(meta$good_guide, na.rm = TRUE), big.mark = ","), sum(is.na(meta$good_guide)))

tables <- derive_cbe_tables_from_full(full_export = full, screen_stats = as.data.frame(meta))
cbe_df <- mark_variant_representative(tables$cbe_df)

qs2::qs_save(cbe_df, file.path(OUT, "cbe_df.qs"))
say("\nwrote %s: %s rows", file.path(OUT, "cbe_df.qs"), format(nrow(cbe_df), big.mark = ","))
## rguide_df: the control guides with an estimate, the other table
## derive_cbe_tables_from_full() returns. ms_final5/freeze/01 freezes it from here; until
## 2026-11-17 it took 2025_jan's session cache (data/cache/rguide_df.qs).
qs2::qs_save(tables$rguide_df, file.path(OUT, "rguide_df.qs"))
say("wrote %s: %s rows", file.path(OUT, "rguide_df.qs"), format(nrow(tables$rguide_df), big.mark = ","))

## guide_depletion.qs, as 2025_jan's load_data.R made it: the depletion table plus the
## guide-level prediction columns of the design arm
## (enrich_guide_depletion_with_predictions(), 2025_jan/R/load_guide_depletion.R).
## ms_final5/freeze/01 freezes it from here.
PRED_COLS <- c("guide_efficiency_score", "guide_predicted_efficient", "guide_is_efficient",
               "forecast_be_score", "OSpred", "spacer_mfe", "guide_pam_mfe",
               "spacer_scaffold_mfe", "score_rs1", "score_rs3", "score_rater", "rs1", "rs2",
               "deephf", "azimuth", "crisprscan", "vanderhoff")
gcols <- intersect(names(full$df), PRED_COLS)
gscores <- dplyr::distinct(full$df, guide, dplyr::across(dplyr::all_of(gcols)))
guide_depletion <- dplyr::left_join(dplyr::select(gd_raw, -dplyr::any_of(gcols)),
                                    gscores, by = "guide")
qs2::qs_save(guide_depletion, file.path(OUT, "guide_depletion.qs"))
say("wrote %s: %s rows, %d prediction columns", file.path(OUT, "guide_depletion.qs"),
    format(nrow(guide_depletion), big.mark = ","), length(gcols))

## cbe_gene_stat_joint: the joint fixed-effect gene score that ms_final5's two
## 09_gof_biology scripts read (not the reported, class-balanced score). Representative
## guide per variant, missense + stop, a per-gene fixed effect and a class baseline, no
## editing covariates, inverse-variance weighted. This is the recipe of
## 2025_jan/ms_final3/_scaffolds/gene_score.R, which wrote cbe_gene_stat_joint_ms3.qs;
## ported here 2026-11-18 (matches that file within 1e-8 on all 5,947 genes).
gd <- as.data.table(cbe_df)[is_variant_rep == TRUE][
  CONSEQUENCE %in% c("nonsynonymous", "stop_gained") &
  !is.na(estimate) & !is.na(std.error) & std.error > 0 & !is.na(GENEID) &
  !is.na(forecast_be_score) & !is.na(bases.edited)]
gmeta <- gd[, .(alias = data.table::first(stats::na.omit(ALIAS)),
                essential = data.table::first(essential)), by = GENEID]
gs <- as.data.table(fit_gene_level_with_controls(
  gd, gene_col = "GENEID", response_col = "estimate", se_col = "std.error",
  class_col = "CONSEQUENCE", covariates = FALSE, min_n_per_gene = 2L, weighted = TRUE))
gs[, padj := stats::p.adjust(p, "BH")]
gs <- merge(gs, gmeta, by = "GENEID", all.x = TRUE)
qs2::qs_save(gs, file.path(OUT, "cbe_gene_stat_joint.qs"))
say("wrote %s: %s genes, %d at padj < 0.05", file.path(OUT, "cbe_gene_stat_joint.qs"),
    format(nrow(gs), big.mark = ","), sum(gs$padj < 0.05, na.rm = TRUE))

## strict comparison against the shipped callset
ship <- file.path(ROOT, "data", "cache", "cbe_df.qs")
if (file.exists(ship)) {
  s <- as.data.table(rq(ship))
  say("\nvs shipped cbe_df:")
  say("  rows      mine %s  shipped %s", format(nrow(cbe_df), big.mark=","), format(nrow(s), big.mark=","))
  say("  columns   mine %d  shipped %d  (shared %d)", ncol(cbe_df), ncol(s),
      length(intersect(names(cbe_df), names(s))))
  if (all(c("gUID","estimate") %in% names(cbe_df)) && all(c("gUID","estimate") %in% names(s))) {
    j <- merge(cbe_df[, .(gUID, a = estimate)], s[, .(gUID, b = estimate)], by = "gUID")
    say("  matched   %s   max |d estimate| %.3g", format(nrow(j), big.mark=","),
        max(abs(j$a - j$b), na.rm = TRUE))
  }
}
