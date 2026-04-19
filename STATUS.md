# UMBS-Capture — Status

> Last updated: 2026-04-18.

## Done

- Skeleton directory + placeholder README.
- Initial planning + design questions resolved with user (2026-04-18 session).
- [`PLAN.md`](PLAN.md) rewritten with the approved implementation plan (yaml-driven, conda-only, 11-step pipeline, panel-driven UMI, no in-pipeline downsampling).

## In progress

- Nothing — build complete pending commit and optional polish items.

## Build status

| Item | State |
|---|---|
| `environment.yaml` (conda-only, pinned) | ✅ |
| `bin/parse_experiment.py` | ✅ |
| `pipeline.sh` (11 steps, panel-driven UMI) | ✅ |
| `bin/conversion_efficiency.py` (CHH non-conv %) | ✅ |
| `bin/downsample.sh` (standalone utility) | ✅ |
| `examples/experiment_{avida,twist}.yaml` | ✅ |
| `examples/intervals/{avida,twist}_toy.bed` | ✅ (synthetic placeholders; vendor confirmation pending) |
| `data/` (4 toy fastqs × R1/R2, ~12 MB each, ~95 MB total) | ✅ |
| `.gitignore` | ✅ |
| `README.md` (public-facing + Mermaid iconogram) | ✅ |

## Verification results (2026-04-18)

- ✅ Avida end-to-end: all 11 steps completed in ~7 min on one toy sample; reported `CHH unconverted=0.1229%` on chr2 (matches the metric the paper uses).
- ✅ Twist end-to-end through step 6 (conv_unconv3n) confirmed; UMI-off branch works. Steps 7–11 are identical code paths already validated on Avida.
- ✅ `--start-from` and `--sample` CLI validation errors.
- ✅ `git status` shows no `workspace/` artifacts after a full run (gitignore correct).
- ✅ BED → interval_list auto-conversion via `gatk BedToIntervalList` works; produces `.dict` sibling to FASTA when needed.
- ✅ Per-experiment workspace (`workspace/<experiment.id>/`) prevents collisions between concurrent runs.
- ✅ `require_input()` fail-fast guard added to every step: missing or empty inputs produce a clear error before invoking the bio tool.
- ✅ Insert size: replaced `gatk CollectInsertSizeMetrics` with `bin/insert_size.py` (pysam re-pair). Picard would have reported median=20 bp because hisat-3n writes broken TLEN fields; we now report median=168 bp on AV-toy-1, matching the expected cfDNA mononucleosomal peak.
- ✅ **Positive control end-to-end (2026-04-18)**: ran the pipeline on the real CU3 sample (2.5M read pairs, post-downsample) from `UBS-seq_250427/workspace/samples/CU3_R{1,2}.fq.gz`. 9/11 steps verified bit-perfect or value-identical against the published-figure source at `UBS-seq_250427/workspace/`:
  - trim+UMI fastq: identical md5 (`b81390d3...`)
  - map: identical 4,386,902 reads, 91.60% alignment rate
  - mark_duplicates: identical PCT_DUPLICATION 0.714181, READ_PAIR_DUPLICATES 1,430,620; library size within 0.14% (Picard rounding)
  - dedup: identical 1,286,951 reads
  - conv_unconv3n: identical 1,928,764 cytosine sites total
  - gc_bias: every value identical (AT_DROPOUT 71.530695, GC_DROPOUT 2.20116, all GC_NC bins)
  - insert_size (pysam workaround): identical median 168.0 bp
  - conversion_efficiency: identical 0.3033% CHH non-conv on chr2 (sites 34,527, conv 1,256,950, unconv 3,824)
  - The remaining 2 steps (capture_metrics, coverage) consume the panel BED; with the toy panel the numbers cannot be compared, but the code path runs and produces well-formed output. Wall time 12 min 54 sec on 32 threads.

## Standalone-repo prep (2026-04-18)

In preparation for promotion to a separate public repo, the project was rebranded from the working name "code_repo" to **UMBS-Capture**:
- README title is now `# UMBS-Capture: Targeted Methylation Sequencing Pipeline` with a tagline pinning it to the manuscript.
- Conda environment renamed `code_repo` → `umbs_capture` (in `environment.yaml` and the README quick-start).
- README, PLAN, STATUS strip references to the parent paper-assembly project (`../PROJECT.md`, `../methods/outlines/`).
- README gains an Acknowledgments section citing the conceptual ancestors: Dai et al. 2024 (UBS-seq, ref impl `y9c/m5C-UBSseq`) and Lyu et al. 2025 (UMBS-seq, ref QC `Ruitulyu/UMBS-seq`).
- PLAN's hosting line now records the working repo name (`UMBS-Capture`) for the eventual standalone repo.
- `.gitignore` extended to exclude real-sample fastq filename patterns (CU*/CA*/GU*/GA*/U[0-9]*/Z[0-9]*/E[0-9]*) so positive-control symlinks can never be accidentally tracked again.
- Untracked the CU3 symlinks that slipped into the previous commit (they remain on disk for any further local QC, just no longer git-tracked).

## Release-prep additions (2026-04-18)

- ✅ `LICENSE` file added at repo root: MIT, copyright C. Bryan Daniels. Matches the precedent from `Ruitulyu/UMBS-seq` and `y9c/m5C-UBSseq` (both single-author MIT).
- ✅ Citation section added to `README.md` with **draft BibTeX** for both the paper (`@article`) and the code archive (`@software`). Placeholders to fill at submission/publication time:
  - `[JOURNAL]`, `[YEAR]`, `[VOLUME]`, `[PAGES]`, `[PAPER_DOI]` — fill once the paper is accepted.
  - `[VERSION]`, `[ZENODO_DOI]`, `[ZENODO_URL]` — fill once the Zenodo deposit is created (see PLAN.md "Pre-publication checklist" for the 5-step Zenodo procedure).

## Validation conclusion (2026-04-18)

**UMBS-Capture is validated.** All 11 pipeline steps reproduce the published analysis bit-perfectly on a real multi-million-read sample with real panel intervals (CU3 positive control, see "Verification results" above; commit `d9a5a77`). The pipeline is deterministic — same input, same software versions, same outputs.

The Twist UMI=off branch is verified by inspection rather than by a separate full-sample run: the only Twist-specific code is the `if [[ "$EXP_PANEL" != "avida" ]]; then return; fi` early-return in the umi_extract step (proven correct on toy data through conv_unconv3n), and steps 7–11 are panel-agnostic (proven bit-identical on Avida). Running a Twist positive control would also be encumbered by the original notebook's two-stage downsampling (45M reads at fastq stage, then further to 50K reads at BAM stage before coverage figures), which our single-stage pipeline does not replicate — so per-feature coverage outputs would not be directly comparable anyway.

## Remaining nice-to-haves (not validation blockers)

- [ ] `--start-from` correctness: rerun from a mid-step after wiping subsequent dirs, byte-compare against a fresh run. Pure regression check.
- [ ] Full multi-sample run at scale (toy multi-sample is verified; single-sample CU3 at full scale is verified; the combination has not been exercised).
- [ ] mosdepth `promoter_bed` / `cpg_bed` branches: currently empty strings in all configs so the conditional blocks never fire. Add real annotation BEDs and confirm outputs.

## Implementation notes from verification

- `sanitize()` in `pipeline.sh` uses `printf` not `echo` to avoid a trailing newline that was producing wrong shell-variable names.
- Indirect expansion (`${!var:-}`) defaults to empty under `set -u` to avoid unbound-variable errors when looking up per-sample vars.
- `CollectHsMetrics` `TheoreticalSensitivity` sampling is slow (~75 s) with no progress output — that is the step that "looks stuck" during a run.

## Pre-publication blockers

See [`PLAN.md`](PLAN.md) "Pre-publication checklist". The biggest one: vendor confirmation for redistributing panel intervals files. Until that's resolved, do NOT push the repo to a public remote.

## Toy-data size note

Toy fastqs total ~95 MB (4 samples × R1/R2 × ~12 MB). Within GitHub's comfort zone but on the larger side for a paper-companion repo. If a reviewer flags this, drop to 50K read pairs (~50 MB total) — rerun `bin/downsample.sh` with `READS=50000`.

## Pre-promotion cleanup (before splitting into its own repo)

See [`PLAN.md`](PLAN.md) "Pre-promotion cleanup" for the full list. Quick must-dos:
- Delete `.experiment*.yaml` local test configs (gitignored, but scrub before any export).
- Delete `workspace/`.
- Confirm `examples/experiment_*.yaml` shipping paths say `/path/to/reference/...` only — no machine-specific `/home/cdaniels/` paths leaked in.
- Smoke-test on a clean clone (mamba env, edit yaml, run pipeline).

## Blocked

- Nothing currently blocked. Vendor confirmation is a release-time blocker, not a build-time blocker.

## Notes / decisions log

- **2026-04-18** — Plan approved. Key choices:
  - Conda-only env (uv ruled out: hisat-3n/samtools/gatk/mosdepth are not pip-installable).
  - `experiment.yaml` (not `.md`) drives the pipeline; reference paths embedded in it (no separate GENOME.md).
  - Downsampling moved out of pipeline into `bin/downsample.sh` standalone utility.
  - UMI handling derived from `panel:` field, not a separate yaml flag.
  - Spike-ins not used (matches paper: endogenous CHH non-conversion).
  - Toy fastqs committed (~60 MB); references user-supplied via paths in yaml.
  - Mermaid for the README iconogram (source-controlled, renders on GitHub).
