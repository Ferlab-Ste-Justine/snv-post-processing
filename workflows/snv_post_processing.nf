/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT MODULES / SUBWORKFLOWS / FUNCTIONS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

//modules and subworkflows
include { softwareVersionsToYAML  } from '../subworkflows/nf-core/utils_nfcore_pipeline'
include { SANITIZE_GVCF_RECORDS   } from "../subworkflows/local/sanitize_gvcf_records"
include { VQSR                    } from "../subworkflows/local/vqsr"
include { SLIVAR_INHERITANCE      } from '../subworkflows/local/slivar_inheritance'
include { BCFTOOLS_VIEW           } from '../modules/nf-core/bcftools/view/main'
include { EXOMISER                } from '../modules/local/exomiser'
include { SPLIT_MULTIALLELICS     } from '../modules/local/split_multiallelics/main'
include { VCF_ANNOTATE_ENSEMBLVEP } from '../subworkflows/nf-core/vcf_annotate_ensemblvep/main'
include { VEP_RS                  } from '../modules/local/vep_rs/main'
include { COMBINEGVCFS            } from '../modules/local/combine_gvcfs'
include { BCFTOOLS_MERGE_GVCFS    } from '../modules/local/bcftools_merge_gvcfs/main'
include { GVCF_FILTER_TO_FT       } from '../modules/local/gvcf_filter_to_ft/main'
include { GATK4_GENOTYPEGVCFS     } from '../modules/nf-core/gatk4/genotypegvcfs'
include { GATK4_VARIANTFILTRATION } from '../modules/nf-core/gatk4/variantfiltration'
include { ENSEMBLVEP_DOWNLOAD     } from '../modules/nf-core/ensemblvep/download/main'
include { CHANNEL_CREATE_CSV as CHANNEL_CREATE_CSV_VEP      } from '../subworkflows/local/channel_create_csv'
include { CHANNEL_CREATE_CSV as CHANNEL_CREATE_CSV_GENOTYPE } from '../subworkflows/local/channel_create_csv'
include { CHANNEL_CREATE_CSV as CHANNEL_CREATE_CSV_EXOMISER } from '../subworkflows/local/channel_create_csv'
//functions
include { isExomiserToolIncluded  } from '../subworkflows/local/utils_nfcore_snv_post_processing_pipeline/utils'
include { isVepToolIncluded       } from '../subworkflows/local/utils_nfcore_snv_post_processing_pipeline/utils'
include { isToolIncluded          } from '../subworkflows/local/utils_nfcore_snv_post_processing_pipeline/utils'
include { validatePedAgainstVcf   } from '../subworkflows/local/utils_nfcore_snv_post_processing_pipeline/utils'
include { exomiserAnalysisFile    } from '../subworkflows/local/utils_nfcore_snv_post_processing_pipeline/utils'
include { validateExomiserDataSources } from '../subworkflows/local/utils_nfcore_snv_post_processing_pipeline/utils'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    PIPELINE-LOCAL PROCESS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

process writemeta {

    publishDir "${params.outdir}/pipeline_info/", mode: 'copy', overwrite: 'true'
    output:
    path("metadata.txt")

    script:
    """
    cat <<EOF > metadata.txt
    Work Dir : ${workflow.workDir}
    UserName : ${workflow.userName}
    ConfigFiles : ${workflow.configFiles}
    Container : ${workflow.container}
    Start date : ${workflow.start}
    Command Line : ${workflow.commandLine}
    Revision : ${workflow.revision}
    CommitId : ${workflow.commitId}
    """

    stub:
    """
    touch metadata.txt
    """
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    RUN MAIN WORKFLOW
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow SNV_POST_PROCESSING {

    take:
    ch_samplesheet

    main:
    //Local Temp Params
    def pathReferenceGenomeFasta        = file(params.referenceGenome + "/" + params.referenceGenomeFasta)
    def pathReferenceGenomeFai          = file(pathReferenceGenomeFasta + ".fai")
    def pathIntervalFile                = params.intervalsFile ? file(params.intervalsFile) : []
    def pathReferenceDict               = file("${params.referenceGenome}/${file(params.referenceGenomeFasta).baseName}.dict")
    def dbsnpFile                       = params.dbsnpFile ? file(params.dbsnpFile) : []
    def dbsnpFileIndex                  = params.dbsnpFileIndex ? file(params.dbsnpFileIndex) : []
    def exomiserLocalFrequencyFile      = params.exomiser_local_frequency_path ? file(params.exomiser_local_frequency_path) : []
    // Derive the index path from the local-frequency path when not explicitly provided.
    def exomiserLocalFrequencyIndexFile = params.exomiser_local_frequency_index_path
        ? file(params.exomiser_local_frequency_index_path)
        : (params.exomiser_local_frequency_path ? file("${params.exomiser_local_frequency_path}.tbi") : [])
    def slivarRegionsBed                = params.slivar_regions_bed ? file(params.slivar_regions_bed) : []
    def slivarExcludeBed                = params.slivar_exclude_bed ? file(params.slivar_exclude_bed) : []
    def gnomadGnotate                   = params.slivar_gnomad_gnotate ? file(params.slivar_gnomad_gnotate) : []
    def topmedGnotate                   = params.slivar_topmed_gnotate ? file(params.slivar_topmed_gnotate) : []
    def slivarGnotateFiles              = [gnomadGnotate, topmedGnotate].findAll{ f -> f }
    def slivarJs                        = params.slivar_js ? file(params.slivar_js) : []

    // vep_annotation ('merged'/'refseq'/unset) selects the cache flavor. ENSEMBLVEP_DOWNLOAD's
    // `vep_install --SPECIES` expects the flavor baked into the species name (e.g.
    // "homo_sapiens_merged"), so vep_species_download reconstructs that. The annotation `vep
    // --species` flag is different: VEP rejects a "_merged"/"_refseq" suffix there and instead
    // wants the plain species name, with --merged/--refseq (added conditionally in
    // conf/modules.config based on vep_annotation) selecting the matching cache subdirectory.
    // See BIOINFO-220.
    def vep_species            = params.vep_species ?: 'homo_sapiens'
    def vep_cache_flavor       = params.vep_annotation ?: ''
    def vep_species_download   = vep_cache_flavor ? "${vep_species}_${vep_cache_flavor}" : vep_species

    // Aggregated version YAML emitted by every called subworkflow/process; flushed at the end via softwareVersionsToYAML.
    ch_versions = channel.empty()

    // Channels that may be assigned inside `if` branches and read by later branches.
    // Declaring them up-front makes the data-flow explicit and avoids "leaks into workflow scope".
    ch_output_from_tagArtifacts       = channel.empty()
    ch_output_from_splitMultiAllelics = channel.empty()
    ch_output_from_vep                = channel.empty()

    channel
        .fromList(workflow.configFiles)
        .collectFile(storeDir: "${params.outdir}/pipeline_info/configs", cache: false)

    writemeta()

    /*
    ================================================================================
        STAGE 1 — Joint genotyping (gVCFs → multi-sample VCF + artifact tagging)
    ================================================================================
    */

    if (params.step == 'genotype') {

        //Standardize input VCFs: locate tbi if present, run BCFTOOLS_VIEW to normalize format/extension
        ch_view_input = ch_samplesheet.map{ meta, vcf ->
            def tbi = file(vcf + ".tbi")
            [meta, vcf, tbi.exists() ? tbi : []]
        }
        BCFTOOLS_VIEW(ch_view_input, [], [], [])
        ch_vcf_tbi_standardized = BCFTOOLS_VIEW.out.vcf.join(BCFTOOLS_VIEW.out.index)

        // genotyping_method 'bcftools_merge' (BIOINFO-265) merges each family's gVCFs without
        // re-genotyping: each member keeps its caller's GT and FILTER, and nothing is recalibrated.
        def mergeGvcfs = params.genotyping_method == 'bcftools_merge'

        //Optionally sanitize malformed/duplicate gVCF records (see BIOINFO-222). A workaround for
        //GATK only: it drops the records without <NON_REF>, which are real calls bcftools merges.
        if (params.gvcf_filtering && !mergeGvcfs) {
            ch_input_sanitize_gvcf = ch_vcf_tbi_standardized.map{ meta, vcf, _tbi -> [meta, vcf] }
            SANITIZE_GVCF_RECORDS(ch_input_sanitize_gvcf, [[id: 'reference'], pathReferenceGenomeFasta])
            ch_output_from_sanitize_gvcf = SANITIZE_GVCF_RECORDS.out.vcf_tbi
        } else {
            ch_output_from_sanitize_gvcf = ch_vcf_tbi_standardized
        }

        // The merge keeps one FILTER per row, but FORMAT fields per sample: copying each gVCF's
        // FILTER into FORMAT/FT first keeps each member's own filter (BIOINFO-265).
        if (mergeGvcfs) {
            GVCF_FILTER_TO_FT(ch_output_from_sanitize_gvcf)
            ch_versions = ch_versions.mix(GVCF_FILTER_TO_FT.out.versions)
            ch_gvcfs_to_group = GVCF_FILTER_TO_FT.out.vcf.join(GVCF_FILTER_TO_FT.out.tbi)
        } else {
            ch_gvcfs_to_group = ch_output_from_sanitize_gvcf
        }

        ch_grouped_by_family = ch_gvcfs_to_group
            //Attach a familyId groupKey so groupTuple knows when each family is complete
            .map{ meta, vcf, tbi -> tuple(groupKey(meta.familyId, meta.sampleSize), meta, vcf, tbi) }
            .groupTuple()
            .map{ _familyId, meta, vcf, tbi ->
                //now that samples are grouped together, we no longer follow sample in meta, and the id no longer needs the sampleId
                def updated_meta = meta[0].findAll{ entry -> !["sample", "id"].contains(entry.key) }
                updated_meta["id"] = updated_meta.familyId
                [updated_meta, vcf.flatten(), tbi.flatten()]
            }

        if (mergeGvcfs) {
            // Replaces COMBINEGVCFS, GATK4_GENOTYPEGVCFS and the artifact tagging below, for every
            // family, single-sample ones included.
            BCFTOOLS_MERGE_GVCFS(ch_grouped_by_family, [[id: 'reference'], pathReferenceGenomeFasta, pathReferenceGenomeFai], pathIntervalFile)
            ch_versions = ch_versions.mix(BCFTOOLS_MERGE_GVCFS.out.versions)
            ch_output_from_tagArtifacts = BCFTOOLS_MERGE_GVCFS.out.vcf.join(BCFTOOLS_MERGE_GVCFS.out.tbi)
        } else {
            ch_families_by_size = ch_grouped_by_family
                //Combine per-sample gVCF files into a multi-sample gVCF file (only for families with >1 sample)
                .branch{ meta, vcf, tbi ->
                solo: meta.sampleSize == 1
                    return [meta, vcf, tbi]
                family:  meta.sampleSize  > 1
                    return [meta, vcf, tbi]
            }

            COMBINEGVCFS(ch_families_by_size.family, pathReferenceGenomeFasta, pathReferenceGenomeFai, pathReferenceDict, pathIntervalFile)
            ch_versions = ch_versions.mix(COMBINEGVCFS.out.versions)
            ch_output_from_combinegvcf = COMBINEGVCFS.out.combined_gvcf
                .join(COMBINEGVCFS.out.tbi)
                .mix(ch_families_by_size.solo)

            //Perform joint genotyping on one or more samples
            ch_input_for_genotypegvcf = ch_output_from_combinegvcf.map{ meta, vcf, tbi -> [meta, vcf, tbi, pathIntervalFile, []] }
            GATK4_GENOTYPEGVCFS(
                ch_input_for_genotypegvcf,
                [[id: 'reference'], pathReferenceGenomeFasta],
                [[id: 'reference'], pathReferenceGenomeFai],
                [[id: 'reference'], pathReferenceDict],
                [[id: 'dbsnp'],     dbsnpFile],
                [[id: 'dbsnp_idx'], dbsnpFileIndex]
            )
            ch_output_from_genotypegvcf = GATK4_GENOTYPEGVCFS.out.vcf.join(GATK4_GENOTYPEGVCFS.out.tbi)

            //Tag variants that are probable artifacts.
            //WGS data goes through VQSR; WES data is hard-filtered via GATK4_VARIANTFILTRATION.
            ch_by_seqtype = ch_output_from_genotypegvcf.branch{ meta, vcf, tbi ->
                wgs: meta.sequencingType == "WGS"
                    return [meta, vcf, tbi]
                wes: meta.sequencingType == "WES"
                    return [meta, vcf, tbi]
            }

            // Expand the user-facing VQSR resource maps into the three flat channels the subworkflow expects.
            // VCF and index paths are resolved against params.broad.
            def snpResources   = params.vqsr_snp_resources
            def indelResources = params.vqsr_indel_resources

            ch_snp_resource_vcfs     = snpResources.collect{ r -> file("${params.broad}/${r.vcf}") }
            ch_snp_resource_tbis     = snpResources.collect{ r -> file("${params.broad}/${r.index}") }
            ch_snp_resource_labels   = snpResources.collect{ r -> "--resource:${r.labels} ${file(r.vcf).getFileName()}".toString() }
            ch_indel_resource_vcfs   = indelResources.collect{ r -> file("${params.broad}/${r.vcf}") }
            ch_indel_resource_tbis   = indelResources.collect{ r -> file("${params.broad}/${r.index}") }
            ch_indel_resource_labels = indelResources.collect{ r -> "--resource:${r.labels} ${file(r.vcf).getFileName()}".toString() }

            VQSR(
                ch_by_seqtype.wgs,
                ch_snp_resource_vcfs,
                ch_snp_resource_tbis,
                ch_snp_resource_labels,
                ch_indel_resource_vcfs,
                ch_indel_resource_tbis,
                ch_indel_resource_labels,
                pathReferenceGenomeFasta,
                pathReferenceGenomeFai,
                pathReferenceDict
            )
            ch_versions = ch_versions.mix(VQSR.out.versions)

            GATK4_VARIANTFILTRATION(
                ch_by_seqtype.wes,
                [[id: 'reference'], pathReferenceGenomeFasta],
                [[id: 'reference'], pathReferenceGenomeFai],
                [[id: 'reference'], pathReferenceDict],
                [[:], []] // gzi: only needed for a bgzipped fasta
            )
            ch_variantfiltration_output = GATK4_VARIANTFILTRATION.out.vcf
                .join(GATK4_VARIANTFILTRATION.out.tbi)

            ch_output_from_tagArtifacts = VQSR.out.vcf_tbi.mix(ch_variantfiltration_output)
        }
    }

    /*
    ================================================================================
        STAGE 2 — Normalization (VCF → split multi-allelics VCF)
    ================================================================================
    */

    if (params.step in ['genotype', 'normalize']) {
        vcf_for_norm = params.step == 'genotype'
            ? ch_output_from_tagArtifacts
            : ch_samplesheet // ch_samplesheet will be the csv retrieved from outdir

        //normalize variants
        SPLIT_MULTIALLELICS(vcf_for_norm, [[id: 'reference'], pathReferenceGenomeFasta])
        ch_versions = ch_versions.mix(SPLIT_MULTIALLELICS.out.versions)
        // Haploid GTs (DRAGEN's male non-PAR X/Y calls) are kept: only slivar's input is made
        // diploid, inside SLIVAR_INHERITANCE.
        ch_output_from_splitMultiAllelics = SPLIT_MULTIALLELICS.out.vcf.join(SPLIT_MULTIALLELICS.out.tbi)

        if (params.save_genotyped || !params.tools) {
            CHANNEL_CREATE_CSV_GENOTYPE(ch_output_from_splitMultiAllelics, "normalized_genotypes", params.outdir, [])
        }
    }

    /*
    ================================================================================
        STAGE 3 — Variant annotation and prioritization (VEP, Slivar, Exomiser)
    ================================================================================
    */

    // VEP runs when listed in tools, and always at --step annotation.
    def vepRuns = (params.step in ['genotype', 'normalize'] && isVepToolIncluded()) || params.step == 'annotation'

    if (vepRuns) {

        vcf_for_vep = params.step in ['genotype', 'normalize']
            ? ch_output_from_splitMultiAllelics
            : ch_samplesheet // ch_samplesheet will be the csv retrieved from outdir

        // Annotating variants with Ensembl VEP or vep-rs (annotation_method, BIOINFO-265). Both
        // take the same options and publish under the same names (conf/modules.config).
        if (params.annotation_method == 'vep_rs') {
            VEP_RS(
                vcf_for_vep.map{ meta, vcf, _tbi -> [meta, vcf] },
                [[id: 'reference'], pathReferenceGenomeFasta, pathReferenceGenomeFai],
                params.vep_genome,
                vep_species,
                params.vep_cache_version,
                file(params.vep_rs_cache)
            )
            ch_output_from_vep = VEP_RS.out.vcf.join(VEP_RS.out.tbi, failOnDuplicate: true, failOnMismatch: true)
            ch_versions = ch_versions.mix(VEP_RS.out.versions)
        } else {
            // Download VEP cache if download = true. Assuming we want to download even if cache provided.
            if (params.download_cache) {
                ensemblvep_info = channel.of([ [ id: "${params.vep_cache_version}_${params.vep_genome}" ], params.vep_genome, vep_species_download, params.vep_cache_version ])
                ENSEMBLVEP_DOWNLOAD(ensemblvep_info)
                vep_cache = ENSEMBLVEP_DOWNLOAD.out.cache.collect().map{ _meta, cache -> [ cache ] }.first()
            } else {
                vep_cache = file(params.vep_cache)
            }

            VCF_ANNOTATE_ENSEMBLVEP(
                vcf_for_vep.map{ meta, vcf, _tbi -> [meta, vcf, []] },  // meta, vcf, optional_custom_files
                [[id: 'reference'], pathReferenceGenomeFasta],                        // meta2, fasta
                params.vep_genome,
                vep_species,
                params.vep_cache_version,
                vep_cache,
                []                                                       // extra files
            )
            ch_output_from_vep = VCF_ANNOTATE_ENSEMBLVEP.out.vcf_tbi
        }

        CHANNEL_CREATE_CSV_VEP(ch_output_from_vep, "ensemblvep", params.outdir, params.vep_outdir ?: [])
    }

    if (isToolIncluded('slivar') || params.step == 'inheritance') {
        if (params.step == 'inheritance') {
            log.info("Step 'inheritance': assuming input VCF is already VEP-annotated")
            ch_vcf_slivar = ch_samplesheet
        } else {
            ch_vcf_slivar = ch_output_from_vep
        }

        ch_slivar_input = ch_vcf_slivar
            .filter{ meta, _vcf, _tbi ->
                if (!meta.familyPed) {
                    log.warn("Skipping slivar inheritance for family '${meta.familyId}': no familyPed (PED file) provided in the samplesheet.")
                }
                meta.familyPed
            }
            .map{ meta, vcf, tbi ->
                def ped = file(meta.familyPed)
                validatePedAgainstVcf(meta.familyId, vcf, ped, params.skip_ped_validation)
                [meta, vcf, tbi, ped]
            }

        SLIVAR_INHERITANCE(ch_slivar_input, slivarRegionsBed, slivarExcludeBed, slivarGnotateFiles, slivarJs)
        ch_versions = ch_versions.mix(SLIVAR_INHERITANCE.out.versions)
    }

    // --step inheritance only runs slivar: say so rather than skip exomiser without a word.
    if (params.step == 'inheritance' && isExomiserToolIncluded()) {
        log.warn("Skipping exomiser: --step inheritance only runs slivar. To run exomiser on these VCFs, launch a separate run with --step exomiser.")
    }

    if ((isExomiserToolIncluded() && params.step != 'inheritance') || params.step == 'exomiser') {

        // Exomiser reads the VEP output only when exomiser_start_from_vep is set and VEP runs;
        // otherwise the normalized VCFs: this run's own, or at --step annotation the input
        // VCFs, which are already normalized. Reading the output of a stage that didn't run
        // would leave Exomiser with no input and skip it without a word.
        if (params.step == 'exomiser') {
            ch_exomiser_input = ch_samplesheet
        } else if (params.exomiser_start_from_vep && vepRuns) {
            log.info("Running the exomiser analysis using the vep annotated vcf file as input")
            ch_exomiser_input = ch_output_from_vep
        } else {
            ch_exomiser_input = params.step == 'annotation' ? ch_samplesheet : ch_output_from_splitMultiAllelics
        }

        // Check the REMM/CADD parameters each analysis file needs now, from the samplesheet,
        // rather than when exomiser fails on them after genotyping and VEP. Only for the
        // sequencing types of the families exomiser will run on (those with a phenopacket).
        ch_samplesheet
            .map { row -> row[0] }
            .filter { meta -> meta.familyPheno }
            .map { meta -> meta.sequencingType }
            .unique()
            .map { sequencingType -> validateExomiserDataSources(sequencingType) }

        def remm_input = params.exomiser_remm_version
            ? [params.exomiser_remm_version, params.exomiser_remm_filename]
            : ["", ""]
        def cadd_input = params.exomiser_cadd_version
            ? [params.exomiser_cadd_version, params.exomiser_cadd_snv_filename, params.exomiser_cadd_indel_filename]
            : ["", "", ""]

        // Keep only families that supplied a phenopacket; attach the right analysis YAML per sequencing type.
        ch_input_for_exomiser = ch_exomiser_input
            .filter{ meta, _vcf, _tbi ->
                if (!meta.familyPheno) {
                    log.warn("Skipping exomiser for family '${meta.familyId}': no familyPheno (phenopacket) provided in the samplesheet.")
                }
                meta.familyPheno
            }
            .map{ meta, vcf, tbi -> [
                meta,
                vcf,
                tbi,
                file(meta.familyPheno),
                exomiserAnalysisFile(meta.sequencingType)
            ]}

        EXOMISER(
            ch_input_for_exomiser,
            file(params.exomiser_data_dir),
            params.exomiser_genome,
            params.exomiser_data_version,
            [exomiserLocalFrequencyFile, exomiserLocalFrequencyIndexFile],
            remm_input,
            cadd_input
        )
        ch_versions = ch_versions.mix(EXOMISER.out.versions)

        CHANNEL_CREATE_CSV_EXOMISER(
            EXOMISER.out.vcf.join(EXOMISER.out.tbi, failOnDuplicate: true, failOnMismatch: true),
            "exomiser",
            params.outdir,
            params.exomiser_outdir ?: []
        )
    }

    // Collate and write the aggregated software versions for MultiQC: the versions.yml files
    // collected in ch_versions (local modules), plus what nf-core modules send to the `versions`
    // topic, either as versions.yml files or as [process, tool, version] tuples.
    // No `def` on topic_versions: in this workflow, Nextflow 24.10 rejects
    // `def topic_versions = channel.topic(...)` ("Variable `channel` already defined").
    topic_versions = channel.topic("versions")
        .distinct()
        .branch { entry ->
            versions_file: entry instanceof Path
            versions_tuple: true
        }

    def topic_versions_string = topic_versions.versions_tuple
        .map { process, tool, version ->
            [ process[process.lastIndexOf(':')+1..-1], "  ${tool}: ${version}" ]
        }
        .groupTuple(by:0)
        .map { process, tool_versions ->
            tool_versions.unique().sort()
            "${process}:\n${tool_versions.join('\n')}"
        }

    softwareVersionsToYAML(ch_versions.mix(topic_versions.versions_file))
        .mix(topic_versions_string)
        .collectFile(
            storeDir: "${params.outdir}/pipeline_info",
            name:     'snv-post-processing_software_mqc_versions.yml',
            sort:     true,
            newLine:  true
        )

    emit:
    versions = ch_versions
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    THE END
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
