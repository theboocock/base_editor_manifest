# base_editor_manifest: which commits go together (manifest.tsv), and the build that
# combines them into the manuscript.
#
#   make verify         working copies match manifest.tsv?
#   make screen         screen arm: tallies -> longdata -> fits + meta + glucose arm (screenfit)
#   make design         depletion fit -> efficiency model, then array -> variants -> annotation
#   make callset        the join: design x screen -> build/out/cbe_df.qs
#   make main           design, then callset
#   make manuscript     ms_final5 (every freeze script, then run_all)
#   make status         what is built, and how old
#   make verify-design  the full design arm, column by column, against 2025_jan's export
#   make crispr-scores  published on-target scores; re-run only when the guide universe changes
#   make offtarget-load genome-wide near-cognate site counts per callset guide (~1 h)
#
# Two arms, not a chain. Annotation does not depend on the screen, and the screen does
# not depend on annotation; they meet at the join, which is why
# derive_cbe_tables_from_full() takes one argument from each:
#
#     array design --> yeastedit --> yeastannot --+
#                      guide->variant  annotate   |
#                                              JOIN --> cbe_df --> ms_final5
#                                                 |
#     FASTQ --> screenprep --> screenfit ---------+
#              (ampliconParser)  counts->fits
#
# They have different rebuild triggers: the design arm when the guide universe changes,
# the screen arm when you refit.
#
# CACHE_TAG=<tag> scopes yeastannot/yeastedit's variant-level caches to their own
# directory (see build/_common.R): set it for any run that must not reuse caches built
# by other code. All component paths are siblings of this repository.
ROOT      := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
DATA_ROOT ?= $(ROOT)/2025_jan
CACHE_TAG ?=
NTHREADS  ?= 16
R         := Rscript --vanilla
export SCREENFIT_DATA_ROOT = $(DATA_ROOT)

.PHONY: verify links screen design callset main manuscript status verify-design crispr-scores offtarget-load clean-callset
verify:
	./verify.sh
links:
	build/links.sh
screen:
	$(MAKE) -C $(ROOT)/screenfit longdata_121725 longdata_042326
	$(MAKE) -C $(ROOT)/screenfit rpfit_121725 LONGDATA_FROM=results NTHREADS=$(NTHREADS)
	$(MAKE) -C $(ROOT)/screenfit rguides LONGDATA_FROM=results
	$(MAKE) -C $(ROOT)/screenfit screen_121725 LONGDATA_FROM=results NTHREADS=$(NTHREADS)
	$(MAKE) -C $(ROOT)/screenfit screen_042326 LONGDATA_FROM=results NTHREADS=$(NTHREADS)
	$(MAKE) -C $(ROOT)/screenfit meta
	$(MAKE) -C $(ROOT)/screenfit glu_unfiltered LONGDATA_FROM=results NTHREADS=$(NTHREADS)
	$(MAKE) -C $(ROOT)/screenfit depletion NTHREADS=$(NTHREADS)
	$(MAKE) -C $(ROOT)/screenfit verify
design: links crispr-scores
	PIPELINE_CACHE_TAG=$(CACHE_TAG) $(R) build/00_guide_efficiency.R
	PIPELINE_CACHE_TAG=$(CACHE_TAG) $(R) build/01_design_arm.R --nthreads $(NTHREADS)
callset:
	PIPELINE_CACHE_TAG=$(CACHE_TAG) $(R) build/02_callset.R
main: design callset offtarget-load
manuscript:
	cd $(ROOT)/ms_final5 && $(R) freeze/00_freeze_all.R && $(R) run_all.R
status:
	@$(R) build/status.R
verify-design:
	$(R) build/07_compare_full.R
# RuleSet1/RuleSet3/CRISPRater per guide (crisprScore; RuleSet3 through basilisk's
# Python), ~25 min. Built once into build/out: it depends on the guide array only, not
# on the screen or the variant set. _common.R links it into the tagged yeastedit cache;
# ms_final5/freeze/11 reads it here.
crispr-scores:
	@test -f build/out/crispr_tool_scores.csv || { mkdir -p build/out && \
	  $(R) $(ROOT)/yeastedit/tools/crispr_tool_scores/01_build_scores.R --out $(CURDIR)/build/out/crispr_tool_scores.csv; }
# n_near_le3 per guide (sites within 1-3 mismatches with an NGG/NAG PAM), for the
# ot_loose covariate. Like crispr-scores it depends on the guide set only, so it is built
# once; it needs cbe_df for that list, hence after callset. ms_final5/freeze/04 reads it.
offtarget-load:
	@test -f build/out/offtarget_load.qs || \
	  $(R) $(ROOT)/yeastedit/tools/offtarget_load/01_scan.R --cbe-df $(CURDIR)/build/out/cbe_df.qs \
	    --out $(CURDIR)/build/out/offtarget_load.qs --cores $(NTHREADS)
clean-callset:
	rm -f build/out/cbe_df.qs
