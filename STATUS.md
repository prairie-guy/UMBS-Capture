# code_repo — Status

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
