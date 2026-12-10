# Journal

Running notes on decisions, open questions and follow-ups for this pipeline.

## Decisions

### Check the PR title, not every commit message

_Decided 2026-09-28, BIOINFO-231._

**Decision:** CI checks that each PR's title follows `<type>: <TICKET-123> <description>` (e.g. `fix: BIOINFO-231 pin actions/checkout`), using `.github/workflows/ci-pr-title-lint.yml`. Individual commits on a branch are not checked. PRs are squash-merged.

**Why:**

- The lab guideline says PRs are "typically" squash-merged, and that the branch is rebased if someone else merged first.
- quality-control-pipeline and cnv-post-processing check commits with Ferlab's own action, `Ferlab-Ste-Justine/action-commit-lint`. Its README says it "will scan all the commits up to the last merge", stopping at the first commit starting with `Merge pull request #`, the message GitHub gives merge commits. It assumes PRs are merged with merge commits, which conflicts with the guideline.
- Under squash merging, that stopping point never appears. Here the action would have checked every commit back to #105, including squash titles like `Fix/bioinfo 228 update linting (#112)`, and failed on every push from now on.
- Even with merge commits, one badly worded commit on a branch keeps every later push red until someone rewrites history (`git rebase -i`) and force-pushes. That's easy to trigger by accident: a typo or a missing ticket number, a commit made in GitHub's web editor (`Update README.md`), accepting review suggestions (`Apply suggestions from code review`), or merging `main` into the branch. With squash merging, that effort buys nothing, since those commits don't reach `main`.
- With squash merging, the PR title becomes the commit message on `main`, so it's the one message worth checking. A bad title is fixed by editing it on GitHub, and the check reruns on its own. No history rewriting is needed.

**Details:** same format as the Ferlab action, except that the type must come first (the Ferlab action accepts the pattern anywhere in the message) and GitHub's `Revert "..."` titles are allowed. The individual commits of a squashed PR remain visible on the PR's Commits tab, and can be fetched with `git fetch origin pull/<number>/head`.

**Follow-ups:**

- For single-commit PRs, GitHub's default squash message is the commit's own message, not the PR title. An admin should set Settings → General → Pull Requests → "Default commit message" for squash merging to "Pull request title" (or "Pull request title and commit details") so the checked title is what lands on `main`.
- quality-control-pipeline and cnv-post-processing still use the Ferlab action with merge commits. Moving them to squash plus this title check keeps the three pipelines consistent with each other and with the lab guideline.

### Keep `ci-full-run.yml` alongside the nf-test pipeline tests

_Decided 2026-09-28, BIOINFO-231. Applies to all three pipelines._

**Decision:** keep `ci-full-run.yml`, a plain `nextflow run . -profile test,docker` on Nextflow 24.10.5 and 25.10.4, on every pull request, push to `main` and `v*` tag, even though `nf-test.yml`'s pipeline tests (`tests/default.nf.test`) also run the pipeline end to end with `-profile test,docker`.

**Why:**

- On pull requests, nf-test only runs the tests affected by the PR (`--changed-since HEAD^`). It works that out by following `include` statements between `.nf` files, plus the `triggers` list in `nf-test.config`. A PR that only changes files outside both, such as `conf/modules.config` or `conf/slivar.config`, can skip the pipeline test entirely. When this was decided, `assets/slivar-functions.js` and `assets/schema_input.json` were outside both too; BIOINFO-233 added them to `triggers` (`assets/*.js` covers the slivar functions).
- That gap is real: the parental-origin bug (BIOINFO-217, fixed in #110) lived in `assets/slivar-functions.js`, and the full run in `ci.yml` (now `ci-full-run.yml`) is the job that caught it in CI.
- `ci-full-run.yml` always runs, whatever the PR changes, so it gives a signal that doesn't depend on change detection.

**Cost:** one extra full pipeline run per Nextflow version on every PR, partly overlapping the nf-test pipeline test. We accept that cost for a check that doesn't depend on change detection.

**Considered and set aside:**

- Dropping `ci-full-run.yml` and relying on nf-test alone, possibly after adding the `conf/` files to `triggers`. That leaves any file outside the `include` graph and outside `triggers` untested, and every new asset would have to be remembered in `triggers`.
- Using `ci-full-run.yml` to test another container engine instead. Production runs on Kubernetes, which can't reasonably be tested on GitHub's hosted runners.

### Keep some nf-core components behind their latest version

_Decided 2026-09-29, BIOINFO-233._

**Decision:** BIOINFO-233 updated the nf-core modules and subworkflows to their latest version, except the five below. Each is at the newest version that works with this pipeline's constraints. nf-core lint reports them as "New version available"; that warning is expected.

| Component                                   | Installed              | Why not the latest                                                                                                                                                                                                                                                                                     | Update when                                                                               |
| ------------------------------------------- | ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------- |
| `ensemblvep/vep`, `vcf_annotate_ensemblvep` | `b0bd00e` (2026-02-07) | From `34505e1` (2026-02-09), the module sets `prefix` without `def` (the output globs use it) and then uses it in a `def`. Nextflow 24.10 refuses to compile that: "Variable `prefix` already defined in the process scope".                                                                           | The minimum Nextflow version is 25.04 or later (the latest compiles on 25.10.4).          |
| `ensemblvep/download`                       | `f50d3c6` (2026-01-08) | From `09ea5d9` (2026-02-02), the module also reports its version with `perl -MMath::CDF`. The container we pin for it, `quay.io/biocontainers/ensembl-vep:114.2`, doesn't have Math::CDF, and a failing `eval` output fails the task ("Unable to evaluate output"), so `--download_cache` would break. | The download container changes to one that has Math::CDF, for example with a VEP upgrade. |
| `utils_nextflow_pipeline`                   | `d20fb2a`              | The latest uses `nextflow.script.types.VersionNumber`, which doesn't exist in Nextflow 24.10.                                                                                                                                                                                                          | The minimum Nextflow version is 25.04 or later.                                           |
| `utils_nfcore_pipeline`                     | `2fdce49`              | The latest removes `nfCoreLogo`, `dashedLine` and `workflowCitation`, which `utils_nfcore_snv_post_processing_pipeline` imports.                                                                                                                                                                       | Someone reworks that subworkflow (separate ticket).                                       |

**Also:** the `container` overrides in `conf/modules.config` are deliberate. They pin the tools that run (VEP 114.2, bcftools 1.20, GATK 4.5.0.0) whatever version a module declares, so updating a module doesn't change results. Upgrading a tool is a separate, validated change.

**Before updating any of these:**

- Run `NXF_VER=24.10.5 nextflow run . -profile test,docker -preview` (step 3 of `scripts/run-test-suite.sh`). It catches compile errors like the `prefix` one in seconds.
- For each new `eval(...)` version command, run it in the container we override the module with, e.g. `docker run --rm --entrypoint "" <image> bash -c '<command>'`. It must exit 0.

## TODO

### Require `confirm-pass` before merging into `main`

_Noted 2026-09-28, while working on BIOINFO-231._

**Current state:** `main` is protected, but its list of required status checks is empty, so a PR can be merged even when CI fails. PR #107 was merged that way.

**Proposal:** in the `main` branch protection rule, require these checks:

- `confirm-pass` from `.github/workflows/nf-test.yml`. It summarizes the whole nf-test matrix: it fails if any shard or Nextflow version fails, and ignores the non-blocking `latest-everything` leg. Because it's a single check, it keeps working when `max_shards` or the tested Nextflow versions change. Requiring each `docker | <version> | <shard>` job instead would break whenever those change.
- `pre-commit` and `nf-core` from `.github/workflows/linting.yml`.

Once required, a failing check blocks every merge method (squash and merge, merge commit, rebase).

**Before enabling it:**

1. Remove `paths-ignore` from `nf-test.yml`. A required check that never runs blocks the PR indefinitely ("Waiting for status to be reported"). For docs-only PRs the workflow currently doesn't start at all, so `confirm-pass` would never report. Without `paths-ignore`, `nf-test-changes` finds no affected tests, the test jobs are skipped, and `confirm-pass` still runs and passes. Only a short dry-run job is added to docs-only PRs.
2. Change `confirm-pass` in `nf-test.yml` from `needs: [nf-test]` to `needs: [nf-test-changes, nf-test]`. As it stands, if the dry run in `nf-test-changes` fails, the `nf-test` jobs are skipped rather than failed, so `confirm-pass` sees no failure and passes even though no test ran. Once `confirm-pass` is required, such a PR could be merged. With `nf-test-changes` added, a failed dry run fails `confirm-pass`, while a PR with no affected tests still passes. `needs: [nf-test]` comes from the nf-core template, which we otherwise follow as-is; consider reporting it upstream to nf-core/tools.
3. Decide whether admins may bypass the rule. The protection currently applies to non-admins only (`enforcement_level: non_admins`). To block everyone, enable "Do not allow bypassing the above settings".
4. Apply the same rule, and the same `confirm-pass` change, to quality-control-pipeline and cnv-post-processing, which use the same `nf-test.yml` design.

**Who:** someone with admin rights on the repository.

### Test starting the pipeline from a later step

_Noted 2026-09-28, BIOINFO-231._

`tests/default.nf.test` only runs the default `genotype` step. Restarting from `normalize`, `annotation`, `inheritance` or `exomiser` with the CSV manifests written by a previous run (`channel_create_csv`, see `docs/output.md`) is a real feature that no test covers. Add it as an nf-test pipeline test rather than in `ci-full-run.yml`, so it gets real checks: for example, a first run with `-profile test`, then a second one with `--step annotation --input <outdir>/csv/normalized_genotypes.csv`, checking that it succeeds and produces the expected outputs.

### Check the official exomiser image on Kubernetes before releasing BIOINFO-232

_Noted 2026-09-28, BIOINFO-231._

BIOINFO-232 (#114) switched `EXOMISER` to the official `exomiser/exomiser-cli:14.0.0-bash` image, whose `ENTRYPOINT` is `/bin/bash`. The `--entrypoint ""` override that makes it work is only set in the `docker` and `podman` profiles. Production runs on Kubernetes. Nextflow's Kubernetes executor is expected to set the pod's `command`, which overrides the image's `ENTRYPOINT`, so it should work without the override. That hasn't been tested, though. Before a release containing BIOINFO-232 reaches production, run the pipeline (or at least the `EXOMISER` step) once on a production-like Kubernetes setup. If exomiser fails with `/bin/bash: /bin/bash: cannot execute binary file` (exit 126), the entrypoint needs clearing for Kubernetes too.

### Reject `slivar` in `tools` without `vep`

_Noted 2026-12-10, while working on BIOINFO-265. Predates it._

**Current state:** with `slivar` in `--tools` but not `vep`, at `--step genotype` or `normalize`, slivar silently doesn't run. It reads `ch_output_from_vep`, which stays `channel.empty()` when VEP doesn't run (`workflows/snv_post_processing.nf`). The run succeeds with no slivar output and no warning, even for families that have a `familyPed`. `--step exomiser` with `slivar` in `--tools` skips it the same way.

`docs/usage.md` says the schema enforces the dependency (the `tools` section, and the `tools` row of the parameter table), but `nextflow_schema.json` only checks `tools` against the pattern `^(vep|exomiser|slivar)?(,(vep|exomiser|slivar))*$`.

**Proposal:** fail in `validateInputParameters` (`subworkflows/local/utils_nfcore_snv_post_processing_pipeline/main.nf`) when `isToolIncluded('slivar')` and VEP doesn't run, using the `vep_runs` test the `annotation_method` check there already uses. Leave `--step inheritance` alone: slivar reads the input VCF there, which is already VEP-annotated. That rules out a schema rule, which can't see `step`: requiring `vep` with `slivar` would also reject `--step inheritance --tools slivar`. Then fix the two `docs/usage.md` sentences, and add a stub test that expects the run to fail.
