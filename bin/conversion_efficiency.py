#!/usr/bin/env python3
"""Compute endogenous CHH non-conversion % from a hisat-3n-table output.

CHH cytosines are nearly unmethylated in mammalian genomes, so apparent
methylation at CHH sites reflects incomplete bisulfite conversion. This
script reports the CHH non-conversion % on a representative autosome
(default chr 2) as the conversion-efficiency proxy used in the
accompanying paper.

Aggregation statistic (matches the source-of-truth notebook's
`windows_unconverted` / `conv_unconverted` functions):

  --window-size N (default 100):
      Bin CHH sites into N-bp genomic windows by position (pos // N * N).
      Per window, pool counts and compute
          ratio_w = unconverted_w / (converted_w + unconverted_w).
      Report the unweighted mean of per-window ratios × 100.

  --window-size 0:
      Per-site (unwindowed) mode. Compute ratio per cytosine site and
      report the unweighted mean across sites × 100. Equivalent to
      window_size = 1.

Per-experiment defaults used for the paper figures:
  - Avida (UBS-seq_250427):       --min-depth 2 --window-size 100
  - Twist cfDNA (UBS-seq_250603): --min-depth 2 --window-size 100
  - Twist gDNA (UBS-seq_250326):  --min-depth 2 --window-size 0

The hisat-3n-table input TSV is per-cytosine with columns:
    ref  pos  strand  convertedBaseQualities  convertedBaseCount
    unconvertedBaseQualities  unconvertedBaseCount

Context (CpG / CHG / CHH) is determined from the reference FASTA by
looking at the two bases following the cytosine on the appropriate
strand.
"""

import argparse
import gzip
import sys
from collections import defaultdict
from pathlib import Path


def load_chr_seq(fasta: Path, target_chrom: str) -> str:
    """Return the uppercase sequence of `target_chrom` from a FASTA file."""
    seq_parts = []
    in_target = False
    found = False
    aliases = {target_chrom, target_chrom.lstrip("chr"), f"chr{target_chrom.lstrip('chr')}"}
    with open(fasta, "rt") as fh:
        for line in fh:
            if line.startswith(">"):
                name = line[1:].split()[0]
                if in_target:
                    break
                if name in aliases:
                    in_target = True
                    found = True
                continue
            if in_target:
                seq_parts.append(line.strip().upper())
    if not found:
        raise SystemExit(f"Reference FASTA has no contig matching '{target_chrom}'")
    return "".join(seq_parts)


def classify_context(seq: str, pos1: int, strand: str) -> str:
    """Return 'CpG' | 'CHG' | 'CHH' | 'NA' for a cytosine at 1-based pos.

    Strand '+' looks at pos+1 and pos+2; strand '-' looks at the reverse
    complement of pos-1 and pos-2 (i.e. G at pos becomes C on the opposite
    strand, with downstream context derived from the upstream genomic bases).
    """
    if strand == "+":
        if pos1 + 1 > len(seq):
            return "NA"
        b1 = seq[pos1]
        b2 = seq[pos1 + 1] if pos1 + 1 < len(seq) else "N"
    else:
        if pos1 < 3:
            return "NA"
        comp = {"A": "T", "T": "A", "C": "G", "G": "C", "N": "N"}
        b1 = comp.get(seq[pos1 - 2], "N")
        b2 = comp.get(seq[pos1 - 3], "N")
    if b1 == "G":
        return "CpG"
    if b2 == "G":
        return "CHG"
    if b1 in "ACT" and b2 in "ACTN":
        return "CHH"
    return "NA"


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sample", required=True)
    p.add_argument("--ref", required=True, help="Reference FASTA")
    p.add_argument("--conv-table", required=True, help="hisat-3n-table .tsv.gz")
    p.add_argument("--output", required=True)
    p.add_argument("--chrom", default="2", help="Representative chromosome (default: 2)")
    p.add_argument("--min-depth", type=int, default=2,
                   help="Minimum (conv+unconv) depth per site to include (default: 2)")
    p.add_argument("--window-size", type=int, default=100,
                   help="Genomic window size in bp for aggregation. "
                        "Set to 0 for per-site (unwindowed) mean (default: 100)")
    args = p.parse_args()

    chrom_seq = load_chr_seq(Path(args.ref), args.chrom)
    chrom_aliases = {args.chrom, args.chrom.lstrip("chr"), f"chr{args.chrom.lstrip('chr')}"}

    # Stream the TSV; keep only CHH sites on target chrom above min_depth.
    # Accumulate either per-window (conv, unconv) sums or per-site ratios.
    site_count = 0
    if args.window_size > 0:
        window_counts: dict[int, list[int]] = defaultdict(lambda: [0, 0])  # {bin: [conv, unconv]}
    else:
        per_site_ratios: list[float] = []

    with gzip.open(args.conv_table, "rt") as fh:
        fh.readline()  # skip header
        for line in fh:
            f = line.rstrip("\n").split("\t")
            if len(f) < 7:
                continue
            if f[0] not in chrom_aliases:
                continue
            try:
                pos = int(f[1])
                conv = int(f[4])
                unconv = int(f[6])
            except ValueError:
                continue
            depth = conv + unconv
            if depth < args.min_depth:
                continue
            if classify_context(chrom_seq, pos, f[2]) != "CHH":
                continue

            site_count += 1
            if args.window_size > 0:
                bin_key = (pos // args.window_size) * args.window_size
                window_counts[bin_key][0] += conv
                window_counts[bin_key][1] += unconv
            else:
                per_site_ratios.append(unconv / depth)

    if args.window_size > 0:
        if window_counts:
            ratios = [u / (c + u) for c, u in window_counts.values() if (c + u) > 0]
            pct_unconv = 100.0 * sum(ratios) / len(ratios) if ratios else float("nan")
            n_units = len(ratios)
        else:
            pct_unconv, n_units = float("nan"), 0
        unit_label = "CHH_Windows"
    else:
        pct_unconv = 100.0 * sum(per_site_ratios) / len(per_site_ratios) if per_site_ratios else float("nan")
        n_units = len(per_site_ratios)
        unit_label = "CHH_Sites_Mean"

    out_path = Path(args.output)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with open(out_path, "w") as out:
        out.write(
            "Sample\tChrom\tMin_Depth\tWindow_Size\tCHH_Sites\t"
            f"{unit_label}\tPct_Unconv_CHH\n"
        )
        out.write(
            f"{args.sample}\t{args.chrom}\t{args.min_depth}\t{args.window_size}\t"
            f"{site_count}\t{n_units}\t{pct_unconv:.4f}\n"
        )
    print(
        f"[conversion_efficiency] {args.sample} chr{args.chrom} "
        f"window_size={args.window_size} CHH sites={site_count} "
        f"{unit_label.lower()}={n_units} unconverted={pct_unconv:.4f}%",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
