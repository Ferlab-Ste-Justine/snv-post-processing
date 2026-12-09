// vep-rs (https://github.com/natera-open-source/vep-rs): a Rust reimplementation of Ensembl VEP
// that takes the same flags and writes the same VCF. Development only (BIOINFO-263): it runs
// beside ENSEMBLVEP_VEP when params.vep_rs is set, with the same ext.args (conf/modules.config),
// so the two outputs can be compared with scripts/compare_vep_outputs.py. Nothing downstream
// reads its output.
//
// The nf-core ensemblvep/vep module can't run this image as is: it reports versions with
// `perl -MMath::CDF`, which the image lacks. The command below is otherwise the same.
process VEP_RS {
    tag "$meta.id"
    label 'process_medium'

    // Keep the version in step with VEP_RS_VERSION in scripts/build_vep_rs_cache.sh.
    container 'ghcr.io/natera-open-source/vep-rs:1.1.0'

    input:
    tuple val(meta),  path(vcf)
    tuple val(meta2), path(fasta), path(fai)
    val   genome
    val   species
    val   cache_version
    path  cache  // JSON cache root (params.vep_rs_cache): <species>[_merged|_refseq]/<cache_version>_<genome>/

    output:
    tuple val(meta), path("*.vcf.gz")      , emit: vcf
    tuple val(meta), path("*.vcf.gz.tbi")  , emit: tbi
    tuple val(meta), path("*_warnings.txt"), emit: warnings, optional: true
    path "versions.yml"                    , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    vep \\
        -i ${vcf} \\
        -o ${prefix}.vcf.gz \\
        ${args} \\
        --compress_output bgzip \\
        --fasta ${fasta} \\
        --assembly ${genome} \\
        --species ${species} \\
        --cache \\
        --cache_version ${cache_version} \\
        --dir_cache \${PWD}/${cache} \\
        --fork ${task.cpus}

    tabix ${prefix}.vcf.gz

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        vep-rs: "\$(vep --version | sed -n '1s/^vep //p')"
        tabix: "\$(tabix --version 2>&1 | sed -n '1s/^tabix (htslib) //p')"
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    echo "" | gzip > ${prefix}.vcf.gz
    touch ${prefix}.vcf.gz.tbi

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        vep-rs: "\$(vep --version | sed -n '1s/^vep //p')"
        tabix: "\$(tabix --version 2>&1 | sed -n '1s/^tabix (htslib) //p')"
    END_VERSIONS
    """
}
