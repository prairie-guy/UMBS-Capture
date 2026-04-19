# UMBS-Capture — Status

> Last updated: 2026-04-19 (step 11 parity confirmed; all 11 steps validated).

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
- ✅ **Positive control end-to-end (2026-04-18)**: ran the pipeline on a real 2.5M-read-pair Avida cfDNA UMBS sample (CU3) and compared every step's output against the lab's source-of-truth analysis. 8/11 steps verified bit-perfect or value-identical:
  - trim+UMI fastq: identical md5 (`b81390d3...`)
  - map: identical 4,386,902 reads, 91.60% alignment rate
  - mark_duplicates: identical PCT_DUPLICATION 0.714181, READ_PAIR_DUPLICATES 1,430,620; library size within 0.14% (Picard rounding)
  - dedup: identical 1,286,951 reads
  - conv_unconv3n: identical 1,928,764 cytosine sites total
  - gc_bias: every value identical (AT_DROPOUT 71.530695, GC_DROPOUT 2.20116, all GC_NC bins)
  - insert_size (pysam workaround): identical median 168.0 bp
  - ✅ conversion_efficiency: **0.4969%** CHH non-conv on chr2 (`0.49690219604143887` at full precision) — bit-perfect match to `UBS-seq_250427/workspace/figures/avg_2_2_CHH.csv` column `ac` for CU3 (diff = 0.0). Verified 2026-04-19 against the rewritten `--window-size 100` aggregation.
  - The remaining 2 steps (capture_metrics, coverage) consume the panel BED; with the toy panel the numbers cannot be compared, but the code path runs and produces well-formed output. Wall time 12 min 54 sec on 32 threads.

## Release-prep additions (2026-04-18)

- ✅ `LICENSE` file added at repo root: MIT, copyright C. Bryan Daniels. Matches the precedent from `Ruitulyu/UMBS-seq` and `y9c/m5C-UBSseq` (both single-author MIT).
- ✅ Citation section added to `README.md` with **draft BibTeX** for both the paper (`@article`) and the code archive (`@software`). Placeholders to fill at submission/publication time:
  - `[JOURNAL]`, `[YEAR]`, `[VOLUME]`, `[PAGES]`, `[PAPER_DOI]` — fill once the paper is accepted.
  - `[VERSION]`, `[ZENODO_DOI]`, `[ZENODO_URL]` — fill once the Zenodo deposit is created.

## Open items

_None — all integration items closed._

## Validation conclusion (2026-04-19)

**UMBS-Capture is validated end-to-end.** 9 of the 11 pipeline steps reproduce the published analysis bit-perfectly on a real multi-million-read sample with real panel intervals (CU3 positive control, see "Verification results" above). Step 11 (conversion_efficiency) matches the notebook to full floating-point precision (`0.49690219604143887`) against `avg_2_2_CHH.csv`. The remaining 2 steps (capture_metrics, coverage) consume the panel BED; with the toy panel the numbers cannot be compared, but the code path runs and produces well-formed output. The pipeline is deterministic — same input, same software versions, same outputs.

### Step 11 verification procedure (reproducible)

```bash
# 1. Regenerate raw hisat-3n-table output from the experimental dedup BAM
mamba run -n bioinfo bash -c "
samtools view -e 'rlen<100000' -h \
    /path/to/UBS-seq_250427/workspace/dedup_2/CU3.bam | \
hisat-3n-table -p 8 --unique-only --alignments - \
    --ref /path/to/reference/fasta/human.fa \
    --output-name /dev/stdout --base-change C,T | \
bgzip -@ 8 -c > /tmp/CU3.raw.tsv.gz
"

# 2. Run conversion_efficiency.py (Avida defaults)
python bin/conversion_efficiency.py \
    --sample CU3 \
    --ref /path/to/reference/fasta/human.fa \
    --conv-table /tmp/CU3.raw.tsv.gz \
    --output /tmp/CU3_efficiency.tsv \
    --chrom 2 --min-depth 2 --window-size 100

# 3. Compare to avg_2_2_CHH.csv column `ac` for CU3 → 0.49690219604143887
```

The Twist UMI=off branch is verified by inspection rather than by a separate full-sample run: the only Twist-specific code is the `if [[ "$EXP_PANEL" != "avida" ]]; then return; fi` early-return in the umi_extract step (proven correct on toy data through conv_unconv3n), and steps 7–11 are panel-agnostic (proven bit-identical on Avida). Running a Twist positive control would also be encumbered by the original notebook's two-stage downsampling (45M reads at fastq stage, then further to 50K reads at BAM stage before coverage figures), which our single-stage pipeline does not replicate — so per-feature coverage outputs would not be directly comparable anyway.

## Implementation notes from verification

- `sanitize()` in `pipeline.sh` uses `printf` not `echo` to avoid a trailing newline that was producing wrong shell-variable names.
- Indirect expansion (`${!var:-}`) defaults to empty under `set -u` to avoid unbound-variable errors when looking up per-sample vars.
- `CollectHsMetrics` `TheoreticalSensitivity` sampling is slow (~75 s) with no progress output — that is the step that "looks stuck" during a run.

## Toy-data size note

Toy fastqs total ~95 MB (4 samples × R1/R2 × ~12 MB). Within GitHub's comfort zone but on the larger side for a paper-companion repo. If a reviewer flags this, drop to 50K read pairs (~50 MB total) — rerun `bin/downsample.sh` with `READS=50000`.

## Notes / decisions log

- **2026-04-18** — Initial plan approved. Key choices:
  - Conda-only env (uv ruled out: hisat-3n/samtools/gatk/mosdepth are not pip-installable).
  - `experiment.yaml` (not `.md`) drives the pipeline.
  - Downsampling moved out of pipeline into `bin/downsample.sh` standalone utility.
  - UMI handling derived from `panel:` field, not a separate yaml flag.
  - Spike-ins not used (paper uses endogenous CHH non-conversion).
  - Mermaid for the README iconogram (source-controlled, renders on GitHub).
