# base_editor_manifest: which commits go together (manifest.tsv), and the build that
# combines them into the manuscript's main table.
#
#   make verify     working copies match manifest.tsv?
#   make links      build/data and build/results symlinks into 2025_jan (per machine)
#   make design     design arm  -> build/out/cbe_full_export.qs   (hours on a fresh cache)
#   make callset    design x screen fits -> build/out/cbe_df.qs
#   make main       design, then callset
#
# CACHE_TAG=<tag> scopes yeastannot/yeastedit's variant-level caches to their own
# directory (see build/_common.R): set it for any run that must not reuse caches built
# by other code. NTHREADS sets data.table threads for the design arm.
CACHE_TAG ?=
NTHREADS  ?= 16
R := Rscript --vanilla

.PHONY: verify links design callset main
verify:
	./verify.sh
links:
	build/links.sh
design: links
	PIPELINE_CACHE_TAG=$(CACHE_TAG) $(R) build/01_design_arm.R --nthreads $(NTHREADS)
callset:
	PIPELINE_CACHE_TAG=$(CACHE_TAG) $(R) build/02_callset.R
main: design callset
