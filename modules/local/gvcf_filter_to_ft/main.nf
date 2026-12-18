// Copies each record's FILTER into FORMAT/FT, in a single-sample gVCF (BIOINFO-265). The merge
// (BCFTOOLS_MERGE_GVCFS) keeps one FILTER per row, PASS when any member is PASS, but FORMAT fields
// per sample: with FT, each member keeps the FILTER of their own variant record or reference block.
// Drops DRAGEN's targeted caller records (INFO/TARGETED) first: most repeat a germline record of the
// same variant, so the merge would give the family two rows for it, and the LPA ones hold one GT
// allele per KIV-2 copy, which nothing downstream reads as a genotype.
process GVCF_FILTER_TO_FT {
    tag "$meta.id"
    label 'process_low'

    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/bcftools:1.20--h8b25389_0' :
        'biocontainers/bcftools:1.20--h8b25389_0' }"

    input:
    tuple val(meta), path(gvcf), path(tbi)

    output:
    tuple val(meta), path("*.vcf.gz")    , emit: vcf
    tuple val(meta), path("*.vcf.gz.tbi"), emit: tbi
    path "versions.yml"                  , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}.ft.g"
    """
    set -o pipefail

    # Stops on a gVCF with more than one sample, or with an FT already (it would be written twice).
    # A sample column may hold fewer values than FORMAT has keys: padded first, so FT gets its own.
    # Targeted caller records are dropped, and TargetedConflict, which DRAGEN sets on the germline
    # record to point to them, is removed from FILTER. Matched in awk, not with a bcftools
    # expression: bcftools stops on a tag the header doesn't define, as in a gVCF from another caller.
    bcftools view ${gvcf} \\
        | awk 'BEGIN { FS = OFS = "\\t" }
            /^##FORMAT=<ID=FT,/ { print "ERROR: ${gvcf} already has a FORMAT/FT field" > "/dev/stderr"; exit 1 }
            /^##/ { print; next }
            /^#CHROM/ {
                if (NF != 10) { print "ERROR: ${gvcf} has " (NF - 9) " samples, expected 1" > "/dev/stderr"; exit 1 }
                print "##FORMAT=<ID=FT,Number=1,Type=String,Description=\\"Per-sample filter: FILTER of the record covering this position in the sample gVCF (variant or reference block), copied before the family merge\\">"
                print
                next
            }
            \$8 ~ /(^|;)TARGETED(;|\$)/ { next }
            {
                k = split(\$7, filters, ";"); kept = ""
                for (i = 1; i <= k; i++) if (filters[i] != "TargetedConflict") kept = kept (kept == "" ? "" : ";") filters[i]
                \$7 = (kept == "" ? "PASS" : kept)
                n = split(\$9, keys, ":"); m = split(\$10, values, ":")
                for (i = m; i < n; i++) \$10 = \$10 ":."
                \$9 = \$9 ":FT"; \$10 = \$10 ":" \$7
                print
            }' \\
        | bcftools view --threads ${task.cpus} -Oz -o ${prefix}.vcf.gz --write-index=tbi

    # Quoted: unquoted, the versions report reads bcftools 1.20 as the number 1.2.
    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bcftools: "\$(bcftools --version 2>&1 | head -n1 | sed 's/^.*bcftools //; s/ .*\$//')"
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}.ft.g"
    """
    echo "" | gzip > ${prefix}.vcf.gz
    touch ${prefix}.vcf.gz.tbi

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bcftools: "\$(bcftools --version 2>&1 | head -n1 | sed 's/^.*bcftools //; s/ .*\$//')"
    END_VERSIONS
    """
}
