include { BCFTOOLS_PLUGINFIXPLOIDY } from '../../../modules/nf-core/bcftools/pluginfixploidy/main'
include { SLIVAR_EXPR } from '../../../modules/local/slivar/expr/main'
include { SLIVAR_COMPOUNDHETS } from '../../../modules/local/slivar/compoundhets/main'
include { BCFTOOLS_ANNOTATE } from '../../../modules/nf-core/bcftools/annotate/main'
include { BCFTOOLS_ANNOTATE as BCFTOOLS_ANNOTATE_RESTORE_PLOIDY } from '../../../modules/nf-core/bcftools/annotate/main'

workflow SLIVAR_INHERITANCE {
    take:
    ch_vcf_ped // channel: [ val(meta), vcf, tbi, ped ]
    val_regions_bed
    val_exclude_bed
    val_gnotate_files
    val_js

    main:

    // slivar can't read haploid GTs (DRAGEN's male non-PAR X/Y calls, BIOINFO-217), so it gets
    // a diploid copy; BCFTOOLS_ANNOTATE_RESTORE_PLOIDY then copies its INFO tags back onto the
    // input VCF, which keeps the caller's GTs. slivar only adds INFO tags and keeps every record.
    BCFTOOLS_PLUGINFIXPLOIDY(ch_vcf_ped.map { meta, vcf, tbi, _ped -> [meta, vcf, tbi] }, [], [], [], [])

    ch_expr_in = BCFTOOLS_PLUGINFIXPLOIDY.out.vcf
        .join(BCFTOOLS_PLUGINFIXPLOIDY.out.index)
        .join(ch_vcf_ped)
        .map { meta, diploid_vcf, diploid_tbi, _vcf, _tbi, ped ->
            return [meta, diploid_vcf, diploid_tbi, ped]
        }

    SLIVAR_EXPR(ch_expr_in, val_regions_bed, val_exclude_bed, val_gnotate_files, val_js)

    ch_compoundhets_in = ch_vcf_ped
        .join(SLIVAR_EXPR.out.vcf)
        .map { meta, _vcf, _tbi, ped, expr_vcf ->
            return [meta, expr_vcf, ped]
        }

    SLIVAR_COMPOUNDHETS(ch_compoundhets_in)

    ch_annotate = SLIVAR_EXPR.out.vcf
        .join(SLIVAR_COMPOUNDHETS.out.vcf)
        .join(SLIVAR_COMPOUNDHETS.out.tbi)
        .map { meta, expr_vcf, ch_vcf, ch_tbi ->
            return [meta, expr_vcf, [], ch_vcf, ch_tbi, [], [], []]
        }

    BCFTOOLS_ANNOTATE(ch_annotate)

    ch_restore_ploidy = ch_vcf_ped
        .join(BCFTOOLS_ANNOTATE.out.vcf)
        .join(BCFTOOLS_ANNOTATE.out.index)
        .map { meta, vcf, tbi, _ped, slivar_vcf, slivar_tbi ->
            return [meta, vcf, tbi, slivar_vcf, slivar_tbi, [], [], []]
        }

    BCFTOOLS_ANNOTATE_RESTORE_PLOIDY(ch_restore_ploidy)

    ch_vcf_tbi = BCFTOOLS_ANNOTATE_RESTORE_PLOIDY.out.vcf
        .join(BCFTOOLS_ANNOTATE_RESTORE_PLOIDY.out.index)
        .map { meta, vcf, tbi ->
            return [meta, vcf, tbi]
        }

    emit:
    vcf_tbi = ch_vcf_tbi // channel: [ val(meta), [ vcf, tbi ] ]
    expr_summary = SLIVAR_EXPR.out.summary // channel: [ val(meta), summary ]
    ch_summary = SLIVAR_COMPOUNDHETS.out.summary // channel: [ val(meta), summary ]
    // BCFTOOLS_PLUGINFIXPLOIDY and BCFTOOLS_ANNOTATE (nf-core) report through the versions topic instead
    versions = SLIVAR_EXPR.out.versions.mix(SLIVAR_COMPOUNDHETS.out.versions) // channel: [ versions.yml ]
}
