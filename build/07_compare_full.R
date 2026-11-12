#!/usr/bin/env Rscript
## Does the FULL design arm reproduce the shipped export?
##
## 03_compare_subset.R answers this for 2,400 guides, and at that scale two
## columns cannot be answered at all: provean_stop_proxy and
## any_overlap_is_essential are computed from whatever else is in the table, so a
## subset necessarily disagrees with the full build no matter how correct the
## code is. See project-screened-features-not-per-variant. This script is the one
## that settles them, because both sides are now the same universe.
##
## No CACHE_TAG: the full build writes the real caches, not the tagged ones.
source(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE),
                 value = TRUE)[1])), "_common.R"))

OURS <- file.path(OUT, "cbe_full_export.qs")
SHIP <- file.path(ROOT, "data", "cache", "cbe_full_export.qs")
if (!file.exists(OURS)) stop("run `make design` first: ", OURS, call. = FALSE)

d  <- as.data.table(get_full_export_df(rq(OURS)))
sh <- as.data.table(get_full_export_df(rq(SHIP)))
say("ours    %s rows x %d cols", format(nrow(d),  big.mark=","), ncol(d))
say("shipped %s rows x %d cols", format(nrow(sh), big.mark=","), ncol(sh))
say("row delta: %+d", nrow(d) - nrow(sh))

## ---- the keyless rows -------------------------------------------------------
## All 993 rguides carry gUID = NA by construction: a guide that targets nothing
## has no coordinate to be named by. Merging on NA collapses them into one join
## group and forms a 993 x 993 cross product, which is what overflowed vecseq()
## the first time. Compare them by count, separately.
say("\nrows with NA gUID: ours %d, shipped %d", sum(is.na(d$gUID)), sum(is.na(sh$gUID)))
d <- d[!is.na(gUID)]; sh <- sh[!is.na(gUID)]

flat <- function(x) if (is.list(x)) vapply(x, function(v) paste(v, collapse=","), "") else x
for (DT in list(d, sh)) if ("vcf_id" %in% names(DT)) set(DT, j = ".vid", value = flat(DT$vcf_id))
KEY <- if (sum(duplicated(d$gUID)) == 0L &&
           sum(duplicated(sh$gUID)) == 0L) "gUID" else c("gUID", ".vid")
say("key: %s", paste(KEY, collapse=" + "))

## ---- is it the same universe? -----------------------------------------------
## At subset scale this was meaningless (ours was a deliberate subset of theirs).
## Here a guide present on one side only is a real finding.
miss_ours <- setdiff(sh$gUID, d$gUID); miss_ship <- setdiff(d$gUID, sh$gUID)
say("\nguides shipped-only %s | ours-only %s",
    format(length(miss_ours), big.mark=","), format(length(miss_ship), big.mark=","))
if (length(miss_ours)) say("  e.g. %s", paste(utils::head(miss_ours, 3), collapse=", "))
if (length(miss_ship)) say("  e.g. %s", paste(utils::head(miss_ship, 3), collapse=", "))

only_ship <- setdiff(names(sh), names(d)); only_ours <- setdiff(names(d), names(sh))
shared    <- intersect(names(d), names(sh))
say("\nshared %d | shipped-only %d | ours-only %d", length(shared),
    length(only_ship), length(only_ours))
if (length(only_ship)) say("  shipped-only: %s", paste(only_ship, collapse=", "))
if (length(only_ours)) say("  ours-only:    %s", paste(only_ours, collapse=", "))

mm <- merge(d[, ..shared], sh[, ..shared], by = KEY, suffixes = c(".new", ".old"))
say("joined %s rows", format(nrow(mm), big.mark=","))
cons <- mm[["CONSEQUENCE.new"]]

## ---- compare every shared column --------------------------------------------
## Partitioned by whether the row is noncoding, because the one deliberate change
## in this port is the assignment rule: distances are now measured against CDS
## spans rather than gene bodies, which moves both the assigned gene and the
## distance for noncoding loci. A difference confined to noncoding rows is that
## rule. A difference on a coding row is not, and is what needs explaining.
same <- character(); rows <- list()
for (cc in setdiff(shared, KEY)) {
  a <- mm[[paste0(cc, ".new")]]; b <- mm[[paste0(cc, ".old")]]
  if (is.null(a) || is.null(b)) next
  if (is.list(a) || is.list(b)) { a <- flat(a); b <- flat(b) }
  x <- if (is.numeric(a) && is.numeric(b))
         (is.na(a) != is.na(b)) | (!is.na(a) & !is.na(b) & abs(a - b) > 1e-8)
       else { a <- as.character(a); b <- as.character(b)
              (is.na(a) != is.na(b)) | (!is.na(a) & !is.na(b) & a != b) }
  x[is.na(x)] <- FALSE
  if (!any(x)) { same <- c(same, cc); next }
  rows[[cc]] <- c(all = sum(x), noncoding = sum(x & cons %in% "noncoding"),
                  coding = sum(x & !(cons %in% "noncoding")))
}
say("\nIDENTICAL %d | DIFFER %d", length(same), length(rows))
if (length(rows)) {
  tb <- data.table(column = names(rows),
                   diff = vapply(rows, `[[`, 0L, "all"),
                   noncoding = vapply(rows, `[[`, 0L, "noncoding"),
                   coding = vapply(rows, `[[`, 0L, "coding"))
  tb[, verdict := ifelse(coding == 0L, "noncoding rule", "NEEDS EXPLAINING")]
  print(tb[order(-coding, -diff)], nrows = 100)
  say("\nconfined to noncoding rows: %d | differ on a coding row: %d",
      sum(tb$coding == 0L), sum(tb$coding > 0L))
}

## ---- the two the subset could not answer ------------------------------------
for (cc in c("provean_stop_proxy", "any_overlap_is_essential")) {
  if (!cc %in% names(rows)) { say("\n%-26s AGREES at full scale", cc); next }
  r <- rows[[cc]]
  say("\n%-26s STILL DIFFERS: %d rows (%d coding)", cc, r[["all"]], r[["coding"]])
  a <- mm[[paste0(cc, ".new")]]; b <- mm[[paste0(cc, ".old")]]
  say("  NA ours %s | NA shipped %s", format(sum(is.na(a)), big.mark=","),
      format(sum(is.na(b)), big.mark=","))
}
