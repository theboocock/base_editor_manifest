#!/usr/bin/env Rscript
## GUIDE-EFFICIENCY ARM: Cas9 depletion fit -> guide_depletion -> efficiency model.
##
## The design arm reads guide_efficiency_flags.csv (guide_efficiency_score,
## guide_predicted_efficient, guide_is_efficient), so this runs FIRST. Until
## 2026-11-16 the flags were a hand-placed cache: built by
## 2025_jan/tools/guide_efficiency/run_predictor.R, whose depletion table came from
## 2025_jan's session build (analysis/00_setup/load_data.R). Both are ported here.
##
## Inputs
##   screenfit/results/depletion/guide_depletion_guide_statistic.csv  (make -C screenfit depletion)
##   the array + Twist order, through yeastedit (build/data links)
## Outputs
##   <yeastedit cache>/guide_efficiency_flags.csv   read by 01_design_arm.R
##   out/guide_depletion_raw.qs                     read by 02_callset.R (good_guide)
##   out/guide_efficiency_model_result.qs           read by ms_final5/freeze/11
##   out/array_manifest.qs                          read by ms_final5/freeze/01
##
## ONE CHANGE FROM run_predictor.R. It took each guide's g30 from cbe_full_export --
## the design arm's OUTPUT, which itself reads these flags. Only the sequence is used,
## so it is taken from the annotation universe instead (same array, upstream of
## both). The model draws its 10% holdout with sample(nrow(training_df)), so the
## training table must be the same rows in the same order: checked below against a
## reference cbe_full_export when one is given ($GUIDE_EFF_CHECK_EXPORT).
source(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE),
                                                  value = TRUE)[1])), "_common.R"))

DEPLETION_CSV <- Sys.getenv("GUIDE_DEPLETION_CSV",
  file.path(P, "screenfit", "results", "depletion", "guide_depletion_guide_statistic.csv"))
if (!file.exists(DEPLETION_CSV))
  stop("[guide_eff] missing ", DEPLETION_CSV, "\n  build it: make -C screenfit depletion",
       call. = FALSE)

## load_guide_depletion(), from 2025_jan/R/load_guide_depletion.R, unchanged.
load_guide_depletion <- function(targeting_guides, rguides, path) {
  df <- readr::read_csv(path, show_col_types = FALSE)
  stopifnot("gRNA" %in% names(df))
  df <- dplyr::rename(df, guide = gRNA)
  df$is_rguide          <- df$guide %in% rguides
  df$is_targeting_guide <- df$guide %in% targeting_guides
  df <- df[df$is_targeting_guide | df$is_rguide, ]
  df$good_guide <- !is.na(df$statistic) & df$statistic < -3
  df
}

manifest <- load_array_manifest()
guide_depletion <- load_guide_depletion(manifest$targeting_guides,
                                        rguides = manifest$rguides, path = DEPLETION_CSV)
say("[guide_eff] depletion: %d guides, %d good", nrow(guide_depletion),
    sum(guide_depletion$good_guide))

universe_g30 <- load_guide_annotation_universe() |> dplyr::distinct(guide, g30)
training_df <- guide_depletion |>
  dplyr::filter(is_targeting_guide & !is_rguide) |>
  dplyr::inner_join(universe_g30, by = "guide") |>
  dplyr::mutate(dropout = !good_guide)

chk <- Sys.getenv("GUIDE_EFF_CHECK_EXPORT", "")
if (nzchar(chk)) {
  ref_g30 <- rq(chk)$df |> dplyr::distinct(guide, g30)
  ref <- guide_depletion |> dplyr::filter(is_targeting_guide & !is_rguide) |>
    dplyr::inner_join(ref_g30, by = "guide")
  same <- identical(ref$guide, training_df$guide) && identical(ref$g30, training_df$g30)
  say("[guide_eff] training table vs g30 from %s: %s", chk,
      if (same) "same rows, same order" else "DIFFERS")
  if (!same) stop("[guide_eff] training table differs from the cbe_full_export route",
                  call. = FALSE)
}

prediction_df <- universe_g30
say("[guide_eff] training on %d guides, predicting %d", nrow(training_df), nrow(prediction_df))
res <- build_guide_efficiency_flags(
  training_df     = training_df,
  prediction_df   = prediction_df,
  guide_depletion = guide_depletion,
  guide_folding   = NULL)   # run_predictor.R: RNAfold features left out of the model

save_guide_efficiency_flags(res$all_guides)            # into the (tagged) yeastedit cache
qs2::qs_save(guide_depletion, file.path(OUT, "guide_depletion_raw.qs"))
## The array manifest (yeastedit's load_array_manifest()), frozen by ms_final5/freeze/01,
## which until 2026-11-17 rebuilt it with load_all() on 2025_jan.
qs2::qs_save(manifest, file.path(OUT, "array_manifest.qs"))
qs2::qs_save(res, file.path(OUT, "guide_efficiency_model_result.qs"))
say("[guide_eff] wrote %s, guide_depletion_raw.qs, guide_efficiency_model_result.qs",
    guide_efficiency_flags_path())
