#!/usr/bin/env Rscript
## The last two coding-row differences: regression, or subset artifact?
##
## After the mutfunc cache fix and the yeastedit cache split, 40 of the 46 differing
## columns are confined to noncoding rows and are the cds assignment rule. Six
## differ on a coding row:
##   esm1b_*              4 rows   3 tiny ORFs absent from our esm1b scan
##   provean_stop_proxy  98 rows
##   any_overlap_is_essential 99 rows
##
## Both of the latter two are suspected to be data-dependent rather than wrong:
## they are computed from whatever else is in the table, so a 2,400-guide subset
## answers them differently from the full 483,785-row build. If that is right they
## are not a port regression and will agree at scale. This checks it.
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

## ---- 1. any_overlap_is_essential -------------------------------------------
## join_gene_overlap_meta() derives its essential-gene universe from the rows it
## was handed:  essential_genes <- df %>% filter(essential) %>% pull(model_gene_id)
## so the flag is a function of the whole table, not of the variant. Test: are the
## overlapping genes that the shipped build called essential simply absent from
## our 2,400-guide subset?
say("=== any_overlap_is_essential ===")
i <- which(mm$any_overlap_is_essential.new != mm$any_overlap_is_essential.old)
say("rows differing: %d (ours FALSE / shipped TRUE: %d)", length(i),
    sum(!mm$any_overlap_is_essential.new[i] & mm$any_overlap_is_essential.old[i]))

ours_ess <- unique(mm$model_gene_id.new[!is.na(mm$essential.new) & mm$essential.new])
ship_ess <- unique(sh$model_gene_id[!is.na(sh$essential) & sh$essential])
say("essential genes visible in our subset: %s", format(length(ours_ess), big.mark=","))
say("essential genes visible in the full build: %s", format(length(ship_ess), big.mark=","))

ov <- strsplit(as.character(mm$verified_overlap_genes.new[i]), ";", fixed = TRUE)
part <- vapply(ov, function(x) {
  x <- x[nzchar(x)]
  if (!length(x)) return("no overlap recorded")
  if (any(x %in% ours_ess))      "overlap essential and visible here"
  else if (any(x %in% ship_ess)) "overlap essential genome-wide but ABSENT from subset"
  else                           "overlap not essential in either"
}, "")
print(table(part))

## ---- 2. provean_stop_proxy --------------------------------------------------
## The proxy for a stop_gained variant is read off PROVEAN scores at that position.
## provean_screen.qs is PROVEAN restricted to the caller's variants, so a subset
## retains far fewer positions and fewer stops can be given a proxy.
say("\n=== provean_stop_proxy ===")
j <- which({
  a <- mm$provean_stop_proxy.new; b <- mm$provean_stop_proxy.old
  (is.na(a) != is.na(b)) | (!is.na(a) & !is.na(b) & abs(a - b) > 1e-8)
})
say("rows differing: %d | NA in ours: %d | both present but unequal: %d",
    length(j), sum(is.na(mm$provean_stop_proxy.new[j])),
    sum(!is.na(mm$provean_stop_proxy.new[j]) & !is.na(mm$provean_stop_proxy.old[j])))
pv <- tryCatch(rq(ya_cache("provean_screen.qs")), error = function(e) NULL)
if (!is.null(pv)) {
  say("our provean_screen.qs: %s rows", format(nrow(pv), big.mark=","))
  ps <- tryCatch(rq(file.path(ROOT, "data", "cache", "provean_screen.qs")),
                 error = function(e) NULL)
  if (!is.null(ps)) say("shipped provean_screen.qs: %s rows", format(nrow(ps), big.mark=","))
  say("ratio: the subset keeps %.1f%% of the shipped PROVEAN rows",
      100 * nrow(pv) / max(1, nrow(ps)))
}
both <- j[!is.na(mm$provean_stop_proxy.new[j]) & !is.na(mm$provean_stop_proxy.old[j])]
if (length(both)) {
  say("\nthe %d rows present on BOTH sides (these are NOT a coverage effect):", length(both))
  print(head(data.table(gUID = mm$gUID[both],
                        ours = mm$provean_stop_proxy.new[both],
                        shipped = mm$provean_stop_proxy.old[both]), 10))
}
