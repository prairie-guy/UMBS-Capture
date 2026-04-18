#!/usr/bin/env python3
"""Compute endogenous CHH non-conversion % from a hisat-3n-table output.

CHH cytosines are nearly unmethylated in mammalian genomes, so apparent
methylation at CHH sites reflects incomplete bisulfite conversion. Per
PROJECT.md decision #10, we report % unconverted CHH cytosines on
chromosome 2 with depth >= 2 as the representative conversion-efficiency
proxy.

The hisat-3n-table TSV is per-cytosine with columns:
    ref  pos  strand  convertedBaseQualities  convertedBaseCount
    unconvertedBaseQualities  unconvertedBaseCount

Context (CpG / CHG / CHH) is determined from the reference FASTA by looking
at the two bases following the cytosine on the appropriate strand.
"""

import argparse
import gzip
import sys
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
        b1 = seq[pos1]      # 0-based pos1 == genomic base at pos1+1, i.e. one after the C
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
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--sample", required=True)
    p.add_argument("--ref", required=True, help="Reference FASTA")
    p.add_argument("--conv-table", required=True, help="hisat-3n-table .tsv.gz")
    p.add_argument("--output", required=True)
    p.add_argument("--chrom", default="2", help="Representative chromosome (default: 2)")
    p.add_argument("--min-depth", type=int, default=2)
    args = p.parse_args()

    chrom_seq = load_chr_seq(Path(args.ref), args.chrom)

    chh_sites = 0
    chh_conv = 0
    chh_unconv = 0

    chrom_aliases = {args.chrom, args.chrom.lstrip("chr"), f"chr{args.chrom.lstrip('chr')}"}

    with gzip.open(args.conv_table, "rt") as fh:
        header = fh.readline()  # skip header line
        for line in fh:
            f = line.rstrip("\n").split("\t")
            if len(f) < 7:
                continue
            ref = f[0]
            if ref not in chrom_aliases:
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
            ctx = classify_context(chrom_seq, pos, f[2])
            if ctx != "CHH":
                continue
            chh_sites += 1
            chh_conv += conv
            chh_unconv += unconv

    total = chh_conv + chh_unconv
    pct_unconv = 100.0 * chh_unconv / total if total else float("nan")

    out_path = Path(args.output)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with open(out_path, "w") as out:
        out.write("Sample\tChrom\tMin_Depth\tCHH_Sites\tCHH_Conv\tCHH_Unconv\tPct_Unconv_CHH\n")
        out.write(
            f"{args.sample}\t{args.chrom}\t{args.min_depth}\t{chh_sites}\t"
            f"{chh_conv}\t{chh_unconv}\t{pct_unconv:.4f}\n"
        )
    print(
        f"[conversion_efficiency] {args.sample} chr{args.chrom} "
        f"CHH sites={chh_sites} unconverted={pct_unconv:.4f}%",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
