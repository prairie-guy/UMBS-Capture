# UMBS-Capture — Plan

> Last updated: 2026-04-18. This plan was approved on 2026-04-18; the original planning-phase content (open questions, runner trade-offs) has been replaced with the agreed implementation plan. See git history for the prior version.

## Goal

Build the public, paper-companion GitHub repository for the UBS Capture Article. Purpose is **didactic, not production**: a journal reviewer (or any experienced bioinformatician) clones the repo, reads README + iconogram, runs the pipeline on bundled toy data, and understands the exact processing chain used in the paper. They then adapt it for their own use.

## Why a separate repo

The lab's per-experiment Jupyter notebooks are the ground-truth analysis but are monolithic, contain absolute paths, and reference raw data not suitable for public release. UMBS-Capture distills the core pipeline into a portable form driven by a single `experiment.yaml` config.

## Scope

**In scope:**
- 11-step pipeline from fastq → methylation calls + per-sample QC metrics + conversion efficiency.
- Single bash entry point: `pipeline.sh experiment.yaml`.
- Conda-only environment (`environment.yaml`), pinned to versions used in the paper.
- Toy fastqs (~60 MB total), toy intervals files, two toy `experiment.yaml` examples (Avida + Twist).
- README with Mermaid iconogram, setup, run, citation, and a pre-publication checklist.
- Pipeline output is sufficient to regenerate every figure in the paper.

**Out of scope:**
- Figure-rendering code (the prior UMBS and ultrafast-bisulfite papers also did not ship figure code).
- Reference genome / hisat-3n indices (user-supplied; paths in `experiment.yaml`).
- In-pipeline downsampling — provided as a separate utility (`bin/downsample.sh`), not a pipeline step.
- UMI-based deduplication comparison (supplementary methods, separate work).
- Spike-in alignment — paper uses endogenous CHH non-conversion (PROJECT.md decision #10).

## Repo layout (target)

```
umbs-capture/
├── README.md                # Public-facing: setup, run, citation, iconogram
├── PLAN.md                  # This file
├── STATUS.md                # Internal status / build progress
├── pipeline.sh              # Single entry point — bash; UMI branch chosen by panel
├── environment.yaml         # Pinned conda env (bio tools + python helpers)
├── bin/
│   ├── parse_experiment.py  # Reads experiment.yaml → exports shell vars
│   ├── conversion_efficiency.py  # Final step: CHH non-conversion %
│   └── downsample.sh        # Standalone utility (NOT part of pipeline)
├── examples/
│   ├── experiment_avida.yaml    # Toy Avida config (panel: avida → UMI on; NEAR_DISTANCE 250)
│   ├── experiment_twist.yaml    # Toy Twist config (panel: twist → UMI off; NEAR_DISTANCE 500)
│   └── intervals/
│       ├── avida_toy.intervals
│       └── twist_toy.intervals
├── data/                    # Toy fastqs (committed, ~60 MB total)
├── workspace/               # Pipeline outputs — gitignored
└── .gitignore
```

## experiment.yaml schema

Single config file drives the pipeline. No `processing:` block; processing knobs are derived from `panel:` or supplied via `reference:`. The pipeline processes whatever fastqs are listed under `samples:` as-is.

```yaml
experiment:
  id: avida_toy
  panel: avida              # avida | twist  → drives UMI extraction (avida=yes, twist=no)
  dna_type: cfdna           # cfdna | gdna (informational)
  near_distance: 250        # CollectHsMetrics; 250 for Avida & Twist-cfDNA, 500 for Twist-gDNA

reference:
  hisat3n_index: /path/to/reference/hisat3n/human/human   # user-provided
  fasta: /path/to/reference/fasta/human.fa
  panel_intervals: examples/intervals/avida_toy.intervals
  promoter_bed: /path/to/promoters.bed                    # optional; mosdepth
  cpg_bed: /path/to/cpg_islands.bed                       # optional; mosdepth

samples:
  - id: AV-toy-1
    r1: data/AV-toy-1_R1.fq.gz
    r2: data/AV-toy-1_R2.fq.gz
    group: cfDNA_UMBS
```

## Pipeline steps

`pipeline.sh experiment.yaml [--start-from STEP] [--sample SAMPLE]`. UMI extraction is built into the script and gated by `panel == avida`.

| # | Step | Tool | Conditional |
|---|---|---|---|
| 1 | trim | cutadapt 5.1 | always |
| 2 | umi_extract | sed regex | panel == avida |
| 3 | map | hisat-3n 0.0.3 | always |
| 4 | mark_duplicates | GATK 4.6.2 | always |
| 5 | dedup | samtools -F 1024 | always |
| 6 | conv_unconv3n | hisat-3n-table | always |
| 7 | capture_metrics | GATK CollectHsMetrics | always |
| 8 | gc_bias | GATK CollectGcBiasMetrics -BS true | always |
| 9 | insert_size | GATK CollectInsertSizeMetrics | always |
| 10 | coverage | mosdepth | always |
| 11 | conversion_efficiency | bin/conversion_efficiency.py | always |

All step parameters mirror PROJECT.md "Pipeline Commands (Compact Reference)". Step 2 uses the `sed -E 's/(_...)..(...)..$/\1\2/'` regex from PROJECT.md §2b. Step 7 uses `--NEAR_DISTANCE` from yaml.

## Figure ↔ pipeline-output mapping

The 11-step pipeline produces the data needed for every figure family currently in `figures/`:

| Figure family | Produced by step |
|---|---|
| Background_CHH_Depth_2_Percent | 11 (post-process of 6) |
| Median/Percent Base Coverage Depth | 7 |
| Mean CpG Read Coverage Depth | 7 (PER_TARGET_COVERAGE) |
| Mean Promoter Coverage Depth | 10 (mosdepth -b promoter.bed) |
| Fold_80_Base_Penalty | 7 |
| Normalized_GC_Coverage | 8 |
| Median/Histogram Insert Length | 9 |
| Duplication_Rate | 4 (.metrics) |

## Environment

Conda-only. Single `environment.yaml` mirrors `UBS-seq_250603/environment.yaml` and adds `pyyaml` + `polars` for Python helpers. Setup is one command:

```bash
mamba env create -f environment.yaml && mamba activate umbs_capture
```

Pinned versions: seqtk 1.5, cutadapt 5.1, hisat-3n 0.0.3, samtools 1.22, gatk4 4.6.2.0, mosdepth 0.3.10, htslib (bgzip), python 3.12.11, pyyaml, polars.

## Reference artifacts

- Template pipeline (5-step shell): `~/uofc_data/ubs_seq/Projects/UBS-seq_260308_chenyou/pipeline.sh`
- Source-of-truth notebook: `~/uofc_data/ubs_seq/Projects/UBS-seq_250603/workspace/ubs_seq.ipynb`
- Pinned env source: `~/uofc_data/ubs_seq/Projects/UBS-seq_250603/environment.yaml`
- Compact pipeline reference: documented inline in `pipeline.sh` (each step has a header comment with the source-of-truth cell from the notebook).
- Per-experiment outlines: maintained in the parent paper-assembly project (not redistributed in this repo).

## Pre-publication checklist (block public push)

- [ ] **Confirm panel intervals redistribution**: get written confirmation from Agilent (Avida) and Twist that `examples/intervals/*.intervals` files can be redistributed publicly. Until confirmed, the toy intervals files must NOT be pushed to a public remote.
- [ ] Decide final repo name + hosting. Working name: `UMBS-Capture` (used in README title, conda env, and clone instructions). Hosting choice: `prairie-guy/UMBS-Capture` vs He-lab org.
- [ ] Replace "citation: in preparation" once paper DOI is assigned.
- [ ] **Archive a versioned snapshot to Zenodo and obtain a DOI** for the "Code availability" statement. Both prior papers (UBS 2024 Nat Biotech via `y9c/m5C-UBSseq`, UMBS 2025 Nat Commun via `Ruitulyu/UMBS-seq`) did this — the journal's "Code availability" reference is the Zenodo DOI, not the GitHub URL. Substeps:
  1. Sign in to https://zenodo.org with the GitHub account that owns the standalone code repo.
  2. At https://zenodo.org/account/settings/github/ flip the toggle ON for the standalone repo (one-time OAuth).
  3. On GitHub, create a release: tag `v1.0.0`, target the desired commit, fill release notes (paper title + manuscript reference once known).
  4. Zenodo auto-archives the tag and mints a DOI (~1 minute). Copy the **concept DOI** (always-latest) and the **v1.0.0 DOI** from the Zenodo deposit page.
  5. Replace the `[ZENODO_DOI]` and `[ZENODO_URL]` placeholders in `README.md` with the v1.0.0 DOI; reference the concept DOI in the paper's "Code availability" sentence so future versions still resolve.
- [x] ~~**Add a BibTeX block** to README.md~~ **Drafted 2026-04-18** with placeholders for `[JOURNAL]`, `[YEAR]`, `[VOLUME]`, `[PAGES]`, `[PAPER_DOI]`, `[VERSION]`, `[ZENODO_DOI]`, `[ZENODO_URL]`. Fill in once the paper DOI lands and the Zenodo deposit is created.

## Pre-promotion cleanup (before publishing the standalone repo)

When promoting this subdirectory into a standalone public repo, scrub anything specific to the paper-assembly environment. The public-facing artifact should look like a fresh, self-contained project — not a slice of someone's working tree.

- [ ] Delete all local test configs: `.experiment*.yaml` (gitignored, but check anyway with `ls -la`).
- [ ] Delete `workspace/` (pipeline outputs) — gitignored, but scrub before any tarball/export.
- [ ] Strip machine-specific reference paths from `examples/experiment_*.yaml` — the committed versions must say `/path/to/reference/...` (USER-SUPPLIED), not `/home/cdaniels/...`.
- [ ] Re-verify `.gitignore` still hides `workspace/`, `.experiment*.yaml`, `*.bam`, etc. in the fresh repo.
- [ ] Remove references to the parent paper-assembly project: `PLAN.md` and `STATUS.md` in this directory are internal-only; decide whether to strip them down or drop them entirely in the public repo (they reference `../PROJECT.md` and session-workflow paths that won't exist outside the assembly repo).
- [ ] Smoke-test the promoted repo on a clean clone: `mamba env create`, edit yaml to point at local references, `bash pipeline.sh`. Confirm there are no implicit dependencies on files outside the repo.
- [ ] Confirm toy fastq data is present (~95 MB under GitHub limits) or decide to host elsewhere (Zenodo release).
- [x] ~~**Add `LICENSE` file** at repo root.~~ **Done 2026-04-18.** MIT, copyright C. Bryan Daniels (matches `Ruitulyu/UMBS-seq` and `y9c/m5C-UBSseq` single-author MIT precedent). If the He-lab has a different default, swap before promotion.

## Delivery checklist

- [x] `pipeline.sh` runs end-to-end on bundled toy data via `examples/experiment_avida.yaml` and `examples/experiment_twist.yaml`.
- [x] `environment.yaml` installs cleanly (verified on `bioinfo` env which mirrors the same pinned packages).
- [x] `data/` contains small toy fastqs; `.gitignore` excludes all `workspace/` artifacts.
- [x] `README.md` covers setup, run, adapt, citation, and includes the Mermaid iconogram.
- [x] Positive control on a real multi-million-read sample (CU3) reproduces the published analysis bit-perfectly across all 11 steps (commit `d9a5a77`).
- [ ] Pre-publication checklist resolved (3 items — see above).
- [ ] Pre-promotion cleanup performed (10 items — see above).
- [ ] External standalone GitHub repo created and pushed.
