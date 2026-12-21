[![nf-test](https://img.shields.io/badge/unit_tests-nf--test-337ab7.svg)](https://www.nf-test.com)
[![Nextflow](https://img.shields.io/badge/version-%E2%89%A524.10.5-green?style=flat&logo=nextflow&logoColor=white&color=%230DC09D&link=https%3A%2F%2Fnextflow.io)](https://www.nextflow.io/)
[![run with docker](https://img.shields.io/badge/run%20with-docker-0db7ed?labelColor=000000&logo=docker)](https://www.docker.com/)
[![run with singularity](https://img.shields.io/badge/run%20with-singularity-1d355c.svg?labelColor=000000)](https://sylabs.io/docs/)

<!-- HIDDING BECAUSE NOT SUPPORTED YET
[![run with conda](http://img.shields.io/badge/run%20with-conda-3EB049?labelColor=000000&logo=anaconda)](https://docs.conda.io/en/latest/)
-->

## Introduction

**Ferlab-Ste-Justine/snv-post-processing** is a bioinformatics pipeline designed for family-based analysis of GVCFs from multiple samples.
It performs joint genotyping, tags low-quality variants, and optionally annotates the final vcf data using vep and/or prioritize variant using exomiser.

The pipeline can be started from different entry points depending on your needs:

- **From joint genotyping** (default): Start with GVCF files
- **From normalization**: Start with already filtered VCF files
- **From annotation**: Start with normalized VCF files
- **From exomiser**: Start with annotated VCF files
- **From inheritance**: Start with VEP-annotated VCF files and tag variants by mode of inheritance with slivar

### Summary:

1. Standardize input vcf files using bcftools view
2. Merge each family's gVCFs with [bcftools merge](https://samtools.github.io/bcftools/bcftools.html#merge), which keeps each member's own genotypes and filters (e.g. DRAGEN's); each member's FILTER is first copied into `FORMAT/FT`, which the merge keeps per sample

Or, with `genotyping_method` `gatk`, step 2 is replaced by:

- Remove fake MNPs and duplicated positions using bcftools (optional)
- Combine .gvcf
- [Joint-genotyping](https://gatk.broadinstitute.org/hc/en-us/articles/360037057852-GenotypeGVCFs)
- Tag false positive variants with either:
  - For whole genome sequencing data: [Variant quality score recalibration (VQSR)](https://gatk.broadinstitute.org/hc/en-us/articles/360036510892-VariantRecalibrator)
  - For whole exome sequencing data: [Hard-Filtering](https://gatk.broadinstitute.org/hc/en-us/articles/360036733451-VariantFiltration)

3. Normalize with bcftools
4. Optionnally annotate variants with [Variant effect predictor (VEP)](https://useast.ensembl.org/info/docs/tools/vep/index.html) and download reference cache (if not provided)
5. Optionnally tag variants by mode of inheritance and identify compound heterozygotes with [slivar-rs](https://github.com/dmorais/Slivar-rs), a Rust port of [slivar](https://github.com/brentp/slivar), when VEP is run and a family PED file is provided
6. Optionnally integrate phenotype data to annotate, filter and prioritise variants likely to be disease-causing with [exomiser](https://www.sanger.ac.uk/tool/exomiser/). WGS families get Exomiser's genome analysis (Genomiser), which also scores non-coding variants with REMM

### Workflow subway schema

The full Ferlab workflow is shown in the image below, including the steps applicable prior to this pipeline. The steps relevant to the Ferlab-Ste-Justine/snv-post-processing correspond to the post-processing block.
![PostProcessingDiagram](docs/images/ferlab_workflow.svg)

This schema was done using [inkscape](https://inkscape.org/) with the good pratices recommended by the nf-core community. See [nf-core Graphic Design](https://nf-co.re/docs/guidelines/graphic_design).

## Usage

Here is an example nextflow command to run the pipeline:

```bash
nextflow run -c cluster.config Ferlab-Ste-Justine/snv-post-processing -r "v4.0.0" \
    -params-file params.json  \
   --input samplesheet.csv \
   --outdir results/dir \
   --tools vep,exomiser
```

To start from a specific step, use the `--step` parameter:

```bash
# Start from normalization step
nextflow run -c cluster.config Ferlab-Ste-Justine/snv-post-processing -r "v4.0.0" \
    --step normalize \
    --input samplesheet.csv \
    --outdir results/dir \
    --tools vep
```

> [!NOTE]
> If you are new to nextflow and nf-core, please refer to [this page](https://nf-co.re/docs/usage/installation) on how to set-up nextflow.

> [!WARNING]
> Please provide pipeline parameters via the CLI or nextflow `-params-file` option. Custom config files including those provided by the `-c` nextflow option can be used to provide any configuration _**except for parameters**_;
> see [docs](https://nf-co.re/usage/configuration#custom-configuration-files).

For more details, see [docs/usage.md](docs/usage.md) and [docs/reference_data.md](docs/reference_data.md).

### Stub mode and quick tests

The `-stub` (or `-stub-run`) option can be added to run the "stub" block of processes instead of the "script" block. This can be helpful for testing.

To test your setup in stub mode, simply run `nextflow run Ferlab-Ste-Justine/snv-post-processing -profile test,docker -stub`.

For tests with real data, see documentation in the [test configuration profile](conf/test.config).
The test data is expected to be accessible locally under the launch directory. Before testing the pipeline, verify that the test-data directory exists.

## Pipeline Output

Path to output directory must be specified via the `outdir` parameter.

By default, all pipeline outputs are written to this directory. However, you can specify separate output directories for vep and exomiser results using the `vep_outdir` and `exomiser_outdir` parameters, respectively.

See [docs/output.md](docs/output.md) for more details about pipeline outputs.

## Credits

Ferlab-Ste-Justine/snv-post-processing was originally written by Damien Geneste, David Morais, Felix-Antoine Le Sieur, Jeremy Costanza, Lysiane Bouchard, Georgette Femerling, Julien Tremblay.

## Contributions and Support

If you would like to contribute to this pipeline, please see the [contributing guidelines](.github/CONTRIBUTING.md).

## Resources

The documentation of the various tools used in this workflow are available here:

[Nextflow](https://www.nextflow.io/docs/latest/index.html)

[bcftools](https://samtools.github.io/bcftools/bcftools.html)

[igenomes](https://support.illumina.com/sequencing/sequencing_software/igenome.html)

**GATK**:

- [CombineGVCFs](https://gatk.broadinstitute.org/hc/en-us/articles/360037593911-CombineGVCFs)
- [GenotypeGVCFs](https://gatk.broadinstitute.org/hc/en-us/articles/360037057852-GenotypeGVCFs)
- [VariantRecalibrator](https://gatk.broadinstitute.org/hc/en-us/articles/360035531612-Variant-Quality-Score-Recalibration-VQSR)
- [VariantFiltration](https://gatk.broadinstitute.org/hc/enus/articles/360041850471-VariantFiltration)
- [HardFiltering](https://gatk.broadinstitute.org/hc/en-us/articles/360035531112--How-to-Filter-variants-either-with-VQSR-or-by-hard-filtering)

[VEP](https://useast.ensembl.org/info/docs/tools/vep/script/vep_options.html)

[slivar-rs](https://github.com/dmorais/Slivar-rs) (a Rust port of [slivar](https://github.com/brentp/slivar/wiki))

[EXOMISER](https://exomiser.readthedocs.io/en/latest/)

## Citations

This pipeline uses code and infrastructure developed and maintained by the [nf-core](https://nf-co.re) community, reused here under the [MIT license](https://github.com/nf-core/tools/blob/master/LICENSE).

> **The nf-core framework for community-curated bioinformatics pipelines.**
>
> Philip Ewels, Alexander Peltzer, Sven Fillinger, Harshil Patel, Johannes Alneberg, Andreas Wilm, Maxime Ulysse Garcia, Paolo Di Tommaso & Sven Nahnsen.
>
> _Nat Biotechnol._ 2020 Feb 13. doi: [10.1038/s41587-020-0439-x](https://dx.doi.org/10.1038/s41587-020-0439-x).
