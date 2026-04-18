#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# UBS-seq Capture Pipeline
#
# Single-entry-point bash pipeline driven by an experiment.yaml config.
# Adapts the source-of-truth notebook (UBS-seq_250603) into a portable form.
#
# Usage:
#   bash pipeline.sh experiment.yaml [--start-from STEP] [--sample SAMPLE]
#
# Steps (in order):
#   trim, umi_extract (avida only), map, mark_duplicates, dedup,
#   conv_unconv3n, capture_metrics, gc_bias, insert_size, coverage,
#   conversion_efficiency
#
# Outputs land in workspace/ (gitignored). All step parameters mirror the
# paper's PROJECT.md "Pipeline Commands (Compact Reference)" exactly.
# =============================================================================

# --- Locate repo root --------------------------------------------------------
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Parse CLI ---------------------------------------------------------------
usage() {
    cat <<EOF
Usage: bash pipeline.sh <experiment.yaml> [options]

Options:
  --start-from STEP   Resume from a specific step. Steps:
                        trim umi_extract map mark_duplicates dedup
                        conv_unconv3n capture_metrics gc_bias
                        insert_size coverage conversion_efficiency
  --sample SAMPLE     Run only one sample (sample id from experiment.yaml)
  --threads N         Override thread count (default: all cores)
  -h, --help          Show this help
EOF
    exit 0
}

EXPERIMENT_YAML=""
START_STEP="trim"
ONLY_SAMPLE=""
THREADS_OVERRIDE=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --start-from) START_STEP="$2"; shift 2 ;;
        --sample)     ONLY_SAMPLE="$2"; shift 2 ;;
        --threads)    THREADS_OVERRIDE="$2"; shift 2 ;;
        -h|--help)    usage ;;
        *)
            if [[ -z "$EXPERIMENT_YAML" ]]; then
                EXPERIMENT_YAML="$1"; shift
            else
                echo "Unknown option: $1"; usage
            fi ;;
    esac
done

if [[ -z "$EXPERIMENT_YAML" ]]; then
    echo "Error: experiment.yaml is required"
    usage
fi
if [[ ! -f "$EXPERIMENT_YAML" ]]; then
    echo "Error: $EXPERIMENT_YAML not found"
    exit 1
fi

# --- Load experiment config into shell vars ----------------------------------
eval "$(python "${REPO_ROOT}/bin/parse_experiment.py" "$EXPERIMENT_YAML")"

THREADS="${THREADS_OVERRIDE:-$(nproc)}"

# --- Validate references up-front --------------------------------------------
# Catches placeholder /path/to/... before we burn 10 seconds on trim/UMI.
validate_references() {
    local ok=true
    if [[ ! -f "${REF_HISAT3N_INDEX}.3n.CT.1.ht2" && ! -f "${REF_HISAT3N_INDEX}.1.ht2" ]]; then
        echo "ERROR: hisat-3n index not found at: $REF_HISAT3N_INDEX" >&2
        echo "       expected files like ${REF_HISAT3N_INDEX}.3n.CT.1.ht2" >&2
        ok=false
    fi
    if [[ ! -f "$REF_FASTA" ]]; then
        echo "ERROR: reference FASTA not found at: $REF_FASTA" >&2
        ok=false
    fi
    local panel="${REPO_ROOT}/${REF_PANEL_INTERVALS}"
    [[ -f "$panel" ]] || panel="$REF_PANEL_INTERVALS"
    if [[ ! -f "$panel" ]]; then
        echo "ERROR: panel_intervals not found at: $REF_PANEL_INTERVALS" >&2
        ok=false
    fi
    if [[ "$ok" != "true" ]]; then
        echo "" >&2
        echo "Edit your experiment.yaml's 'reference:' block to point at real local paths." >&2
        echo "TIP: copy examples/experiment_*.yaml to .experiment_<id>.yaml (the leading" >&2
        echo "     dot is gitignored) and edit the copy, so your machine paths don't leak" >&2
        echo "     into git." >&2
        exit 1
    fi
}
validate_references

# Sanitize a sample id for use in shell variable names (matches parse_experiment.py)
sanitize() { printf '%s' "$1" | tr -c 'A-Za-z0-9_' '_'; }

# Resolve sample list (filtered if --sample given)
SAMPLES_ALL=($EXP_SAMPLES)
if [[ -n "$ONLY_SAMPLE" ]]; then
    found=false
    for s in "${SAMPLES_ALL[@]}"; do
        [[ "$s" == "$ONLY_SAMPLE" ]] && found=true
    done
    if [[ "$found" == "false" ]]; then
        echo "Error: --sample '$ONLY_SAMPLE' not found in experiment.yaml"
        exit 1
    fi
    SAMPLES=("$ONLY_SAMPLE")
else
    SAMPLES=("${SAMPLES_ALL[@]}")
fi

# Per-sample R1/R2 lookup (indirect expansion; default to empty under set -u)
sample_r1() { local sid; sid=$(sanitize "$1"); local var="EXP_R1_${sid}"; echo "${!var:-}"; }
sample_r2() { local sid; sid=$(sanitize "$1"); local var="EXP_R2_${sid}"; echo "${!var:-}"; }

# --- Step ordering -----------------------------------------------------------
STEPS=(trim umi_extract map mark_duplicates dedup conv_unconv3n
       capture_metrics gc_bias insert_size coverage conversion_efficiency)

step_valid=false
for s in "${STEPS[@]}"; do
    [[ "$s" == "$START_STEP" ]] && step_valid=true
done
if [[ "$step_valid" == "false" ]]; then
    echo "Error: invalid --start-from step '$START_STEP'. Valid: ${STEPS[*]}"
    exit 1
fi

# --- Workspace layout --------------------------------------------------------
# Per-experiment subdir prevents concurrent runs of different experiment.yaml
# files from clobbering each other's intermediate BAMs.
WORKSPACE="${REPO_ROOT}/workspace/${EXP_ID}"
TRIM_DIR="${WORKSPACE}/trim"
MAP_DIR="${WORKSPACE}/map"
MARK_DIR="${WORKSPACE}/mark_duplicates"
DEDUP_DIR="${WORKSPACE}/dedup"
CONV_DIR="${WORKSPACE}/conv_unconv3n"
METRICS_DIR="${WORKSPACE}/metrics"
COVERAGE_DIR="${WORKSPACE}/coverage"
EFF_DIR="${WORKSPACE}/conversion_efficiency"
mkdir -p "$WORKSPACE"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

# After umi_extract, downstream steps read from the UMI-rewritten fastqs (Avida).
# trimmed_r1 / trimmed_r2 return the path of the post-trim (and post-UMI) fastq.
trimmed_r1() {
    local sample="$1"
    if [[ "$EXP_PANEL" == "avida" ]]; then
        echo "${TRIM_DIR}/${sample}_R1.umi.fq.gz"
    else
        echo "${TRIM_DIR}/${sample}_R1.fq.gz"
    fi
}

# Fail fast if a required input is missing or empty. Saves the user from
# cryptic samtools/gatk errors mid-step (e.g. when --start-from is misused
# or a previous run was interrupted).
require_input() {
    local path="$1"; local step="$2"; local sample="$3"
    if [[ ! -s "$path" ]]; then
        echo "ERROR [$step] required input missing or empty for $sample: $path" >&2
        echo "       (did a previous step finish? try re-running without --start-from)" >&2
        exit 1
    fi
}
trimmed_r2() {
    local sample="$1"
    if [[ "$EXP_PANEL" == "avida" ]]; then
        echo "${TRIM_DIR}/${sample}_R2.umi.fq.gz"
    else
        echo "${TRIM_DIR}/${sample}_R2.fq.gz"
    fi
}

# =============================================================================
# Step 1: trim — cutadapt 5.1
# =============================================================================
step_trim() {
    log "=== Step: trim ==="
    mkdir -p "$TRIM_DIR"
    for sample in "${SAMPLES[@]}"; do
        local r1; r1=$(sample_r1 "$sample")
        local r2; r2=$(sample_r2 "$sample")
        log "Trimming $sample"
        cutadapt -j 0 -n 2 \
            -a 'AGATCGGAAGAGCACACGTCT;e=0.15;o=4;anywhere;' \
            -A 'AGATCGGAAGAGCGTCGTGT;e=0.15;o=4;anywhere;' \
            --max-n=0 -q 15 --nextseq-trim=15 -m 20 \
            -u 5 -U 5 --rename='{id}_{r1.cut_prefix}{r2.cut_prefix}' \
            -o "${TRIM_DIR}/${sample}_R1.fq.gz" \
            -p "${TRIM_DIR}/${sample}_R2.fq.gz" \
            "${REPO_ROOT}/${r1}" "${REPO_ROOT}/${r2}" \
            > "${TRIM_DIR}/${sample}.report"
    done
}

# =============================================================================
# Step 2: umi_extract — Avida only (PROJECT.md §2b)
# Sed regex pulls the 3-bp UMI off each end; cutadapt's --rename appended
# the trimmed prefixes after `_` so the pattern targets that suffix.
# =============================================================================
step_umi_extract() {
    if [[ "$EXP_PANEL" != "avida" ]]; then
        log "=== Step: umi_extract — skipped (panel=$EXP_PANEL) ==="
        return
    fi
    log "=== Step: umi_extract (Avida) ==="
    for sample in "${SAMPLES[@]}"; do
        for read in R1 R2; do
            local in="${TRIM_DIR}/${sample}_${read}.fq.gz"
            local out="${TRIM_DIR}/${sample}_${read}.umi.fq.gz"
            require_input "$in" umi_extract "$sample"
            log "UMI extract $sample $read"
            zcat "$in" | sed -E 's/(_...)..(...)..$/\1\2/' | gzip > "$out"
        done
    done
}

# =============================================================================
# Step 3: map — hisat-3n 0.0.3 → sorted, indexed BAM
# =============================================================================
step_map() {
    log "=== Step: map ==="
    mkdir -p "$MAP_DIR"
    for sample in "${SAMPLES[@]}"; do
        local r1; r1=$(trimmed_r1 "$sample")
        local r2; r2=$(trimmed_r2 "$sample")
        require_input "$r1" map "$sample"
        require_input "$r2" map "$sample"
        log "Aligning $sample with hisat-3n"
        hisat-3n --index "$REF_HISAT3N_INDEX" -p "$THREADS" \
            --base-change C,T --mp 8,2 --no-spliced-alignment \
            --summary-file "${MAP_DIR}/${sample}.summary" --new-summary \
            -1 "$r1" -2 "$r2" \
            --un-conc-gz "${MAP_DIR}/${sample}_unmapped_R%.fq.gz" \
            -S "${MAP_DIR}/${sample}.sam"

        log "Sorting BAM for $sample"
        samtools view -@ "$THREADS" -F4 -b "${MAP_DIR}/${sample}.sam" | \
            samtools sort -@ "$THREADS" --write-index -O BAM \
                -o "${MAP_DIR}/${sample}.bam" -
        rm "${MAP_DIR}/${sample}.sam"
    done
}

# =============================================================================
# Step 4: mark_duplicates — GATK 4.6.2
# =============================================================================
step_mark_duplicates() {
    log "=== Step: mark_duplicates ==="
    mkdir -p "$MARK_DIR"
    export _JAVA_OPTIONS="-Xmx8g"
    for sample in "${SAMPLES[@]}"; do
        require_input "${MAP_DIR}/${sample}.bam" mark_duplicates "$sample"
        log "Mark duplicates: $sample"
        gatk AddOrReplaceReadGroups \
            -I "${MAP_DIR}/${sample}.bam" \
            -O "${MARK_DIR}/${sample}.rg.bam" \
            -LB 1 -PL ILLUMINA -PU 1 -SM "$sample"

        gatk MarkDuplicates \
            -I "${MARK_DIR}/${sample}.rg.bam" \
            -O "${MARK_DIR}/${sample}.bam" \
            -M "${MARK_DIR}/${sample}.metrics" \
            --ASSUME_SORT_ORDER coordinate \
            --OPTICAL_DUPLICATE_PIXEL_DISTANCE 2500

        samtools index "${MARK_DIR}/${sample}.bam"
        rm "${MARK_DIR}/${sample}.rg.bam"
    done
}

# =============================================================================
# Step 5: dedup — remove marked duplicates
# =============================================================================
step_dedup() {
    log "=== Step: dedup ==="
    mkdir -p "$DEDUP_DIR"
    for sample in "${SAMPLES[@]}"; do
        require_input "${MARK_DIR}/${sample}.bam" dedup "$sample"
        log "Dedup $sample"
        samtools view -@ "$THREADS" -h -b -F 1024 \
            "${MARK_DIR}/${sample}.bam" -o "${DEDUP_DIR}/${sample}.bam"
        samtools index "${DEDUP_DIR}/${sample}.bam"
    done
}

# =============================================================================
# Step 6: conv_unconv3n — methylation calling (hisat-3n-table)
# =============================================================================
step_conv_unconv3n() {
    log "=== Step: conv_unconv3n ==="
    mkdir -p "$CONV_DIR"
    for sample in "${SAMPLES[@]}"; do
        require_input "${DEDUP_DIR}/${sample}.bam" conv_unconv3n "$sample"
        log "Methylation table: $sample"
        samtools view -e "rlen<100000" -h "${DEDUP_DIR}/${sample}.bam" | \
            hisat-3n-table -p "$THREADS" --unique-only \
                --alignments - --ref "$REF_FASTA" \
                --output-name /dev/stdout --base-change C,T | \
            bgzip -@ "$THREADS" -c > "${CONV_DIR}/${sample}.tsv.gz"
    done
}

# Resolve panel_intervals to a Picard interval_list. If the user supplied a
# BED file, convert it once via gatk BedToIntervalList; this requires a
# sequence dictionary alongside the FASTA (.dict). Cached under workspace/.
ensure_interval_list() {
    local panel="${REPO_ROOT}/${REF_PANEL_INTERVALS}"
    [[ -f "$panel" ]] || panel="$REF_PANEL_INTERVALS"
    [[ -f "$panel" ]] || { echo "panel_intervals not found: $REF_PANEL_INTERVALS"; exit 1; }

    if [[ "$panel" == *.interval_list || "$panel" == *.intervals ]]; then
        PANEL_INTERVAL_LIST="$panel"
        return
    fi

    local dict="${REF_FASTA%.fa}.dict"
    [[ -f "$dict" ]] || dict="${REF_FASTA}.dict"
    if [[ ! -f "$dict" ]]; then
        log "Creating sequence dictionary for $REF_FASTA"
        gatk CreateSequenceDictionary -R "$REF_FASTA"
        dict="${REF_FASTA%.fa}.dict"
    fi

    local cache="${WORKSPACE}/$(basename "$panel" .bed).interval_list"
    if [[ ! -f "$cache" || "$panel" -nt "$cache" ]]; then
        log "Converting BED → interval_list: $(basename "$panel")"
        gatk BedToIntervalList -I "$panel" -O "$cache" -SD "$dict"
    fi
    PANEL_INTERVAL_LIST="$cache"
}

# =============================================================================
# Step 7: capture_metrics — GATK CollectHsMetrics
# =============================================================================
step_capture_metrics() {
    log "=== Step: capture_metrics ==="
    mkdir -p "$METRICS_DIR"
    export _JAVA_OPTIONS="-Xmx8g"
    ensure_interval_list
    for sample in "${SAMPLES[@]}"; do
        require_input "${DEDUP_DIR}/${sample}.bam" capture_metrics "$sample"
        log "CollectHsMetrics: $sample"
        gatk CollectHsMetrics \
            -I "${DEDUP_DIR}/${sample}.bam" \
            -O "${METRICS_DIR}/${sample}.hs_metrics" \
            -R "$REF_FASTA" \
            -BI "$PANEL_INTERVAL_LIST" \
            -TI "$PANEL_INTERVAL_LIST" \
            --PER_TARGET_COVERAGE "${METRICS_DIR}/${sample}.per_target_coverage" \
            -MQ 20 -covMax 1000 \
            --NEAR_DISTANCE "$EXP_NEAR_DISTANCE"
    done
}

# =============================================================================
# Step 8: gc_bias — GATK CollectGcBiasMetrics (-BS true for bisulfite mode)
# =============================================================================
step_gc_bias() {
    log "=== Step: gc_bias ==="
    mkdir -p "$METRICS_DIR"
    export _JAVA_OPTIONS="-Xmx8g"
    for sample in "${SAMPLES[@]}"; do
        require_input "${DEDUP_DIR}/${sample}.bam" gc_bias "$sample"
        log "CollectGcBiasMetrics: $sample"
        gatk CollectGcBiasMetrics \
            -I "${DEDUP_DIR}/${sample}.bam" -BS true \
            -O "${METRICS_DIR}/${sample}.gc_bias.metrics" \
            -CHART "${METRICS_DIR}/${sample}.gc_bias.pdf" \
            -S "${METRICS_DIR}/${sample}.gc_bias.summary" \
            -R "$REF_FASTA"
    done
}

# =============================================================================
# Step 9: insert_size — pysam re-pair workaround for hisat-3n TLEN bug
# =============================================================================
# hisat-3n writes incorrect TLEN fields, so Picard CollectInsertSizeMetrics
# would return ~20 bp on cfDNA (true value ~166 bp). bin/insert_size.py
# re-pairs reads and computes TLEN from reference coordinates, matching the
# source notebook's `insert_length()` workaround.
step_insert_size() {
    log "=== Step: insert_size ==="
    mkdir -p "$METRICS_DIR"
    for sample in "${SAMPLES[@]}"; do
        require_input "${DEDUP_DIR}/${sample}.bam" insert_size "$sample"
        log "Insert size (pysam re-pair): $sample"
        python "${REPO_ROOT}/bin/insert_size.py" \
            --sample "$sample" \
            --bam "${DEDUP_DIR}/${sample}.bam" \
            --output "${METRICS_DIR}/${sample}.insert_size.tsv"
    done
}

# =============================================================================
# Step 10: coverage — mosdepth (panel intervals; promoter/cpg if provided)
# =============================================================================
step_coverage() {
    log "=== Step: coverage ==="
    mkdir -p "$COVERAGE_DIR"
    # mosdepth accepts BED directly; resolve repo-relative or absolute path.
    local panel_bed="${REPO_ROOT}/${REF_PANEL_INTERVALS}"
    [[ -f "$panel_bed" ]] || panel_bed="$REF_PANEL_INTERVALS"

    for sample in "${SAMPLES[@]}"; do
        require_input "${DEDUP_DIR}/${sample}.bam" coverage "$sample"
        log "mosdepth (panel) $sample"
        mosdepth -t "$THREADS" -b "$panel_bed" \
            "${COVERAGE_DIR}/${sample}.panel" "${DEDUP_DIR}/${sample}.bam"

        if [[ -n "$REF_PROMOTER_BED" && -f "$REF_PROMOTER_BED" ]]; then
            log "mosdepth (promoter) $sample"
            mosdepth -t "$THREADS" -b "$REF_PROMOTER_BED" \
                "${COVERAGE_DIR}/${sample}.promoter" "${DEDUP_DIR}/${sample}.bam"
        fi

        if [[ -n "$REF_CPG_BED" && -f "$REF_CPG_BED" ]]; then
            log "mosdepth (cpg) $sample"
            mosdepth -t "$THREADS" -b "$REF_CPG_BED" \
                "${COVERAGE_DIR}/${sample}.cpg" "${DEDUP_DIR}/${sample}.bam"
        fi
    done
}

# =============================================================================
# Step 11: conversion_efficiency — endogenous CHH non-conversion %
# (PROJECT.md decision #10)
# =============================================================================
step_conversion_efficiency() {
    log "=== Step: conversion_efficiency ==="
    mkdir -p "$EFF_DIR"
    for sample in "${SAMPLES[@]}"; do
        require_input "${CONV_DIR}/${sample}.tsv.gz" conversion_efficiency "$sample"
        log "Conversion efficiency: $sample"
        python "${REPO_ROOT}/bin/conversion_efficiency.py" \
            --sample "$sample" \
            --ref "$REF_FASTA" \
            --conv-table "${CONV_DIR}/${sample}.tsv.gz" \
            --output "${EFF_DIR}/${sample}.chh_unconverted.tsv"
    done
}

# =============================================================================
# Main
# =============================================================================
log "Experiment: $EXP_ID  panel=$EXP_PANEL  dna_type=$EXP_DNA_TYPE"
log "Samples: ${SAMPLES[*]}"
log "Threads: $THREADS  Start step: $START_STEP"
echo ""

running=false
for step in "${STEPS[@]}"; do
    [[ "$step" == "$START_STEP" ]] && running=true
    if [[ "$running" == "true" ]]; then
        step_${step}
        echo ""
    fi
done

log "Pipeline complete. Outputs in: $WORKSPACE"
