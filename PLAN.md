# code_repo — Plan

## Goal

Produce a cleaned-up, self-contained, publicly releasable GitHub repo that accompanies the paper. A reader should be able to `git clone`, install the environment, and run the pipeline on a small example dataset to reproduce representative outputs.

## Why a separate repo

The per-experiment notebooks in `~/uofc_data/ubs_seq/Projects/UBS-seq_*/workspace/ubs_seq.ipynb` are the ground truth but are monolithic (794 cells), include absolute paths, and reference raw data not suitable for public release. `code_repo/` assembles a distilled, portable version.

## Scope

**In scope:**
- Core pipeline from fastq → methylation calls + panel metrics.
- Single runnable entry point (Snakemake, Nextflow, or shell — see open question).
- Pinned environment (`environment.yaml` from the 250427 experiment as the canonical version).
- Small example dataset (downsampled fastq for a couple of samples) + expected outputs.
- README with install, run, and citation instructions.

**Out of scope:**
- Alternative dedup comparisons (UMI vs coordinate) — those stay as supplementary.
- Figure generation — lives in the paper-assembly repo, not the pipeline repo.
- Full raw-data distribution — goes in `genetype_repo/`.

## Approach

1. Extract the authoritative pipeline commands from `UBS-seq_250427/workspace/ubs_seq.ipynb`. The per-experiment [`methods/outlines/`](../methods/outlines/) files in this repo already summarize them; use those as the starting point.
2. Draft a pipeline-runner scaffold (shell or Snakemake — see open question).
3. Copy a minimal example dataset into `examples/` (downsampled, public-safe reads). Verify the pipeline runs end-to-end on the example.
4. Write `environment.yaml` by pinning from the 250427 conda env.
5. Write the public-facing `README.md` (install, run, citation).
6. Decide on the external-facing repo name + visibility, push to its own GitHub repo (not inside this one).

## Source references

- Pipeline command reference: [`../PROJECT.md`](../PROJECT.md) "Pipeline Commands (Compact Reference)" section.
- Per-experiment parameters: [`../methods/outlines/`](../methods/outlines/).
- Ground-truth notebook: `~/uofc_data/ubs_seq/Projects/UBS-seq_250427/workspace/ubs_seq.ipynb`.
- Environment: `~/uofc_data/ubs_seq/Projects/UBS-seq_250427/environment.yaml`.

## Open questions

- **Pipeline runner**: Snakemake vs. Nextflow vs. plain shell script? Shell is simplest; Snakemake is the common bioinformatics choice. Decide before step 2.
- **Example dataset**: use the downsampled 2.5M-read Avida fastq, or a smaller (~100K-read) toy dataset? Bigger = more realistic but slower for readers to run.
- **Spike-in references**: include fasta files in the repo, or link to external downloads? They're small (<1 MB each) so probably include.
- **Target hosting**: new standalone GitHub repo under `prairie-guy/`, or under the He-lab org? Affects citation.

## Delivery checklist

- [ ] `code_repo/pipeline.{sh,smk,nf}` runs end-to-end on the example dataset.
- [ ] `code_repo/environment.yaml` installs cleanly on a fresh machine.
- [ ] `code_repo/examples/` contains small input data + expected outputs.
- [ ] `code_repo/README.md` covers install, run, citation.
- [ ] External GitHub repo created and pushed.
