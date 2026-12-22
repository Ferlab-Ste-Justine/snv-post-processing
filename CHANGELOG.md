# Ferlab-Ste-Justine/snv-post-processing: Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### `Added`

- [#127](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/127) BIOINFO-265: New parameter `genotyping_method`. With `bcftools_merge`, the genotype step merges each family's gVCFs with `bcftools merge -g -m 'all*'` in place of CombineGVCFs, GenotypeGVCFs and VQSR or the hard filters, so each member keeps its caller's GT and FILTER (e.g. DRAGEN's) and nothing is re-genotyped. A merged row is PASS when any member is PASS (`-F x`), and each member's own FILTER is kept in `FORMAT/FT`: the new `GVCF_FILTER_TO_FT` module copies each gVCF record's FILTER into it before the merge, which keeps FORMAT fields per sample. `gvcf_filtering` doesn't apply to this route; `intervalsFile` does. It is the new default (see `Changed`). See `modules/local/bcftools_merge_gvcfs` and `modules/local/gvcf_filter_to_ft` (with nf-tests), docs/usage.md, and a new route in `tests/stub.nf.test`.

- [#126](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/126) BIOINFO-263: Development only: with the new hidden `vep_rs` parameter, the pipeline also annotates with [vep-rs](https://github.com/natera-open-source/vep-rs), a Rust reimplementation of Ensembl VEP, beside Ensembl VEP, on the same input and with the same options (now shared in one `withName: 'ENSEMBLVEP_VEP|VEP_RS'` block of `conf/modules.config`). Its output goes to `<outdir>/vep_rs/` and nothing downstream reads it, so results don't change. It needs a JSON cache, `vep_rs_cache`, converted from Ensembl VEP's with the new `scripts/build_vep_rs_cache.sh`; the run stops at launch without it. The new `scripts/compare_vep_outputs.py` compares the two VCFs' CSQ annotations. See `modules/local/vep_rs`, docs/usage.md, and two new routes in `tests/stub.nf.test`.

- [#125](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/125) BIOINFO-259: The pipeline now checks at launch that the analysis files Exomiser will run have the data they ask for: if one lists `REMM` or `CADD` in `pathogenicitySources` but an `exomiser_remm_*` or `exomiser_cadd_*` parameter that locates the data isn't set, the run stops with a message naming them. Before, Exomiser 14 started anyway and failed partway through its analysis, after genotyping and VEP. Only the sequencing types of families that have a phenopacket are checked. See `validateExomiserDataSources()` in `subworkflows/local/utils_nfcore_snv_post_processing_pipeline/utils.nf`, with nf-tests, and two new routes in `tests/stub.nf.test`.

### `Changed`

- [#132](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/132) BIOINFO-268: The slivar inheritance step runs [slivar-rs](https://github.com/dmorais/Slivar-rs) 0.3.0 (`ferlabcrsj/slivar-rs:0.3.0`), a Rust port of slivar, in place of slivar 0.3.1 (`brentp/slivar:v0.3.1`). slivar-rs reads haploid genotypes (DRAGEN's male non-PAR X/Y calls) as hemizygous calls, so `BCFTOOLS_PLUGINFIXPLOIDY`, which made the diploid copy slivar read, and `BCFTOOLS_ANNOTATE_RESTORE_PLOIDY`, which copied slivar's tags back onto the original VCF, are removed, with the nf-core `bcftools/pluginfixploidy` module. `BCFTOOLS_ANNOTATE` now publishes `slivar/variants.<family>.snv.vep.slivar.vcf.gz`, under the same name. With `publish_all`, the diploid intermediates `bcftools/variants.<family>.snv.vep.diploid.vcf.gz` and `bcftools/variants.<family>.snv.vep.slivar.diploid.vcf.gz` are gone, since nothing makes them anymore. On the test profile's three families, every inheritance, compound-het and parental-origin tag, every genotype and the summary tables are unchanged, and so are the tags on the haploid chrX test fixtures. What changes in the published VCF: `highest_impact_order` follows slivar 0.3.4's numbering, not 0.3.1's (nothing in the pipeline reads it), and INFO fields can be in another order. The bcftools that compresses slivar's output is 1.20 (was 1.13), and the software versions list `slivar-rs` in place of `slivar`. `po_adj` in `assets/slivar-functions.js` now checks for AD with `"AD" in individual`: on a record without AD, slivar-rs raises an error where slivar served the previous record's value, which would have dropped the sample's `po_*` tag. `hq1()` now checks for AD too: a call without AD isn't high quality (slivar judged it on the previous record's AD), and a VCF from a caller that writes no AD no longer stops the run with too many slivar-rs errors.

- [#132](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/132) BIOINFO-268: The slivar rules now treat a father's haploid call on non-PAR X (a `1`, as DRAGEN writes it) as hemizygous, which changes results on chrX. A daughter's X-linked compound het, with one variant from each parent, is now reported in `slivar_comphet` whatever her father's affected status, in trios and in duos with the father, as decided on 2026-12-14: its interpretation is left to the geneticists. Before, a trio never paired the father's variant, and a duo did only when he was affected. A father whose call is a diploid `1/1` is still rejected, as before. A daughter now also gets `x_linked_dominant` from an affected father who is hom-alt or hemizygous; before, the rule asked for a het father, which a male's call on non-PAR X almost never is, so the tag only came through an affected mother. The rules are `comphet_side`, `present_parent_hom_alt` and `segregating_dominant_x` in `assets/slivar-functions.js`. Nothing changes on the test profile's families or on the other test fixtures; a new subworkflow test covers these cases.

- [#127](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/127) BIOINFO-265: The `vep_rs` parameter (BIOINFO-263, unreleased) is replaced by `annotation_method`, which picks the annotation tool: `ensembl_vep` (default, unchanged) or `vep_rs`. vep-rs now runs in place of Ensembl VEP, not beside it, and its output is published where VEP's is, under the same names and in `csv/ensemblvep.csv`, so slivar, exomiser and restarts read it. `vep_rs` without `vep_rs_cache`, or with `download_cache`, stops the run at launch. Both parameters now show in `--help`. The test dataset is now V8, which adds the vep-rs JSON test cache (`data-test/reference/annotation/vep_rs`), and `tests/default.nf.test` has a new `-profile test - vep_rs` test.

- [#127](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/127) **Breaking:** BIOINFO-265: The default `genotyping_method` is now `bcftools_merge`: by default, each member keeps its caller's GT and FILTER, and CombineGVCFs, GenotypeGVCFs, VQSR and the hard filters no longer run. Set `genotyping_method` to `gatk` for the previous route.

- [#127](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/127) **Breaking:** BIOINFO-265: Genotypes keep the caller's ploidy: haploid GTs (DRAGEN's hemizygous male non-PAR X/Y calls, e.g. `1`) are no longer rewritten as diploid (`1|1`) in the normalized VCFs, VEP's output, Exomiser's input or the published slivar VCF. `bcftools +fixploidy` now runs only inside the slivar step, on a copy for slivar, which can't read haploid GTs; slivar's INFO tags are then copied back onto the VCF with the original GTs (`BCFTOOLS_ANNOTATE_RESTORE_PLOIDY` in `subworkflows/local/slivar_inheritance`). It now also runs at `--step inheritance`. `tests/fixploidy_to_vep` is removed: VEP no longer reads fixploidy's output.

- [#125](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/125) **Breaking:** BIOINFO-259: The default WGS exomiser analysis (`assets/exomiser/default_exomiser_WGS_analysis.yml`) now runs Genomiser: `REMM` is added to its `pathogenicitySources` (`[REVEL, MVP, REMM]`), as in Exomiser's own genome preset. The file already kept non-coding variants, but they had no pathogenicity score; REMM now scores them (variants of 50 bp or more excepted, which Exomiser treats as structural). Its filters and steps are unchanged, and so is the WES default. Running exomiser on WGS families with the default file now needs `exomiser_remm_version` and `exomiser_remm_filename`; set them, or set `exomiser_analysis_wgs` to an analysis file without REMM. Deployments that set `exomiser_analysis_wgs` to their own copy of the file don't get the change: add `REMM` to that copy, or drop the parameter to use the default.

### `Fixed`

- [#128](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/128) BIOINFO-266: Outside trios, a compound het could pair a variant that the sample carrying it had only a weak call for. The `het_side` input of `slivar compound-hets` was set per family: once one affected member had a good het call at a variant, slivar listed it for every affected member. A child whose own call there was weak (few alt reads, low GQ) could then get a pair with it, while the Radiant ETL drops that call, leaving the child's pair without its partner. `het_side` is now set per sample (`--sample-expr sample_het_side(sample)` in `conf/slivar.config`), from the sample's own call; the family rules don't change (no `het_side` in a family with a trio, none where an unaffected parent is hom-alt). Only families with at least two affected members and no trio are affected. See the new `comphet-two_affected` test in `subworkflows/local/slivar_inheritance/tests`.
- [#128](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/128) BIOINFO-266: In the Nextflow log, `EXOMISER` tasks now show their family ID, like the other steps, instead of a task number (`EXOMISER (CA610)`, not `EXOMISER (1)`).
- [#129](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/129) BIOINFO-269: The X-linked de novo tags (`x_linked_dominant_denovo`, `x_linked_recessive_denovo`) now need a good-quality call in every member, like `autosomal_dominant_denovo`. Before, an unaffected parent only had to be hom-ref, so a parent covered by 1 or 2 reads counted as a non-carrier, and an affected son's own call wasn't checked. `segregating_denovo_x` in `assets/slivar-functions.js` now applies `hq1`, with the male thresholds on chrX (GQ ≥ 10 instead of 20), as `segregating_recessive_x` does. Expect fewer of these tags: on chrX of the NA19240 WGS trio, 156 instead of 399. See the new `moi_tags-x_denovo_quality` test in `subworkflows/local/slivar_inheritance/tests`.
- [#130](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/130) BIOINFO-270: The parental-origin tags no longer trust a parent's weak hom-ref call. A hom-ref parent with a GQ below the threshold the de novo tags use (20, or 10 for a father on chrX) now counts as unknown, so the child gets `po_possible_denovo` or `po_unknown` instead of `po_denovo`, and `po_possible_mother` / `po_possible_father` instead of `po_mother` / `po_father`. Before, only a hom-ref call resting on 1 or 2 reads was set aside, and GQ wasn't checked. The mode-of-inheritance tags don't change.
- [#131](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/131) BIOINFO-272: With `genotyping_method` `bcftools_merge` (the default), DRAGEN gVCFs made with `--targeted-merge-vc` gave duplicate rows: a variant called by both the germline caller and a targeted caller (e.g. in RHD/RHCE, GBA, CYP21A2, LPA) was on two rows, and LPA's calls had one GT allele per KIV-2 copy (up to 54), which slivar and cyvcf2 read as `0/0`. The germline record was flagged `TargetedConflict`, so it wasn't PASS: slivar didn't tag it and Exomiser dropped it. `GVCF_FILTER_TO_FT` now drops the targeted records (`INFO/TARGETED`) and removes `TargetedConflict` from FILTER and `FT`, so the germline call is kept as PASS when it had no other filter. The `gatk` route already dropped the targeted records and doesn't change. See the new test in `modules/local/gvcf_filter_to_ft/tests`.

## [v4.0.0 - 2026-11-30]

### `Added`

- [#118](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/118) BIOINFO-239: The slivar step now sets five tags that record why a family or child can't be given a mode of inheritance, named after Radiant's `transmission_mode` values: `unknown_parents_genotype` (solos and sibships), `unknown_father_genotype` / `unknown_mother_genotype` (one parent not sequenced, including when the PED names a parent missing from the VCF), and, in complete trios, `non_carrier_proband` (child hom-ref) and `unknown_proband_genotype` (child has no call or a low-depth one). They are set alongside the existing MoI tags. See `docs/output.md`.
- [#119](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/119) BIOINFO-240: Parental-origin (`po_*`) tags are now set for duos as well as trios: every child with at least one parent in the VCF gets them. The parent who wasn't sequenced counts as unknown, as in Radiant, so a duo child mostly gets `po_possible_*` labels. The `po_*` expressions now use slivar's `--sample-expr` with a new `sample_parental_origin()` function instead of `--trio`. A mother–child duo whose PED names an unsequenced father still gets no tag, because slivar then drops the child's link to the mother too.
- [#123](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/123) BIOINFO-249: New nf-test for the `VQSR` subworkflow, which had none: the pipeline test only checked that it ran and the names of its files. It runs the real VQSR settings on the genotyped VCFs of the test profile's two WGS families (new fixtures, ~0.5 MB) and checks that each family gets its own output with all its records, that every record is scored and filtered, and that SNPs are filtered by the SNP model and indels by the INDEL model, applied in that order. The per-family PASS/filtered counts are snapshotted. A stub test covers the wiring.
- [#123](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/123) BIOINFO-249: New `tests/stub.nf.test`: the pipeline runs with `-stub` once per route (all tools, no tools, vep only, exomiser only, WES-only with `download_cache`, and each `--step` entry point), and each test checks how many tasks each process ran. A stage that silently gets no input, or runs when it shouldn't, now fails a test. Each test also snapshots the software versions report. The 11 tests take about 6 minutes.
- [#123](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/123) BIOINFO-249: The pipeline tests in `tests/default.nf.test` now snapshot the content of every published VCF, not only file names: an MD5 of the records, header excluded (the header holds paths, dates and command lines that change between runs). The full test covers every stage except Exomiser, whose scores vary slightly between identical runs; the VEP merged-cache test covers its VEP output, so a change in annotation or in which consequence gets `PICK=1` fails it. Each value equals `zcat <vcf> | grep -v '^#' | md5sum`, so a changed one can be traced from the shell.

### `Changed`

- [#108](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/108) **Breaking:** BIOINFO-220: Renamed the `download_cache_species` parameter to `vep_species` (always the plain species name, e.g. `homo_sapiens`) and added a new `vep_annotation` parameter (`merged`/`refseq`/unset) for the cache flavor, since VEP's `--species` flag never takes a `_merged`/`_refseq` suffix — that's controlled by `--merged`/`--refseq` instead. Update any `params.json`/`params.yaml` using `download_cache_species` (or a suffixed `vep_species` value from an earlier `[Unreleased]` build of this branch) to use `vep_species` + `vep_annotation` separately.
- [#108](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/108) BIOINFO-220: Bump the VEP containers (`ENSEMBLVEP_VEP`, `ENSEMBLVEP_DOWNLOAD` — now `release_114.2`/`114.2--pl5321h2a3209d_1`) and the test profile's `vep_cache_version` from 111 to 114.
- [#109](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/109) **Breaking:** BIOINFO-222: Renamed the `exclude_mnps` parameter to `gvcf_filtering`, and the `EXCLUDE_MNPS` subworkflow to `SANITIZE_GVCF_RECORDS`. The old names described removing MNPs, but that filter never actually matched anything (see `Fixed` below) — the step's real, working job has always been sanitizing malformed/duplicate gVCF records, which the new names describe accurately. Update any `params.json`/`params.yaml` using `exclude_mnps` to use `gvcf_filtering` instead.
- [#114](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/114) BIOINFO-232: `EXOMISER` now uses the official `exomiser/exomiser-cli:14.0.0-bash` image instead of the custom `ferlabcrsj/exomiser` one. The exomiser version reported in `versions.yml` is now read from the image's `exomiser-core` jar filename instead of a baked-in `/EXOMISER_VERSION.txt`, and the image's `/bin/bash` entrypoint is cleared for `EXOMISER` in the `docker` and `podman` profiles.
- [#114](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/114) BIOINFO-232: Removed the `containers/` directory (custom `exomiser` and `exomiser-13` Dockerfiles) and the three `publish_with_*.yml` workflows that built and pushed them to `ferlabcrsj/exomiser`. Images already on Docker Hub are unaffected. Custom images, if needed again, will be maintained in a dedicated repository rather than in a pipeline repository.
- [#115](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/115) **Breaking:** BIOINFO-231: Raised the minimum supported Nextflow version from 23.10.1 to 24.10.5 (`manifest.nextflowVersion` is now `!>=24.10.5, <26.0.0`), in line with the other Ferlab pipelines. Nextflow 23.10.x is no longer tested in CI and is refused at launch; upgrade to 24.10.5 or later.
- [#116](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/116) BIOINFO-233: Updated the nf-core modules and subworkflows: `bcftools/view`, `filter`, `norm` and `annotate`, the three `gatk4` modules, `ensemblvep/vep`, `ensemblvep/download` and `vcf_annotate_ensemblvep`. They now report software versions through Nextflow topic channels, which the pipeline collects (on Nextflow 24.10, `main.nf` enables the `nextflow.preview.topic` flag this needs). VEP now indexes its own output, so `tabix/tabix` is removed. The local patches on `bcftools/pluginfixploidy` and `bcftools/annotate` are gone. The `container` overrides are unchanged, so the same tool versions run and results are identical. The VEP components and the `utils_nextflow_pipeline`/`utils_nfcore_pipeline` subworkflows stay behind their latest version on purpose; see `docs/journal.md`.
- [#116](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/116) BIOINFO-233: Added the `editorconfig-checker` pre-commit hook and a shared `.editorconfig`, fixed the whitespace it flagged, and aligned `nf-test.config` with the other Ferlab pipelines (nf-core template `ignore` and `triggers`, `nft-utils` 1.0.0). Changing `assets/*.js` (the slivar functions) now triggers the full nf-test suite; before, such a PR ran no nf-test at all. `CONTRIBUTING.md` and the docs now describe the current CI and use the nf-core tools 4.x commands (`nf-core pipelines lint`, `nf-core pipelines schema build`, ...).
- [#117](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/117) **Breaking:** BIOINFO-238: Renamed the pipeline and its repository from `Post-processing-Pipeline` to `snv-post-processing`, in line with `cnv-post-processing`. Launch it with `nextflow run Ferlab-Ste-Justine/snv-post-processing`; the old name may still resolve through GitHub's redirect, but don't rely on it. The software versions file is now `pipeline_info/snv-post-processing_software_mqc_versions.yml`. The internal workflows were renamed too (`FERLABSTEJUSTINE_SNV_POST_PROCESSING`, `SNV_POST_PROCESSING`), which changes fully-qualified process names: update any custom config that selects processes by their full name, and runs started before this version can't be resumed with it (`-resume` reruns every task). The test dataset moved to `s3://ferlab-public-dataset/nextflow/snv-post-processing/`.
- [#118](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/118) **Breaking:** BIOINFO-239: Renamed the slivar mode-of-inheritance `INFO` tags to the values Radiant uses for `transmission_mode`: `denovo` → `autosomal_dominant_de_novo`, `dominant` → `autosomal_dominant`, `recessive` → `autosomal_recessive`, `x_dominant` → `x_linked_dominant`, `x_recessive` → `x_linked_recessive`. `x_denovo` is split by the child's sex into `x_linked_dominant_de_novo` (daughter) and `x_linked_recessive_de_novo` (son). `uniparental_disomy` is unchanged. Update anything that reads these tags from the published slivar VCF; VCFs from earlier versions keep the old names. `SLIVAR_COMPOUNDHETS` now reads `autosomal_dominant_de_novo`, so de novos still pair with inherited hets. A new `SLIVAR_INHERITANCE` nf-test runs the real `conf/slivar.config` and checks the tag names and that pairing.
- [#118](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/118) BIOINFO-239: Removed the `SLIVAR_COMPOUNDHETS` `ext.args` override from `conf/test.config`. It never took effect, because `conf/slivar.config` is included after the profiles and its arguments always won, so the `test` profile's behaviour is unchanged. `docs/usage.md` now points to `conf/slivar.config` for tuning the slivar processes.
- [#118](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/118) BIOINFO-239: A child who is hom-ref or whose genotype is unknown no longer gets a parental-origin tag; `non_carrier_proband` or `unknown_proband_genotype` is set instead. Before, such a child got `po_unknown` (most `po_unknown` tags in practice were hom-ref children), and a hom-ref son at a non-PAR X or Y site got `po_mother` / `po_father` from the parents' genotypes alone. `po_unknown` now only means the child carries the variant but the parents' genotypes can't resolve its origin.
- [#119](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/119) **Breaking:** BIOINFO-240: The pipeline now checks each family's PED against the sample names in the family VCF before the slivar step, and stops with a message naming the problem and its fix if (1) a VCF sample has no PED row, or (2) a sequenced sample's father or mother is named but isn't in the VCF. In the first case slivar left the sample out of the family; a PED matching none of the VCF's IDs only failed later in `SLIVAR_COMPOUNDHETS` with an unclear `no trios found`. In the second, when the absent parent was the father, slivar also dropped the child's link to the mother, so inheritance and parental-origin tags were silently missing or wrong. PEDs that named unsequenced parents and ran before now fail; set those parents to `0`. Rows for relatives who weren't sequenced are still allowed. The new `--skip_ped_validation` parameter (default `false`) turns these errors into warnings and lets the run continue, e.g. for tests. See `validatePedAgainstVcf()` and `vcfSampleNames()` in `subworkflows/local/utils_nfcore_snv_post_processing_pipeline/utils.nf`, both with nf-tests.
- [#120](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/120) BIOINFO-241: The slivar inheritance, unknown-genotype and parental-origin tags are now set on every `PASS` variant, whatever its consequence, as the Radiant ETL does. Before, slivar's `INFO.impactful` was part of the `--info` pre-filter, so only loss-of-function, missense, inframe and splice-region variants got any tag; synonymous, intronic, UTR, upstream/downstream and intergenic variants got none. Compound hets are unchanged: `INFO.impactful` now gates the compound-het sides (`comphet_side`, `het_side`, and a new intermediate `denovo_side` that replaces `autosomal_dominant_de_novo` as the de novo input to `SLIVAR_COMPOUNDHETS`). `slivar compound-hets` skips intronic and UTR consequences by itself but not synonymous ones, which would otherwise pair. The rare-variant (`gnomad_popmax_af_rare`, `topmed_af_rare`) part of the pre-filter is unchanged. Expect many more tagged records (on a WES trio test dataset, all `PASS` records instead of about 26k, with `unknown_proband_genotype` on most off-target sites) and about twice the `SLIVAR_EXPR` run time. A new `impactful_gate` nf-test covers both behaviours.
- [#121](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/121) **Breaking:** BIOINFO-242: Renamed the three slivar de novo `INFO` tags introduced in #118, dropping the underscore in `de_novo`: `autosomal_dominant_de_novo` → `autosomal_dominant_denovo`, `x_linked_dominant_de_novo` → `x_linked_dominant_denovo`, `x_linked_recessive_de_novo` → `x_linked_recessive_denovo`. Radiant is making the same change to its `transmission_mode` values, so the tags still match them, and they now share the spelling of the `po_denovo` / `po_possible_denovo` tags. The other mode-of-inheritance tags are unchanged. Update anything that reads these tags from the published slivar VCF; VCFs produced since #118 keep the `_de_novo` names.
- [#122](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/122) RAD-216: New `vep_pick_order` parameter, passed to VEP as `--pick_order`. It defaults to `mane_select,mane_plus_clinical,biotype,rank,canonical,appris,tsl,ccds,length,ensembl`. Before, the pipeline passed `--flag_pick` without `--pick_order`, so VEP used its own order, where consequence severity (`rank`) only comes 8th: a variant missense in PERM1 and downstream of PLEKHN1 (both MANE) was picked as PLEKHN1 downstream because of the transcript support level. Now MANE transcripts still come first, protein-coding ones are preferred, and the most severe consequence wins among them. Only the `PICK=1` flag can move; every consequence stays in the CSQ field, so slivar tags and exomiser are unaffected. Set `vep_pick_order` to `null` for VEP's own order. Deployments that override `ENSEMBLVEP_VEP`'s `ext.args` don't get this default; they can drop the override and set the parameter instead.
- [#123](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/123) BIOINFO-249: `SLIVAR_EXPR` and `SLIVAR_COMPOUNDHETS` now pin their container to `docker.io/brentp/slivar:v0.3.1`. Untagged, it floated with `:latest`, so a new slivar release would have been used without notice. `:latest` is currently the same image as `v0.3.1`, so results are unchanged.

### `Fixed`

- [#123](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/123) BIOINFO-249: The software versions report (`pipeline_info/snv-post-processing_software_mqc_versions.yml`, and the MultiQC table built from it) never listed slivar: `SLIVAR_INHERITANCE` didn't pass on the versions of `SLIVAR_EXPR` and `SLIVAR_COMPOUNDHETS`. It also showed `SPLIT_MULTIALLELICS`'s bcftools as `1.2` instead of `1.20`, the unquoted version being read as a number; it's now quoted.
- [#123](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/123) BIOINFO-249: Exomiser could be skipped without a warning. With `exomiser_start_from_vep` set but `vep` not in `tools`, it read VEP's output, which wasn't produced; the parameter is now ignored in that case, as documented. With `--step annotation` and `exomiser_start_from_vep` off (the default), it read this run's normalization output, which that step doesn't produce; it now reads the input VCFs, which are already normalized. With `--step inheritance`, which only runs slivar, an `exomiser` in `tools` is now skipped with a warning.
- [#106](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/106) BIOINFO-221: Allow `familyId` and `sample` to be specified as integers in the samplesheet, not only strings.
- [#108](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/108) BIOINFO-220: Fix VEP annotation looking for the wrong cache subdirectory (e.g. `homo_sapiens` instead of `homo_sapiens_merged`) when a non-default `vep_annotation` cache flavor is set. VEP's `--merged`/`--mane` (or `--refseq`) flags and the MANE/RefSeq output fields are now also enabled automatically for the merged/refseq cache.
- [#109](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/109) BIOINFO-222: `BCFTOOLS_FILTER` (in the renamed `SANITIZE_GVCF_RECORDS` subworkflow) now removes gVCF records missing the required `<NON_REF>` allele — a defect observed in ~0.005% of DRAGEN 4.4.7 gVCF records that otherwise makes `GATK4_GENOTYPEGVCFS` fail with `the list of input alleles must contain <NON_REF>`. This replaces the previous MNP-exclusion filter (`strlen(REF)>1 & strlen(REF)==strlen(ALT) & TYPE="snp"`), which could never match any record — bcftools classifies any same-length, >1bp substitution as `TYPE="mnp"`, never `TYPE="snp"`, so that expression was unsatisfiable for any input, from any caller.
- [#111](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/111) BIOINFO-219: Fix a `publish_mode:` typo (not a recognized `publishDir` key; silently ignored) in the `VCF_ANNOTATE_ENSEMBLVEP` and `BCFTOOLS_ANNOTATE` process blocks, which made `params.publish_dir_mode` never reach them and left them on Nextflow's `symlink` default instead. The VEP-annotated VCF and the final slivar VCF are now actually copied per `publish_dir_mode` (`copy` by default) like every other published output, instead of being symlinked into `work/`.
- [#112](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/112) BIOINFO-228: Bring `nf-core lint --release` down from 8 failures/30 warnings to 0 failures/16 warnings (the rest deferred as their own follow-up -- see PR description): updated the nf-core institutional-custom-config `includeConfig` line to the current template's logic (a local `custom_config_base` now still loads even when `NXF_OFFLINE` is set, only a remote `http(s)` one is skipped offline); removed a redundant, no-op `validation.failUnrecognisedParams = false` (already nf-schema's own default); added a Nextflow minimum-version README badge; added a `versions.yml` snapshot to `tests/default.nf.test`; added missing `meta.yml` files/entries for `channel_create_csv` and `slivar_inheritance`; and reworded leftover template `TODO` comments. `.nf-core.yml` gained ignore entries for template files/checks that don't apply to a non-published, internal Ferlab pipeline (newer nf-core sharded-nf-test CI scaffolding, `CONTRIBUTING.md`, the nf-core template-version README badge, `pipeline_name_conventions`, and the nf-core/configs per-pipeline `includeConfig` line, which points at a config that will never exist for this repo).
- [#116](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/116) BIOINFO-233: `BCFTOOLS_ANNOTATE` (slivar inheritance) now appears in the software versions report; its version was never collected before.
- [#118](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/118) BIOINFO-239: The `po_validation` fixture used by the `SLIVAR_EXPR` parental-origin nf-test carried slivar tags from an earlier run. slivar never removes an INFO tag already in its input, so the test's assertions passed whatever `parental_origin()` returned. The stale tags are removed.
- [#122](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/122) RAD-216: Fixed CI breaking when GitHub moved `ubuntu-latest` to Ubuntu 26.04: the `nf-test-changes` job ran nf-test 0.9.2 on the image's default Java 25, which nf-test can't parse (`Unsupported class file major version 69`), so no nf-test ran. All workflows now pin `runs-on: ubuntu-24.04`, and `nf-test-changes` installs Java 17 (Zulu) explicitly. Also fixed `confirm-pass` passing when `nf-test-changes` failed (the skipped test matrix didn't count as a failure); it now depends on both jobs. Same fix as quality-control-pipeline#55.
- [#118](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/118) BIOINFO-239: When a PED names a parent who isn't in the VCF, slivar leaves the `kids` attribute off that parent's children. Five functions in `assets/slivar-functions.js` read `kids` directly, which throws on a missing attribute, and slivar counts an expression that throws as false. `autosomal_dominant`, `x_linked_dominant`, `autosomal_recessive` and compound hets could therefore be silently missing for such a family, depending on who is affected and the VCF sample order. These functions now read `kids` through `has_kids_in_fam()`, so those tags are set again. A new `SLIVAR_INHERITANCE` nf-test (`moi_tags-absent_parent`) covers each case.
- [#119](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/119) BIOINFO-240: The per-step CSVs in `<outdir>/csv/` wrote a literal `[]` for a family without a PED or phenopacket, so restarting the pipeline from one failed. Passed back as `--input`, the CSV failed schema validation. On an automatic restart from the same `--outdir` (`allow_intermediate_input`), `[]` was read as a file path, and slivar or exomiser failed for that family. Absent values are now written as empty fields, and the automatic restart also treats `[]` in CSVs from earlier versions as empty. A new `CHANNEL_CREATE_CSV` nf-test covers the CSV written for such a family.
- [#119](https://github.com/Ferlab-Ste-Justine/snv-post-processing/pull/119) BIOINFO-240: The `po_validation` fixture had no record producing `po_possible_father`, although its test is meant to cover all 9 parental-origin labels. It now has one (child het, father het, mother no-call), with an assertion.

## [v3.0.0 - 2026-06-02]

### `Added`

- [#88](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/88) Add local slivar `expr` and `compound-hets` modules with nf-tests and `slivar_inheritance` workflow.
- [#89](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/89) Add slivar to main pipeline and its parameters, including the new `inheritance` step and the `slivar` option for `--tools`.
- [#92](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/92) Add missing nf-tests for the pipeline utility functions.
- [#95](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/95) Update nf-test configuration.
- [#102](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/102) Added MOI (mode-of-inheritance) rules to slivar.
- [#103](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/103) Add nf-test for the `COMBINEGVCFS` local module.

### `Changed`

- [#90](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/90) Update CI/CD test to dataset V7 and limit nf version to <26.0.
- [#91](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/91) Update documentation.
- [#94](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/94) Refactor syntax for VQSR modules and subworkflow.
- [#96](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/96) Refactor syntax for split multi-allelics module.
- [#97](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/97) Refactor syntax for exclude MNPs workflow.
- [#98](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/98) Refactor syntax of main pipeline; helper functions that called processes have been inlined; software versions are now aggregated and written to `pipeline_info/Post-Processing-Pipeline_software_mqc_versions.yml`.`exomiser_local_frequency_index_path` is now optional; when omitted, the index path is derived from `exomiser_local_frequency_path` by appending `.tbi`.
- [#100](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/100) Update nf-validation to nf-schema.
- [#101](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/101) Full pipeline lint.
- [#103](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/103) Update documentation and refresh the pipeline workflow diagram for the v3.0.0 release.

### `Fixed`

- [#93](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/93) Stop calling `isBlank` on `params.tools` when it can be null.

## [v2.11.0 - 2026-03-18]

### `Added`

- [#85](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/85) Allow to start from normalization step, accepting as input a hard-filtered VCF.

## v2.10.1 - 2026-02-25

### `Added`

- [#82](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/82) Updated CODEOWNERS to add new maintainers.

### `Changed`

- [#84](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/84) Adjusted resources for processes.

## v2.10.0 - 2026-01-08

### `Added`

- [#80](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/80) Added param --cache_species to allow the download of different cache types.

### `Changed`

- [#79](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/79) Updated CI workflow to include new test data from S3.

## v2.9.1 - 2025-11-13

### `Fixed`

- [#78](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/78) Fixed bug preventing exomiser to execute when starting from annotation step.

## v2.9.0 - 2025-06-12

### `Added`

- [#76](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/76) Allow to start/re-start pipeline from defined intermediate steps. Creates csv files of published results.

### `Changed`

- [#76](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/76) Changed meta field familypheno to familyPheno.

### `Removed`

- [#75](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/75) Remove the nextflow docker image

## v2.8.1 - 2025-04-11

### `Changed`

- [#73](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/73) Pass intervals file to GenotypeGVCFs if available.

## v2.8.0 - <small>2025-04-03</small>

### `Added`

- [#71](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/71) Add parameters exomiser_outdir and vep_outdir to allow separate publish folders for exomiser and vep

### `Changed`

- [#71](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/71) Replaces the exomiser/results output folder with exomiser
- [#71](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/71) Only publish the output of the splitmultiallelics process when publish_all parameter is set to true

### `Fixed`

- [#68](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/68) Corrected documentation for the exclude_mnps parameter and familyPheno samplesheet column

## v2.7.0 - <small>2025-03-26</small>

### `Added`

- [#66](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/66) Allow to configure the first step of VQSR SNP variant recalibration (model building) via parameters

### `Fixed`

- [#69](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/69) Accept .vcf and .vcf.gz file extensions for input gvcf files

## v2.6.0 - <small>2025-02-07</small>

### `Added`

- [#63](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/63) Allow to skip exomiser for specific families

## v2.5.0 - <small>2025-01-30</small>

### `Added`

- [#61](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/61) Add download VEP module form nf-core. Addresses [#BIOINFO-20](https://ferlab-crsj.atlassian.net/browse/BIOINFO-20), no cache version issues were found.

### `Changed`

- [#59](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/59) Add ".snv" to VEP output filename prefix

### `Deprecated`

- Changelog versioning format vx.y.z-dev is deprecated as of now. We will now keep an [Unreleased section](#unreleased) at the top to track upcoming changes. When bumping the version, move the Unreleased section changes under the new version section. Listed changes will now be associated with the specific tag.

## v2.4.1-dev - <small>2025-01-16</small>

## v2.4.0-dev

### `Fixed`

- [#57](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/57) Allow to pass exomiser application properties

## v2.3.0-dev

### `Added`

- [#44](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/44) Make interval file optional in GenotypeGVCFs process
- [#44](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/44) Decouple the interval file parameter from the broad
- [#45](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/45) Allow to add dbsnp ids to output vcf files
- [#46](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/46) Allow to skip the exclude mnp step
- [#47](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/47) Improve pipeline output documentation
- [#48](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/48) Publish only main outputs by default
- [#49](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/49) Add support for local frequency source
- [#49](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/49) Pass java -Xmx option at the command line for exomiser
- [#53](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/53) Replace vep and tabix logic by a standard nf-core subworkflow
- [#54](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/54) Allow exomiser to start from the vep output

### `Changed`

- [#54](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/54) Standardize exomiser output filenames

### `Fixed`

- [#50](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/50) Use container tag 1.20 for splitMultiAllelics process
- [#51](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/51) Add missing ressources for exomiser process in configuration
- [#52](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/52) Ensure .gvcf file extensions are supported in all scenarios

### `Known issues`

- The nf-core modules that we are using have a potential performance flaw. Typically, the regex used to describe the output files also match the input files (ex: "\*.vcf"), which can cause unnecessary file transfers. This has already proven to cause issues on fusion. One fix could be to transfer the whole modules to local to perform the small change necessary to fix this.
- The VEP cache version used in the CQDG environment (112) does not match the default configured VEP version (111). This issue can be avoided by overriding the Docker container of the ensemblevep process. If no project is using VEP version 111, it should not be used as the default value.

## v2.2.0-dev

### `Added`

- [#41](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/41) Allow to customize the vep command
- [#41](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/41) Improve parameter schema for params max_disk, max_memory, max_time
- [#41](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/41) Consider only stable nextflow versions for ci test
- [#42](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/42) Add docker image for exomiser 13.1.0

### `Known issues`

- The nf-core modules that we are using have a potential performance flaw. Typically, the regex used to describe the output files also match the input files (ex: "\*.vcf"), which can cause unnecessary file transfers. This has already proven to cause issues on fusion. One fix could be to transfer the whole modules to local to perform the small change necessary to fix this.
- The VEP cache version used in the CQDG environment (112) does not match the default configured VEP version (111). This issue can be avoided by overriding the Docker container of the ensemblevep process. If no project is using VEP version 111, it should not be used as the default value.

### `Fixed`

- [#41](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/41) Fix vep url pointing to the wrong vep version in the reference data documentation.

## v2.1.0dev

### `Added`

- [#35](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/35) Added allow_old_gatk_data parameter (set to false by default).
- [#35](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/35) Added missing stub block in process writemeta for compatibility with latest nextflow version.
- [#35](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/35) Improve github ci workflow to display nextflow log file content on error

### `Fixed`

- [#35](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/35) Fix incorrect assumption about assets folder location in github ci workflow
- [#36](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/36) Fix variable input in process BCFTOOLS_NORM causing resume problems

### `Known issues`

- The nf-core modules genotypeGVCFs and VARIANTFILTRATION have a potential performance flaw. The output glob specifies for vcf and tbi _.vcf and _.vcf.tbi respectively. This regex will also include the inputs, which can cause unnecessary file transfers. This has already proven to cause issues on fusion. One fix could be to transfer the whole modules to local to perform the small change necessary to fix this (change the globs to \*${prefix}.vcf)

## v2.0.0dev

### `Added`

- [#25](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/25) Added exomiser module and introduced `tools` parameter to control the execution of VEP and Exomiser.
- [#25](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/25) Group vep output files in subfolder `vep`.
- [#26](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/26) Add version file in exomiser docker image
- [#27](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/27) Added nf-core module GATK4_VARIANTFILTRATION to replace local module hardFilters.nf

### `Known issues`

- [#20](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/20) [#27](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/27) The nf-core modules genotypeGVCFs and VARIANTFILTRATION have a potential performance flaw. The output glob specifies for vcf and tbi _.vcf and _.vcf.tbi respectively. This regex will also include the inputs, which can cause unnecessary file transfers. This has already proven to cause issues on fusion. One fix could be to transfer the whole modules to local to perform the small change necessary to fix this (change the globs to \*${prefix}.vcf)

## v1.0dev

Initial release of Ferlab-Ste-Justine/Post-Processing-Pipeline, created with the [nf-core](https://nf-co.re/) template.

### `Added`

- [#2](https://github.com/FelixAntoineLeSieur/Post-processing-Pipeline/pull/2) Added tests and samplefile channel functions
- [#3](https://github.com/FelixAntoineLeSieur/Post-processing-Pipeline/pull/3) Added a test file for the test profile
- [#7](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/7) Added most functions and modules from previous pipeline to make it functional
- [#9](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/9) New format "V3" is now supported. Includes metadata propagation.
- [#10](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/10) Converted the exclude_MNPs function into a nf-core subworkflow containing 2 nf-core modules. Also added test profile test data (but it fails at VQSR for now)
- [#17](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/17) Save nextflow log file to output directory on workflow completion
- [#17](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/17) Allow to run nf-tests check in github workflow
- [#19](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/19) Added local module COMBINEGVCFS to replace local function importGVCFs, mostly equivalent to nf-core module GATK4_COMBINEGVCFS
- [#20](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/20) Added nf-core module GATK4_GENOTYPEGVCFS to replace local function genotype_gvcf
- [#21](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/21) Added nextflow docker image
- [#22](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/22) Added exomiser docker image

### `Fixed`

- [#1](https://github.com/FelixAntoineLeSieur/Post-processing-Pipeline/pull/1) Fixed template schemas
- [#13](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/13) Run test in stub mode in GitLab workflow with necessary adjustments
- [#13](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/13) Add missing docker image for process writemeta
- [#13](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/13) Fix bug with extra java arguments in process genotypeGVCF

### `Dependencies`

- [#17](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/17) Updated nf-core subworkflows utils_nextflow_pipeline and utils_nfcore_pipeline

### `Deprecated`

- Format "V1" and "V2" are now deprecated as of [#9](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/9)

### `Removed`

- [#1](https://github.com/FelixAntoineLeSieur/Post-processing-Pipeline/pull/1) Removed input_schema
- [#2](https://github.com/FelixAntoineLeSieur/Post-processing-Pipeline/pull/2) Removed V1 format input. V2 is the only accepted format.
- [#5](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/5) Removed many files related to workflows and email notifications
- [#8](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/8) Removed remaining unnecessary workflows including the linting fix, the branch protection workflow and the "download pipeline" workflow
- [#13](https://github.com/Ferlab-Ste-Justine/Post-processing-Pipeline/pull/13) Removed linter tests on gitHub workflows to customize them to our needs.
