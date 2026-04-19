# UMBS-Capture: Targeted Methylation Sequencing Pipeline

> ⚠️ **Pre-publication draft — for collaborator review only.**
> This repository accompanies a manuscript that has not yet been submitted.
> APIs, file layouts, parameters, and bundled data may change without notice.
> Do not redistribute, cite, or build downstream tooling against this snapshot.
> The accompanying paper, GEO accession, citation DOI, and Zenodo archive
> will be linked here at the time of publication.

> Companion bioinformatics pipeline for *"Ultra-Mild Bisulfite Sequencing
> Improves Performance of Targeted Methylation Detection"*
> (Baldwin, Daniels, et al., manuscript in preparation).

A single, transparent, end-to-end bash pipeline that takes paired-end FASTQ
files through the same processing chain used for the published analyses:
adapter trimming, optional UMI extraction, bisulfite-aware alignment,
duplicate marking and removal, methylation calling, capture-panel QC
(coverage uniformity, fold-80, on-target rates), GC bias, insert-size
distribution, and a per-sample bisulfite-conversion-efficiency metric.

This pipeline is intentionally minimal and **didactic, not production**. An
experienced bioinformatician can clone it, read it top-to-bottom, run it on
the bundled toy data, and adapt the steps for their own samples and panels.

## Pipeline

```mermaid
flowchart LR
    A[paired-end<br/>FASTQ]:::input --> B[trim<br/><sub>cutadapt</sub>]:::step
    B --> U{panel?}:::branch
    U -- avida --> C[umi_extract<br/><sub>sed</sub>]:::step
    U -- twist --> D
    C --> D[map<br/><sub>hisat-3n</sub>]:::step
    D --> E[mark_duplicates<br/><sub>GATK</sub>]:::step
    E --> F[dedup<br/><sub>samtools</sub>]:::step
    F --> G[conv_unconv3n<br/><sub>hisat-3n-table</sub>]:::step
    F --> H[capture_metrics<br/><sub>GATK HsMetrics</sub>]:::step
    F --> I[gc_bias<br/><sub>GATK GcBias</sub>]:::step
    F --> J[insert_size<br/><sub>GATK InsertSize</sub>]:::step
    F --> K[coverage<br/><sub>mosdepth</sub>]:::step
    G --> L[conversion_efficiency<br/><sub>CHH non-conv %</sub>]:::output

    classDef input fill:#cfe8ff,stroke:#1f6feb,color:#0b3a6f,stroke-width:2px
    classDef step fill:#eef6ff,stroke:#1f6feb,color:#0b3a6f
    classDef branch fill:#fff4cc,stroke:#b08800,color:#5b4500,stroke-width:2px
    classDef output fill:#d4f4dd,stroke:#1a7f37,color:#0a4a1a,stroke-width:2px
```

## Setup

The pipeline runs in a single conda environment (`environment.yaml`) that
pins all third-party tools to the versions used in the paper.

```bash
git clone <repo-url> umbs-capture
cd umbs-capture
mamba env create -f environment.yaml
mamba activate umbs_capture
```

You also need a **hisat-3n index for GRCh38** and the matching reference
FASTA. These are *not* shipped with the repo. Build them once with:

```bash
hisat-3n-build --base-change C,T -p $(nproc) /path/to/GRCh38.fa /path/to/index/human
```

Then point `experiment.yaml` at those paths (see below).

## Run

A toy dataset of four downsampled samples (~100 K read pairs each, 2 Avida
+ 2 Twist; ~95 MB total) lives in `data/`. To execute the pipeline against
the toy data:

1. Open `examples/experiment_avida.yaml` and edit the two `USER-SUPPLIED`
   reference paths so they point at your local hisat-3n index and FASTA.
2. Run:

```bash
bash pipeline.sh examples/experiment_avida.yaml
```

Outputs land in `workspace/<experiment.id>/` (gitignored). Each experiment.yaml writes to its own subdir, so two concurrent runs (e.g. an Avida run and a Twist run) cannot clobber each other. The Twist branch is exercised by:

```bash
bash pipeline.sh examples/experiment_twist.yaml
```

Useful flags:

```bash
bash pipeline.sh examples/experiment_avida.yaml --start-from dedup
bash pipeline.sh examples/experiment_avida.yaml --sample AV-toy-1
bash pipeline.sh examples/experiment_avida.yaml --threads 8
```

## Adapting to your own data

Edit one file: `examples/experiment_avida.yaml` (or copy it to a new name).
The schema is:

```yaml
experiment:
  id: <run name>
  panel: avida | twist        # 'avida' enables UMI extraction
  dna_type: cfdna | gdna
  near_distance: 250 | 500    # CollectHsMetrics; 500 for Twist gDNA, 250 otherwise

reference:
  hisat3n_index: <path>
  fasta: <path>
  panel_intervals: <path-to-bed>   # BED; converted to interval_list at runtime
  promoter_bed: ''                 # optional: mosdepth promoter coverage
  cpg_bed: ''                      # optional: mosdepth CpG coverage

samples:
  - id: <sample id>
    r1: <path-to-R1.fq.gz>
    r2: <path-to-R2.fq.gz>
    group: <comparator label>
```

To prepare smaller test inputs from full-size FASTQs:

```bash
bash bin/downsample.sh raw/Sample_R1.fq.gz raw/Sample_R2.fq.gz data/ 100000 13
```

Downsampling is **not** part of the pipeline; it is a separate utility.

## Outputs

After a successful run, `workspace/` contains:

| Directory | Contents |
|---|---|
| `trim/` | Adapter-trimmed FASTQs and per-sample cutadapt reports |
| `map/` | hisat-3n alignments (sorted, indexed BAM) |
| `mark_duplicates/` | Duplicate-marked BAMs and Picard duplication metrics |
| `dedup/` | Deduplicated BAMs (input to all downstream steps) |
| `conv_unconv3n/` | Per-cytosine methylation tables from `hisat-3n-table` |
| `metrics/` | GATK HsMetrics, GcBiasMetrics, InsertSizeMetrics |
| `coverage/` | mosdepth per-region depth tables |
| `conversion_efficiency/` | Endogenous CHH non-conversion %, per sample |

## Pre-publication TODO (for repo maintainer)

> ⚠️ **Do not push this repository to a public remote until these are resolved.**
>
> - **Vendor confirmation**: the toy panel intervals files in
>   `examples/intervals/*.bed` are synthetic placeholders. Before release,
>   confirm with Agilent (Avida) and Twist that real panel BED/intervals
>   coordinates can be redistributed publicly. If not, the placeholders
>   must remain and the README must instruct users to obtain panel files
>   directly from the vendor.
> - **Citation**: replace "in preparation" with the published DOI.
> - **Repo hosting**: decide between a personal namespace and the He-lab
>   organization on GitHub.

## Citation

Manuscript in preparation. Once accepted, please cite both the paper and
this repository's archived Zenodo snapshot:

```bibtex
@article{baldwin_daniels_2026_umbs_capture,
  title   = {Ultra-Mild Bisulfite Sequencing Improves Performance of Targeted Methylation Detection},
  author  = {Baldwin, Tanner and Daniels, Bryan and Ye, Chang and Zhu, Chenyou and
             Lin, Liane and Liu, Yushuai and Wang, Yiding and He, Chuan and Dai, Qing},
  journal = {[JOURNAL]},
  year    = {[YEAR]},
  volume  = {[VOLUME]},
  pages   = {[PAGES]},
  doi     = {[PAPER_DOI]}
}

@software{daniels_2026_umbs_capture_code,
  author    = {Daniels, C. Bryan},
  title     = {UBS Capture Pipeline (companion code for the UMBS Capture paper)},
  version   = {[VERSION]},
  publisher = {Zenodo},
  year      = {[YEAR]},
  doi       = {[ZENODO_DOI]},
  url       = {[ZENODO_URL]}
}
```

## Acknowledgments

The pipeline structure adapts the source-of-truth Jupyter notebook used in
the He laboratory at the University of Chicago for the experiments
described in the accompanying manuscript. The methodology builds on the
Ultrafast Bisulfite Sequencing (UBS-seq) work of
[Dai et al., *Nat. Biotechnol.* 2024](https://www.nature.com/articles/s41587-023-02034-w)
(reference Snakemake implementation:
[y9c/m5C-UBSseq](https://github.com/y9c/m5C-UBSseq)) and the Ultra-Mild
Bisulfite Sequencing (UMBS-seq) work of Lyu et al., *Nat. Commun.* 2025
(reference QC utility: [Ruitulyu/UMBS-seq](https://github.com/Ruitulyu/UMBS-seq)).

## License

MIT — see [LICENSE](LICENSE).
