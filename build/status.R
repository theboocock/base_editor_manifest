#!/usr/bin/env Rscript
## What is built, how old, and which arm it belongs to.
P <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=",
       commandArgs(FALSE), value = TRUE)[1])), "..", ".."))
ROOT <- Sys.getenv("SCREENFIT_DATA_ROOT", file.path(P, "2025_jan"))
row <- function(arm, what, path) {
  ok <- file.exists(path)
  cat(sprintf("  %-7s %-26s %-9s %-17s %s\n", arm, what,
      if (ok) format(structure(file.size(path), class = "object_size"), units = "auto") else "-",
      if (ok) format(file.mtime(path), "%Y-%m-%d %H:%M") else "", if (ok) "" else "NOT BUILT"))
}
cat("\narm     artifact                   size      built             \n")
cat("-------------------------------------------------------------------\n")
row("screen", "rguide whitelist",  file.path(P,"screenfit/results/rguides_only.csv"))
row("screen", "121725 refit",      file.path(P,"screenfit/results/screen_121725/CBE_robust_poisson_rguides_only_refits.csv"))
row("screen", "042326 refit",      file.path(P,"screenfit/results/screen_042326/CBE_robust_poisson_rguides_only_refits.csv"))
row("screen", "meta",              file.path(P,"screenfit/results/meta/CBE_screen_meta.qs"))
row("screen", "GLU arm",           file.path(P,"screenfit/results/glu_afterGAL/CBE_GLUafterGAL_refit.csv"))
row("design", "cbe_full_export",   file.path(P,"base_editor_manifest/build/out/cbe_full_export.qs"))
row("join",   "cbe_df",            file.path(P,"base_editor_manifest/build/out/cbe_df.qs"))
cat("\nreference (what the new trees are compared against):\n")
row("ref",    "shipped cbe_full_export", file.path(ROOT,"data/cache/cbe_full_export.qs"))
row("ref",    "shipped cbe_df",          file.path(ROOT,"data/cache/cbe_df.qs"))
cat("\n")
