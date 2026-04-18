#!/usr/bin/env bash
set -euo pipefail

# Standalone fastq downsampling utility (NOT part of pipeline.sh).
#
# Use this to create a small test set from full-size paired-end fastqs before
# running the pipeline. The pipeline itself processes whatever fastqs are
# listed in experiment.yaml as-is; downsampling is a manual pre-step.
#
# Usage:
#   bash bin/downsample.sh <R1.fq.gz> <R2.fq.gz> <out_dir> <reads> [seed]
#
# Defaults: seed=42
# Output: <out_dir>/<basename without _R{1,2}>_R{1,2}.fq.gz

if [[ $# -lt 4 ]]; then
    cat <<EOF
Usage: bash bin/downsample.sh <R1.fq.gz> <R2.fq.gz> <out_dir> <reads> [seed]

Example:
  bash bin/downsample.sh raw/AV-1_R1.fq.gz raw/AV-1_R2.fq.gz data/ 100000 13
EOF
    exit 1
fi

R1="$1"
R2="$2"
OUT_DIR="$3"
READS="$4"
SEED="${5:-42}"

[[ -f "$R1" ]] || { echo "Not found: $R1"; exit 1; }
[[ -f "$R2" ]] || { echo "Not found: $R2"; exit 1; }

mkdir -p "$OUT_DIR"

base=$(basename "$R1" | sed -E 's/_R1\.(fq|fastq)\.gz$//')

echo "[downsample] $base x $READS reads (seed=$SEED) -> $OUT_DIR/"
seqtk sample -s"$SEED" "$R1" "$READS" | gzip > "${OUT_DIR}/${base}_R1.fq.gz"
seqtk sample -s"$SEED" "$R2" "$READS" | gzip > "${OUT_DIR}/${base}_R2.fq.gz"
echo "[downsample] Done."
