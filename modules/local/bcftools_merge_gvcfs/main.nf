process BCFTOOLS_MERGE_GVCFS {
    tag "$meta.id"
    label 'process_low'

    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/bcftools:1.20--h8b25389_0' :
        'biocontainers/bcftools:1.20--h8b25389_0' }"

    input:
    tuple val(meta),  path(gvcfs), path(tbis)
    tuple val(meta2), path(fasta), path(fai)
    path  intervals

    output:
    tuple val(meta), path("*.vcf.gz")    , emit: vcf
    tuple val(meta), path("*.vcf.gz.tbi"), emit: tbi
    path "versions.yml"                  , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args   = task.ext.args   ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    // Sorted by file name, so by sample: the same column order on every run.
    def inputs = gvcfs.collect{ f -> f.toString() }.sort().join(' ')
    def intervals_file = intervals ? intervals.toString() : ''
    def is_bed = intervals_file.endsWith('.bed') ? 1 : 0
    """
    # Regions to merge, one line per contig: contig, then its regions joined by commas.
    if [ -n "${intervals_file}" ]; then
        # GATK interval formats: .list (contig or contig:start-end), .bed, Picard .interval_list.
        awk -v bed=${is_bed} 'BEGIN { OFS = "\\t" }
            /^[[:space:]]*(\$|#|@)/ { next }
            {
                n = split(\$0, f, "\\t")
                if (bed)         region = f[1] ":" (f[2] + 1) "-" f[3]
                else if (n >= 3) region = f[1] ":" f[2] "-" f[3]
                else             region = \$1
                contig = region; sub(/:.*/, "", contig)
                if (!(contig in regions)) { order[++count] = contig; regions[contig] = region }
                else regions[contig] = regions[contig] "," region
            }
            END { for (i = 1; i <= count; i++) print order[i], regions[order[i]] }' ${intervals_file} > regions.tsv
    else
        # Every contig with a record in any gVCF, in the reference's order.
        for f in ${inputs}; do bcftools index -s "\$f" | cut -f1; done | sort -u > contigs.txt
        awk 'BEGIN { OFS = "\\t" } NR == FNR { has[\$1]; next } \$1 in has { print \$1, \$1 }' contigs.txt ${fai} > regions.tsv
    fi
    [ -s regions.tsv ] || { echo "No region to merge: the intervals file is empty, or the gVCFs have no record" >&2; exit 1; }

    # Merge the gVCF blocks without re-genotyping: each member keeps its own GT, FILTER, GQ and AD.
    # -m 'all*' also merges a mixed record (SNV and indel together) with another member's indel
    # alone, which would otherwise come out as two rows. --min-ac 1 drops the merged reference blocks.
    # The parts go in their own folder, out of reach of the *.vcf.gz output glob.
    mkdir parts
    merge_region() {
        bcftools merge --force-single --gvcf ${fasta} -m 'all*' ${args} -r "\$2" -Ou ${inputs} \\
            | bcftools view --min-ac 1 -Oz -o "parts/\$1.vcf.gz"
    }
    export -f merge_region
    awk '{ printf "%06d\\t%s\\n", NR, \$2 }' regions.tsv \\
        | xargs -P ${task.cpus} -L 1 bash -euo pipefail -c 'merge_region "\$@"' _

    # The zero-padded part numbers keep the order of regions.tsv.
    bcftools concat --naive -o ${prefix}.vcf.gz parts/*.vcf.gz
    bcftools index -t ${prefix}.vcf.gz

    # Quoted: unquoted, the versions report reads bcftools 1.20 as the number 1.2.
    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bcftools: "\$(bcftools --version 2>&1 | head -n1 | sed 's/^.*bcftools //; s/ .*\$//')"
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    echo "" | gzip > ${prefix}.vcf.gz
    touch ${prefix}.vcf.gz.tbi

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bcftools: "\$(bcftools --version 2>&1 | head -n1 | sed 's/^.*bcftools //; s/ .*\$//')"
    END_VERSIONS
    """
}
