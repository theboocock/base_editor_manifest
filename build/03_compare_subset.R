#!/usr/bin/env Rscript
## Does the design arm, rebuilt from the split trees, reproduce the shipped export?
##
## Reads the artifact 01c_design_real_subset.R already wrote, so it is cheap to
## re-run and does not depend on the 5-minute build.
##
## WHY THE NAIVE MERGE EXPLODED. Both sides report 992 duplicated gUIDs, and they
## are the same 992 on both: the rguides. All 993 non-targeting controls carry
## gUID = NA, so they collapse into one giant join group and merge() forms a
## 993 x 993 cross product -- 986,049 rows from 993, which is what overflowed
## vecseq(). They are not duplicate rows and nothing is wrong with them; they are
## simply rows whose key is absent by construction, because a guide that targets
## nothing has no coordinate to be named by. They are compared by count, separately.
## Reads the subset run's screened caches (06 inspects provean_screen.qs), so it
## must resolve the same tagged directory 01c wrote them to.
CACHE_TAG <- "subset2400"
source(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE),
                 value = TRUE)[1])), "_common.R"))

d  <- as.data.table(get_full_export_df(rq(file.path(OUT, "cbe_full_export_subset.qs"))))
sh <- as.data.table(get_full_export_df(rq(file.path(ROOT, "data", "cache", "cbe_full_export.qs"))))
say("ours    %s rows x %d cols", format(nrow(d),  big.mark=","), ncol(d))
say("shipped %s rows x %d cols", format(nrow(sh), big.mark=","), ncol(sh))

## ---- split off the keyless rows ---------------------------------------------
nr_d  <- sum(is.na(d$gUID));  nr_sh <- sum(is.na(sh$gUID))
say("\nrows with NA gUID: ours %d, shipped %d", nr_d, nr_sh)
say("  their CONSEQUENCE (ours):    %s",
    paste(names(table(d[is.na(gUID)]$CONSEQUENCE, useNA="ifany")), collapse=", "))
say("  their CONSEQUENCE (shipped): %s",
    paste(names(table(sh[is.na(gUID)]$CONSEQUENCE, useNA="ifany")), collapse=", "))
d  <- d[!is.na(gUID)]
sh <- sh[!is.na(gUID)]
say("keyed rows: ours %s, shipped %s", format(nrow(d), big.mark=","),
    format(nrow(sh), big.mark=","))

## vcf_id and PROTEINLOC are list columns (a multi-base edit carries one entry per
## base), so they cannot be passed to forder(). Flatten for keying only.
flat <- function(x) if (is.list(x)) vapply(x, function(v) paste(v, collapse=","), "") else x
for (DT in list(d, sh)) if ("vcf_id" %in% names(DT)) set(DT, j = ".vid", value = flat(DT$vcf_id))

cands <- list("gUID", c("gUID",".vid"), c("gUID",".vid","GENEID"))
say("\nkey                              ours_dup  shipped_dup")
KEY <- NULL
for (k in cands) {
  kk <- k[k %in% names(d) & k %in% names(sh)]
  if (length(kk) != length(k)) next
  a <- sum(duplicated(d[, ..kk])); b <- sum(duplicated(sh[, ..kk]))
  say("%-32s %8d %12d", paste(kk, collapse="+"), a, b)
  if (is.null(KEY) && a == 0L && b == 0L) KEY <- kk
}
if (is.null(KEY)) {
  say("\nno candidate key is unique on both sides; showing a duplicated group")
  dup <- d$gUID[duplicated(d$gUID)][1]
  cols <- intersect(c("gUID",".vid","CONSEQUENCE","GENEID","QUERYID","CDSID"), names(d))
  print(d[gUID == dup, ..cols])
  quit(status = 1)
}
say("\nkey: %s", paste(KEY, collapse=" + "))

## ---- column inventory -------------------------------------------------------
only_ship <- setdiff(names(sh), names(d)); only_ours <- setdiff(names(d), names(sh))
shared    <- intersect(names(d), names(sh))
say("shared %d | shipped-only %d | ours-only %d", length(shared),
    length(only_ship), length(only_ours))
if (length(only_ship)) say("  shipped-only: %s", paste(only_ship, collapse=", "))
if (length(only_ours)) say("  ours-only:    %s", paste(only_ours, collapse=", "))

## ---- compare on the guides we actually built --------------------------------
shs <- sh[sh$gUID %in% d$gUID]
say("\nshipped rows for our %s guides: %s",
    format(uniqueN(d$gUID), big.mark=","), format(nrow(shs), big.mark=","))

mm <- merge(d[, ..shared], shs[, ..shared], by = KEY, suffixes = c(".new", ".old"))
say("joined %s rows (ours %s, shipped-subset %s)", format(nrow(mm), big.mark=","),
    format(nrow(d), big.mark=","), format(nrow(shs), big.mark=","))

same <- diff <- skip <- character(); worst <- list()
for (cc in setdiff(shared, KEY)) {
  a <- mm[[paste0(cc, ".new")]]; b <- mm[[paste0(cc, ".old")]]
  if (is.null(a) || is.null(b)) { skip <- c(skip, cc); next }
  ## list columns (vcf_id, PROTEINLOC, the .delta trio) compare as their flattened
  ## text, which is exact for these: every element is an atomic scalar vector.
  if (is.list(a) || is.list(b)) { a <- flat(a); b <- flat(b) }
  if (isTRUE(all.equal(a, b, tolerance = 1e-8))) { same <- c(same, cc); next }
  diff <- c(diff, cc)
  n <- if (is.numeric(a) && is.numeric(b)) {
    sum(!(is.na(a) & is.na(b)) & (is.na(a) != is.na(b) |
          (!is.na(a) & !is.na(b) & abs(a - b) > 1e-8)), na.rm = TRUE)
  } else sum(!(is.na(a) & is.na(b)) & (is.na(a) != is.na(b) |
          (!is.na(a) & !is.na(b) & as.character(a) != as.character(b))), na.rm = TRUE)
  worst[[cc]] <- n
}
say("\nIDENTICAL %d | DIFFER %d | skipped(list-cols) %d",
    length(same), length(diff), length(skip))
if (length(diff)) {
  w <- sort(unlist(worst), decreasing = TRUE)
  say("\ncolumn                              rows_differing  of %s", format(nrow(mm), big.mark=","))
  for (nm in names(w)) say("%-36s %8d  (%.2f%%)", nm, w[[nm]], 100*w[[nm]]/nrow(mm))
}
if (length(skip)) say("\nlist-cols skipped: %s", paste(skip, collapse=", "))
