#!/usr/bin/env bash
# Population inputs: af.txt and the VEP consequence table, from the 3,039-isolate SNP matrix.
#
# NOT RUN BY make. This records how 2025_jan/data/yeast_population/{af.txt,
# variant_effect_output.txt} were made (originally in projects/3000/data, January 2026).
# The commands come from the provenance the tools wrote into their own outputs:
#   - bcftools norm / annotate: the ##bcftools_*Command lines in output_multi_allelic_rename.vcf.gz
#   - VEP: "Command line options" in variant_effect_output.txt_summary.html
#   - the af.txt query: reconstructed; on 2026-11-17 it reproduced chromosome I of the
#     shipped af.txt byte for byte (29,265 rows)
#
# Upstream of this script, the matrix's own header records its GATK HaplotypeCaller ->
# GenomicsDBImport -> GenotypeGVCFs calling, then the bcftools filters (DP>=10, GQ>=20,
# sample missingness, F_MISSING<0.01, ExcHet, SNPs only, --min-ac 1) that produced:
#   full3039Matrix.AllPositions.DP10.GQ20.Mind20.99pNonMiss.ExcHet99.SNPs.Var.vcf.gz
#
# Tools used: bcftools 1.14, Ensembl VEP 115.2 with the offline cache
# saccharomyces_cerevisiae 115_R64-1-1.
set -euo pipefail
cd "${1:-.}"     # directory holding the matrix and chromosome_rename.txt

MATRIX=full3039Matrix.AllPositions.DP10.GQ20.Mind20.99pNonMiss.ExcHet99.SNPs.Var.vcf.gz

# Split multi-allelic records, one ALT per line. This file is also what
# ms_final5/freeze/05 reads for zygosity (as data/3000/output_multi_allelic.vcf.gz).
bcftools norm -m - -Oz -o output_multi_allelic.vcf.gz "$MATRIX"

# chromosomeN -> roman numerals (chromosome_rename.txt: "chromosome1 I", ...)
bcftools annotate --rename-chrs chromosome_rename.txt -Oz -o output_multi_allelic_rename.vcf.gz \
  output_multi_allelic.vcf.gz
bcftools index -t output_multi_allelic_rename.vcf.gz

# af.txt: per-ALT allele counts and frequency
{ printf 'CHROM\tPOS\tREF\tALT\tAC\tAF\tAN\n'
  bcftools query -f '%CHROM\t%POS\t%REF\t%ALT\t%INFO/AC\t%INFO/AF\t%INFO/AN\n' \
    output_multi_allelic_rename.vcf.gz; } > af.txt

# VEP consequences (about 2 h)
vep --cache --everything --force_overwrite --species saccharomyces_cerevisiae \
  --input_file output_multi_allelic_rename.vcf.gz --output_file variant_effect_output.txt
