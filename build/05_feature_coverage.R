#!/usr/bin/env Rscript
## Which feature loaders did not reach the rebuilt table?
##
## 04_explain_diffs.R split the 61 differing columns into two groups. One moves with
## the noncoding assignment rule and is intended. The other is uniformly "NA in ours,
## a value in shipped", which is not a disagreement about a number -- it is a join
## that produced nothing. This counts non-NA coverage per column over the SAME rows
## so the two cases cannot be confused.
## Reads the subset run's screened caches (06 inspects provean_screen.qs), so it
## must resolve the same tagged directory 01c wrote them to.
CACHE_TAG <- "subset2400"
source(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE),
                 value = TRUE)[1])), "_common.R"))

d  <- as.data.table(get_full_export_df(rq(file.path(OUT, "cbe_full_export_subset.qs"))))
sh <- as.data.table(get_full_export_df(rq(file.path(ROOT, "data", "cache", "cbe_full_export.qs"))))
d <- d[!is.na(gUID)]; sh <- sh[!is.na(gUID)]
shared <- intersect(names(d), names(sh))
mm <- merge(d[, ..shared], sh[, ..shared], by = "gUID", suffixes = c(".new", ".old"))
cons <- mm$CONSEQUENCE.new
coding <- cons %in% c("nonsynonymous", "stop_gained", "synonymous")

GROUPS <- list(
  mutfunc_sift  = c("sift_score","sift_deleterious","sift_median_ic"),
  mutfunc_foldx = c("exp_ddG","exp_pdb","mod_ddG","mod_pdb"),
  provean       = c("provean_score","provean_deleterious","provean_stop_proxy"),
  esm1b         = c("esm1b_total_llr","esm1b_mean_llr","esm1b_score_min","esm1b_n_mutations"),
  esm2          = c("esm_score","esm_total_llr","esm_mean_llr"),
  ospred        = c("OSpred"),
  tfbs          = c("tfbs_n_hits","tfbs_tf","tfbs_score_diff","has_tfbs_disruption"),
  alignment     = c("aa_entropy_overall","n_species_overall","phylop_mean","phylop_max"),
  guide_models  = c("guide_efficiency_score","good_guide","score_rs3")
)

say("%-24s %-28s %8s %8s %8s", "group", "column", "ours_n", "ship_n", "of")
for (gname in names(GROUPS)) {
  for (cc in GROUPS[[gname]]) {
    a <- mm[[paste0(cc, ".new")]]; b <- mm[[paste0(cc, ".old")]]
    if (is.null(a) && is.null(b)) { say("%-24s %-28s %8s %8s", gname, cc, "-", "ABSENT BOTH"); next }
    if (is.null(a)) { say("%-24s %-28s %8s %8d  (col absent in ours)", gname, cc, "-", sum(!is.na(b))); next }
    if (is.null(b)) { say("%-24s %-28s %8d %8s  (col absent in shipped)", gname, cc, sum(!is.na(a)), "-"); next }
    sel <- if (gname %in% c("tfbs")) cons %in% "noncoding" else if (gname %in% c("alignment","guide_models")) rep(TRUE, nrow(mm)) else coding
    say("%-24s %-28s %8d %8d %8d", gname, cc, sum(!is.na(a[sel])), sum(!is.na(b[sel])), sum(sel))
  }
}

say("\n--- is the loss one-directional? (rows where exactly one side is NA) ---")
for (cc in unlist(GROUPS)) {
  a <- mm[[paste0(cc, ".new")]]; b <- mm[[paste0(cc, ".old")]]
  if (is.null(a) || is.null(b)) next
  lost <- sum(is.na(a) & !is.na(b)); gained <- sum(!is.na(a) & is.na(b))
  if (lost || gained) say("%-28s lost %6d  gained %6d", cc, lost, gained)
}
