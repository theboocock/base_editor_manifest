#!/usr/bin/env Rscript
## Why do 61 columns differ between the rebuilt design arm and the shipped export?
##
## The hypothesis to test is that every difference is downstream of ONE deliberate
## change: the noncoding assignment rule now measures distance against CDS spans
## rather than gene bodies (build_assignment_bodies()), so some noncoding loci are
## assigned to a different gene, and every gene-level feature joined through
## nearest_GENEID moves with them.
##
## If that holds, the test is not "do the tables match" -- they must not -- but
## "does anything differ on a row the rule did not touch". That is the real
## regression check, and it is the one this script runs.
## Reads the subset run's screened caches (06 inspects provean_screen.qs), so it
## must resolve the same tagged directory 01c wrote them to.
CACHE_TAG <- "subset2400"
source(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE),
                 value = TRUE)[1])), "_common.R"))

d  <- as.data.table(get_full_export_df(rq(file.path(OUT, "cbe_full_export_subset.qs"))))
sh <- as.data.table(get_full_export_df(rq(file.path(ROOT, "data", "cache", "cbe_full_export.qs"))))
d <- d[!is.na(gUID)]; sh <- sh[!is.na(gUID)]
flat <- function(x) if (is.list(x)) vapply(x, function(v) paste(v, collapse=","), "") else x
shared <- intersect(names(d), names(sh))
mm <- merge(d[, ..shared], sh[, ..shared], by = "gUID", suffixes = c(".new", ".old"))
say("joined %s rows", format(nrow(mm), big.mark=","))

g <- function(cc, s) { v <- mm[[paste0(cc, s)]]; if (is.list(v)) flat(v) else v }
ne <- function(a, b) {
  if (is.numeric(a) && is.numeric(b))
    (is.na(a) != is.na(b)) | (!is.na(a) & !is.na(b) & abs(a - b) > 1e-8)
  else { a <- as.character(a); b <- as.character(b)
         (is.na(a) != is.na(b)) | (!is.na(a) & !is.na(b) & a != b) }
}

## ---- the one deliberate change ----------------------------------------------
reassigned <- ne(g("nearest_GENEID",".new"), g("nearest_GENEID",".old"))
reassigned[is.na(reassigned)] <- FALSE
cons <- g("CONSEQUENCE",".new")
say("\nrows whose nearest_GENEID moved: %d of %d", sum(reassigned), nrow(mm))
say("their CONSEQUENCE:")
print(table(cons[reassigned], useNA = "ifany"))
say("\nCONSEQUENCE overall (ours vs shipped) -- must be identical:")
print(table(ours = cons, shipped = g("CONSEQUENCE",".old"), useNA = "ifany"))

## ---- partition every differing column ---------------------------------------
## The discriminator is "is the row noncoding", not "did nearest_GENEID change".
## The cds rule has two effects and the gene change is only the louder one: for a
## locus whose assigned gene did not change, the distance still moves, because it
## is now measured to the CDS span rather than to the gene body. A variant sitting
## in a 5'UTR used to score nearest_dist = 0 (inside the body) and now scores its
## real distance to the start codon. Scoring those as "unexplained" conflates the
## rule's intended second effect with a regression.
##
## So: a difference confined to noncoding rows is the rule. A difference on a
## coding row is not, and is the only thing that needs explaining.
say("\n%-38s %7s %8s %7s  %s", "column", "diff", "noncod", "coding", "verdict")
clean <- dirty <- character()
for (cc in setdiff(shared, "gUID")) {
  a <- g(cc, ".new"); b <- g(cc, ".old")
  if (is.null(a) || is.null(b)) next
  x <- ne(a, b); x[is.na(x)] <- FALSE
  if (!any(x)) next
  nc  <- sum(x & cons %in% "noncoding")
  cd  <- sum(x & !(cons %in% "noncoding"))
  v   <- if (cd == 0L) "noncoding rule" else "NEEDS EXPLAINING"
  if (cd == 0L) clean <- c(clean, cc) else dirty <- c(dirty, cc)
  say("%-38s %7d %8d %7d  %s", cc, sum(x), nc, cd, v)
}
say("\nconfined to noncoding rows (the cds rule): %d columns", length(clean))
say("differ on a CODING row:                    %d columns", length(dirty))

## ---- look hard at whatever is left ------------------------------------------
for (cc in dirty) {
  a <- g(cc, ".new"); b <- g(cc, ".old")
  x <- ne(a, b); x[is.na(x)] <- FALSE; x <- x & !(cons %in% "noncoding")
  i <- which(x)
  say("\n=== %s: %d CODING rows differ ===", cc, length(i))
  say("  CONSEQUENCE of those rows: %s",
      paste(sprintf("%s=%d", names(table(cons[i])), table(cons[i])), collapse=", "))
  na_new <- sum(is.na(a[i])); na_old <- sum(is.na(b[i]))
  say("  NA in ours: %d | NA in shipped: %d | both present: %d",
      na_new, na_old, sum(!is.na(a[i]) & !is.na(b[i])))
  j <- utils::head(i, 4)
  print(data.table(gUID = mm$gUID[j], CONSEQUENCE = cons[j],
                   ours = as.character(a[j]), shipped = as.character(b[j])))
}
