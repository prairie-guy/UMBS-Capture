#!/usr/bin/env python3
"""Compute paired-end template (insert) lengths from a BAM file.

Workaround for a known bug in hisat-3n: the aligner writes incorrect TLEN
fields to the BAM, so Picard's CollectInsertSizeMetrics returns nonsense
(median ~20 bp on cfDNA which should be ~166 bp). This script re-pairs
reads by query name and computes the template length directly from
reference start/end coordinates (matching the convention used in the
source notebook UBS-seq_250427/workspace/avidia.ipynb).

Output: a Picard-style two-section TSV
  ## METRICS — one row of summary statistics
  ## HISTOGRAM — fragment-length frequency table (length<TAB>count)
"""

import argparse
import sys
from pathlib import Path

import pysam


def compute_lengths(bam_path: Path, max_length: int = 1000) -> list[int]:
    samfile = pysam.AlignmentFile(str(bam_path), "rb")
    pending = {}
    lengths = []
    for read in samfile.fetch(until_eof=True):
        if not (read.is_proper_pair and not read.is_secondary):
            continue
        mate = pending.pop(read.query_name, None)
        if mate is None:
            pending[read.query_name] = read
            continue
        r1, r2 = (read, mate) if read.is_read1 else (mate, read)
        if r1.is_reverse:
            tlen = r1.reference_end - r2.reference_start
        else:
            tlen = r2.reference_end - r1.reference_start
        if tlen > 0 and tlen < max_length:
            lengths.append(tlen)
    samfile.close()
    return lengths


def percentile(sorted_data: list[int], pct: float) -> float:
    if not sorted_data:
        return float("nan")
    k = (len(sorted_data) - 1) * (pct / 100.0)
    lo = int(k)
    hi = min(lo + 1, len(sorted_data) - 1)
    return sorted_data[lo] + (sorted_data[hi] - sorted_data[lo]) * (k - lo)


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--sample", required=True)
    p.add_argument("--bam", required=True)
    p.add_argument("--output", required=True)
    p.add_argument("--max-length", type=int, default=1000,
                   help="Discard pairs with TLEN >= this (default 1000)")
    args = p.parse_args()

    lengths = compute_lengths(Path(args.bam), max_length=args.max_length)
    n = len(lengths)
    if n == 0:
        print(f"[insert_size] {args.sample}: no proper pairs found", file=sys.stderr)
        return 1

    lengths.sort()
    median = percentile(lengths, 50)
    mean = sum(lengths) / n
    var = sum((x - mean) ** 2 for x in lengths) / n if n > 1 else 0.0
    sd = var ** 0.5
    p10, p25, p75, p90 = (percentile(lengths, q) for q in (10, 25, 75, 90))

    out_path = Path(args.output)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with open(out_path, "w") as out:
        out.write("## METRICS — paired-end template length, recomputed from coordinates\n")
        out.write("## (workaround for hisat-3n TLEN bug)\n")
        out.write("Sample\tRead_Pairs\tMedian\tMean\tStdDev\tP10\tP25\tP75\tP90\n")
        out.write(
            f"{args.sample}\t{n}\t{median:.1f}\t{mean:.2f}\t{sd:.2f}\t"
            f"{p10:.1f}\t{p25:.1f}\t{p75:.1f}\t{p90:.1f}\n"
        )
        out.write("\n## HISTOGRAM\nLength\tCount\n")
        from collections import Counter
        for length, count in sorted(Counter(lengths).items()):
            out.write(f"{length}\t{count}\n")

    print(
        f"[insert_size] {args.sample} pairs={n} median={median:.0f} "
        f"mean={mean:.1f} sd={sd:.1f}",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
