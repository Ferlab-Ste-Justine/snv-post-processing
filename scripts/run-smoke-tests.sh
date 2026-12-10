#!/usr/bin/env bash
# Manual smoke-test runs: real `nextflow run` executions against the full
# S3 test dataset via Docker. Unlike scripts/run-test-suite.sh, these don't
# assert anything themselves beyond Nextflow's own exit code -- they're
# meant to be eyeballed afterward (VCF content, logs, pipeline_info/, etc.),
# which is why each one gets its own persistent, inspectable --outdir rather
# than nf-test's ephemeral per-test directories.
#
# Requires:
#   - Docker running (run 4 pulls broadinstitute/gatk:4.5.0.0, 6.3 GB unpacked)
#   - data-test/ synced locally, e.g.:
#       aws s3 cp s3://ferlab-public-dataset/nextflow/snv-post-processing/V7/data-test data-test --recursive
#
# Existing output directories are left alone (not wiped) so you can diff
# against a previous run; use `nextflow clean -f` or remove them yourself
# if you want a clean slate.
#
# Usage: scripts/run-smoke-tests.sh

set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

require() {
    command -v "$1" >/dev/null 2>&1 || { echo "ERROR: '$1' not found on PATH." >&2; exit 1; }
}
require nextflow
require docker

if [ ! -d data-test ]; then
    echo "ERROR: data-test/ not found. Sync it first -- see CLAUDE.md's 'Test dataset' section:" >&2
    echo "  aws s3 cp s3://ferlab-public-dataset/nextflow/snv-post-processing/V7/data-test data-test --recursive" >&2
    exit 1
fi

if ! docker info >/dev/null 2>&1; then
    echo "ERROR: Docker doesn't appear to be running." >&2
    exit 1
fi

step() { echo; echo "==> $1"; }

step "[1/4] debug + test profile -> ./results_debug"
nextflow run . -profile debug,test,docker --outdir ./results_debug

step "[2/4] test profile (genotyping_method bcftools_merge, the default) -> ./results_test"
nextflow run . -profile test,docker --outdir ./results_test

step "[3/4] VEP merged-cache check (--tools vep --vep_annotation merged) -> ./results_merged_check"
nextflow run . -profile test,docker \
    --tools vep \
    --vep_annotation merged \
    --outdir results_merged_check

step "[4/4] GATK route (--genotyping_method gatk: CombineGVCFs, GenotypeGVCFs, VQSR or hard filters) -> ./results_gatk"
nextflow run . -profile test,docker \
    --genotyping_method gatk \
    --outdir results_gatk

echo
echo "Smoke runs complete. Inspect ./results_debug, ./results_test, ./results_merged_check, ./results_gatk."
