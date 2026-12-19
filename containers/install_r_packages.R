#!/usr/bin/env Rscript
## Install the tree's R dependencies inside the image, from ms_final5/requirements.txt.
##
## Why read that file rather than restate it. requirements.txt already records every
## package and the version the manuscript was verified against, with the reasoning for the
## awkward ones (hexbin, which no static scan can find; GO.db and org.Sc.sgd.db, which are
## build-time only). A second copy inside the container definition is a list that goes
## stale the first time requirements.txt is corrected -- and it has been corrected twice,
## both times after a real bug.
##
## The file is prose with a table in it: comment lines start with #, and a dependency is
## any line of exactly two fields, "name version". That is the whole format.
##
## ---------------------------------------------------------------------------------
## Pin the snapshot date, not each package. The obvious approach does not work, and it
## fails in a way worth knowing about.
##
## It installs each CRAN package at its exact pinned version with
## remotes::install_version(upgrade = "never"). Every install reports success and the
## library is still broken: pinning dplyr 1.2.0 pulls a contemporaneous rlang (1.1.6),
## the Bioconductor 3.22 packages are current and ggtree requires rlang >= 1.1.7, so
## ggtree, enrichplot and clusterProfiler fail to build -- and dplyr, qs2 and broom,
## which "installed" fine, will no longer load, because their own dependency version
## checks are now unsatisfiable. Per-package pinning picks versions one at a time out of
## a graph whose edges are version constraints; it cannot see the graph.
##
## A dated repository snapshot can. Posit Package Manager serves CRAN as it stood on a
## given day, so asking for the packages by name against the snapshot that matches
## requirements.txt returns versions that are both close to the pins and mutually
## consistent -- which is what "broadly reproduces" needs, and what the per-package
## approach cannot deliver at any cost.
##
## SNAPSHOT_DATE is when requirements.txt was generated (its own header: "Generated
## 2026-10-21 by scanning library()/require()/pkg:: across the tree"). Versions are then
## checked against the list and differences reported, not enforced: exact versions are
## the ideal, but a difference is recorded rather than treated as a failure.
## ---------------------------------------------------------------------------------

SNAPSHOT_DATE <- "2026-10-21"

req_path <- "/opt/requirements.txt"
stopifnot(file.exists(req_path))

lines <- readLines(req_path, warn = FALSE)
lines <- lines[!grepl("^\\s*#", lines)]
f <- strsplit(trimws(lines), "[[:space:]]+")
f <- Filter(function(x) length(x) == 2L && nzchar(x[1]) && grepl("^[0-9]", x[2]), f)
want <- setNames(vapply(f, `[`, "", 2), vapply(f, `[`, "", 1))
if (!length(want)) stop("parsed no dependencies out of ", req_path)
message(sprintf("[install] %d pinned packages in requirements.txt", length(want)))

## Packages the tree needs that requirements.txt does not list, because they belong to
## components outside ms_final5 and this image covers the whole pipeline:
##   screenfit      broom, pbapply, sandwich
##   ampliconParser seqtrie (the one package NOT on conda-forge, which is why
##                  screenprep's environment.yml deliberately leaves R out), fst,
##                  fastmatch, collapse, stringfish
##
## The second group below is the one that costs a broken image. yeastedit and yeastannot
## declare these in Suggests, not Imports, so `R CMD INSTALL` succeeds without them and
## the image builds clean -- the failure only appears at run time, deep into run_all.R:
##   xgboost   analysis/03_yeast_grna_model/03_top_features.R:27, a hard library() call
##             on step 161. This is the one that stops run_all.R completing in the
##             image, and the only one of the group that run_all.R actually reaches.
##   glmnet    yeastedit's elastic-net reference model, and
##   gtools    beside it in eff_efficiency_models.R. Reached only through
##             build_guide_efficiency_flags(), which nothing in analysis/, run_all.R or
##             figures/ calls -- the deployed fit is read frozen. Installed anyway so the
##             package's own code is runnable, not just the manuscript path through it.
##   phangorn  yeastannot ref_3000_clades.R. A reference builder, likewise not on the
##             run_all path.
## Deliberately not here: cubar (yeastannot ref_synonymous_codon.R). The 2026-10-21
## snapshot does not serve it, so adding it forces an install from the CRAN archive or
## GitHub -- outside the snapshot, resolved against today's graph, which is the exact
## thing this script exists to avoid. It builds a reference table that ships prebuilt and
## is never rebuilt on the run_all path, so the snapshot keeps its guarantee and nothing
## the manuscript reads is affected.
## Deliberately not here either: crisprScore (yeastedit tools/crispr_tool_scores/01_build_scores.R).
## It is Bioconductor and drags basilisk and a whole conda Python in for a score table
## that ships prebuilt in the repo and is read, never rebuilt, by the manuscript path.
EXTRA_CRAN <- c("broom", "pbapply", "sandwich",
                "seqtrie", "fst", "fastmatch", "collapse", "stringfish",
                "xgboost", "glmnet", "gtools", "phangorn")

## yeastannot imports GenomeInfoDb and it is not transitive any more: in Bioconductor
## 3.22 GenomicRanges depends on Seqinfo instead, so a library with GenomicRanges 1.62.1
## installed has no GenomeInfoDb at all -- so an image can build cleanly and then fail at
## `R CMD INSTALL yeastannot` with "dependency GenomeInfoDb is not available".
## requirements.txt does not list it because on the host it arrived transitively, back
## when it still did.
##
## Anything else the private components import is already here (checked against both
## DESCRIPTIONs: AnnotationDbi, BiocGenerics, Biostrings, data.table, dplyr,
## GenomicFeatures, GenomicRanges, IRanges, magrittr, qs2, readr, rtracklayer, S4Vectors,
## stringr, tibble, tidyr, VariantAnnotation).
COMPONENT_BIOC <- c("GenomeInfoDb")

## ---- the dated CRAN snapshot ------------------------------------------------------
## Binary builds are per distribution, so the codename comes from the image rather than
## being assumed; if the binary snapshot is not served for this distribution the source
## snapshot still is, and the only cost is compile time.
codename <- tryCatch({
  os <- readLines("/etc/os-release", warn = FALSE)
  sub('.*="?([^"]*)"?$', "\\1", grep("^VERSION_CODENAME=", os, value = TRUE)[1])
}, error = function(e) NA_character_)
ppm_bin <- sprintf("https://packagemanager.posit.co/cran/__linux__/%s/%s", codename, SNAPSHOT_DATE)
ppm_src <- sprintf("https://packagemanager.posit.co/cran/%s", SNAPSHOT_DATE)

ok <- function(u) tryCatch({
  con <- url(file.path(u, "src/contrib/PACKAGES"), open = "rb"); on.exit(close(con))
  length(readBin(con, "raw", 64L)) > 0L
}, error = function(e) FALSE)

CRAN <- if (!is.na(codename) && ok(ppm_bin)) ppm_bin else if (ok(ppm_src)) ppm_src else "https://cloud.r-project.org"
message("[install] CRAN repo: ", CRAN)
if (!grepl(SNAPSHOT_DATE, CRAN))
  message("[install] WARNING: the dated snapshot is unreachable, so versions will be ",
          "whatever CRAN serves today and the drift report below will be long.")
options(repos = c(CRAN = CRAN), Ncpus = 4)

if (!requireNamespace("BiocManager", quietly = TRUE)) install.packages("BiocManager")
bioc_all <- rownames(available.packages(repos = BiocManager::repositories()["BioCsoft"]))
bioc_ann <- rownames(available.packages(repos = BiocManager::repositories()["BioCann"]))
is_bioc  <- names(want) %in% c(bioc_all, bioc_ann)
cran_want <- names(want)[!is_bioc]
bioc_want <- names(want)[is_bioc]
message(sprintf("[install] %d CRAN + %d extra, %d Bioconductor (release %s)",
                length(cran_want), length(EXTRA_CRAN), length(bioc_want),
                BiocManager::version()))

## ---- install ------------------------------------------------------------------
## By name, in one call each, so the resolver sees every constraint at once.
install.packages(unique(c(cran_want, EXTRA_CRAN)))
BiocManager::install(unique(c(bioc_want, COMPONENT_BIOC)), update = FALSE, ask = FALSE)

## ---- archived packages, the narrow exception to the snapshot rule ------------------
## `qs` 0.27.3 is archived on CRAN -- qs2 succeeded it -- so no snapshot serves it as a
## current package ("package 'qs' is not available for this version of R") and the build
## stops there. The tree still needs it: the shipped .qs files predate qs2, and
## screenfit's read_qs_any() and ampliconParser both read them through qs.
##
## install_version() is used here, and only here, because this is the case it is right
## for: a leaf package nothing else depends on. The failure mode described at the top of
## this file -- pinning a package that sits under half the graph and dragging its
## dependencies back with it -- does not apply to a package with no reverse dependencies
## in this set. Anything that lands in this list and is not a leaf should be looked at
## rather than installed.
pending <- function(ps) ps[!vapply(ps, requireNamespace, logical(1), quietly = TRUE)]
gaps <- pending(unique(c(cran_want, EXTRA_CRAN)))
if (length(gaps)) {
  message("[install] not served by the snapshot, trying the CRAN archive: ",
          paste(gaps, collapse = ", "))
  install.packages("remotes")
  for (p in gaps) {
    ## `want` is an atomic named vector, not a list, so want[["notthere"]] throws
    ## "subscript out of bounds" rather than returning NULL -- hence the membership test
    ## rather than a bare lookup. The gaps are usually requirements.txt packages (qs),
    ## which have an entry; an EXTRA_CRAN package the snapshot does not serve has none,
    ## and without this test it kills the build in %post.
    v <- if (p %in% names(want)) unname(want[[p]]) else NULL
    message(sprintf("  archive %-20s %s", p, if (is.null(v)) "(latest)" else v))
    try(if (is.null(v)) remotes::install_github(paste0("cran/", p))
        else remotes::install_version(p, version = v, upgrade = "never", quiet = TRUE),
        silent = FALSE)
  }
}

## ---- verify ------------------------------------------------------------------
## Loadable, not merely present. Checking installation alone will happily ship a library
## where several packages cannot be loaded; requireNamespace runs the same dependency
## checks the pipeline will.
all_pkgs <- unique(c(names(want), EXTRA_CRAN, COMPONENT_BIOC))
missing <- all_pkgs[!vapply(all_pkgs, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing)) stop("not installed or not loadable: ", paste(missing, collapse = ", "))

drift <- vapply(names(want), function(p) {
  got <- as.character(packageVersion(p))
  if (identical(got, want[[p]])) "" else sprintf("%-36s verified %-12s image %s", p, want[[p]], got)
}, "")
drift <- drift[nzchar(drift)]
message(sprintf("\n[install] %d of %d packages match requirements.txt exactly",
                length(want) - length(drift), length(want)))
if (length(drift)) {
  message("[install] differences (recorded, not fatal):")
  for (d in drift) message("  ", d)
}
message("[install] done: ", length(all_pkgs), " packages, all loadable")
