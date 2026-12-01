def isVepToolIncluded() {
    return isToolIncluded("vep")
}

def isExomiserToolIncluded() {
    return isToolIncluded("exomiser")
}

def isToolIncluded(tool) {
    return params.tools && params.tools.split(",").contains(tool)
}

// The exomiser analysis file for a sequencing type: exomiser_analysis_wes for WES,
// exomiser_analysis_wgs otherwise.
def exomiserAnalysisFile(sequencing_type) {
    return file(sequencing_type == 'WES' ? params.exomiser_analysis_wes : params.exomiser_analysis_wgs)
}

// The pathogenicitySources an exomiser analysis file lists (YAML, or JSON).
def exomiserPathogenicitySources(analysis_file) {
    def analysis = new org.yaml.snakeyaml.Yaml().load(file(analysis_file).text)
    return (analysis instanceof Map ? (analysis.pathogenicitySources ?: []) : []).collect { source -> source.toString() }
}

// Fails the run when the analysis file of a sequencing type lists REMM or CADD but the
// parameters that locate their data aren't set. Exomiser 14 then starts anyway and only
// fails during the analysis, after the whole pipeline has run up to it.
def validateExomiserDataSources(sequencing_type) {
    def analysis_file = exomiserAnalysisFile(sequencing_type)
    def sources = exomiserPathogenicitySources(analysis_file)
    def required = [
        REMM: ['exomiser_remm_version', 'exomiser_remm_filename'],
        CADD: ['exomiser_cadd_version', 'exomiser_cadd_snv_filename', 'exomiser_cadd_indel_filename'],
    ]
    def problems = required.findAll { source, _names -> source in sources }.collectMany { source, names ->
        def unset = names.findAll { name -> !params[name] }
        unset ? ["it lists ${source} in pathogenicitySources, but ${unset.join(' and ')} ${unset.size() == 1 ? "isn't" : "aren't"} set"] : []
    }
    if (problems) {
        def analysis_param = sequencing_type == 'WES' ? 'exomiser_analysis_wes' : 'exomiser_analysis_wgs'
        def message = ["Exomiser can't run the analysis file for the ${sequencing_type} families (${analysis_file}):"]
        message += problems.collect { problem -> "  - ${problem}" }
        message << "These parameters locate the scores in exomiser_data_dir (see docs/reference_data.md); without them, Exomiser fails partway through its analysis."
        message << "Set them, or set ${analysis_param} to an analysis file without these sources."
        error(message.join('\n'))
    }
}

// Fails the run when the PED doesn't match the family VCF, before slivar misreads
// the family:
//   - every VCF sample needs a PED row under the same ID: slivar ignores a sample
//     without one, and with no affected child matched it fails late and unclearly;
//   - a parent named for a sequenced sample must be in the VCF, or written as 0:
//     slivar (0.3.1) drops a child's link to its mother when the named father is
//     absent, so inheritance and parental-origin tags go silently missing or wrong.
// Rows for relatives who aren't in the VCF are allowed and not checked.
// warn_only (--skip_ped_validation): report the problems as a warning and continue.
def validatePedAgainstVcf(family_id, vcf, ped, warn_only = false) {
    def vcf_samples = vcfSampleNames(vcf)
    def rows = ped.readLines()
        .findAll { line -> !line.startsWith('#') }
        .collect { line -> line.trim().split(/\s+/) }
        .findAll { cols -> cols.size() >= 4 }
    def ped_samples = rows.collect { cols -> cols[1] }
    def problems = []

    def without_row = vcf_samples.findAll { sample -> !(sample in ped_samples) }
    if (without_row) {
        problems << "VCF samples without a PED row: ${without_row.join(', ')} (the PED must use the VCF's sample IDs)"
    }
    rows.findAll { cols -> cols[1] in vcf_samples }.each { cols ->
        [father: cols[2], mother: cols[3]].each { role, parent ->
            if (parent != '0' && !(parent in vcf_samples)) {
                problems << "${cols[1]}'s ${role} '${parent}' isn't in the VCF (write an unsequenced parent as 0)"
            }
        }
    }

    if (problems) {
        def message = ["Family '${family_id}': the PED file doesn't match the family VCF (${ped}):"]
        message += problems.collect { problem -> "  - ${problem}" }
        message << "Samples in the VCF: ${vcf_samples.join(', ')}."
        message << "slivar would leave out or misread these family members, so inheritance and parental-origin tags would be missing or wrong."
        if (warn_only) {
            message << "--skip_ped_validation is set, so slivar runs anyway."
            log.warn(message.join('\n'))
        } else {
            message << "To run anyway, with this as a warning, set --skip_ped_validation."
            error(message.join('\n'))
        }
    }
}

// Sample names from the VCF header's #CHROM line (bgzipped or plain).
def vcfSampleNames(vcf) {
    def input = vcf.toString().endsWith('.gz') ? new java.util.zip.GZIPInputStream(vcf.newInputStream()) : vcf.newInputStream()
    return input.withReader { reader ->
        def line
        while ((line = reader.readLine()) != null) {
            if (line.startsWith('#CHROM')) {
                return line.split('\t').drop(9) as List
            }
            if (!line.startsWith('#')) {
                break
            }
        }
        return []
    }
}
