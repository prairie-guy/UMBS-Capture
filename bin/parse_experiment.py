#!/usr/bin/env python3
"""Parse experiment.yaml and emit eval-able shell variable assignments.

Usage:
    eval $(python bin/parse_experiment.py experiment.yaml)

Emits:
    EXP_ID, EXP_PANEL, EXP_DNA_TYPE, EXP_NEAR_DISTANCE
    REF_HISAT3N_INDEX, REF_FASTA, REF_PANEL_INTERVALS
    REF_PROMOTER_BED, REF_CPG_BED  (empty string if absent)
    EXP_SAMPLES                    (space-separated sample IDs)
    EXP_R1_<sample_id>             (per-sample R1 path)
    EXP_R2_<sample_id>             (per-sample R2 path)
    EXP_GROUP_<sample_id>          (per-sample group label)
"""

import re
import sys
from pathlib import Path

import yaml


def shquote(value: str) -> str:
    return "'" + str(value).replace("'", "'\\''") + "'"


def sanitize(name: str) -> str:
    return re.sub(r"[^A-Za-z0-9_]", "_", name)


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: parse_experiment.py <experiment.yaml>", file=sys.stderr)
        return 2

    cfg_path = Path(sys.argv[1])
    cfg = yaml.safe_load(cfg_path.read_text())

    exp = cfg["experiment"]
    ref = cfg["reference"]
    samples = cfg["samples"]

    if exp["panel"] not in ("avida", "twist"):
        print(f"Error: panel must be 'avida' or 'twist', got '{exp['panel']}'", file=sys.stderr)
        return 1
    if not samples:
        print("Error: experiment.yaml has no samples", file=sys.stderr)
        return 1

    print(f"EXP_ID={shquote(exp['id'])}")
    print(f"EXP_PANEL={shquote(exp['panel'])}")
    print(f"EXP_DNA_TYPE={shquote(exp.get('dna_type', ''))}")
    print(f"EXP_NEAR_DISTANCE={shquote(exp['near_distance'])}")

    print(f"REF_HISAT3N_INDEX={shquote(ref['hisat3n_index'])}")
    print(f"REF_FASTA={shquote(ref['fasta'])}")
    print(f"REF_PANEL_INTERVALS={shquote(ref['panel_intervals'])}")
    print(f"REF_PROMOTER_BED={shquote(ref.get('promoter_bed', ''))}")
    print(f"REF_CPG_BED={shquote(ref.get('cpg_bed', ''))}")

    sample_ids = [s["id"] for s in samples]
    print(f"EXP_SAMPLES={shquote(' '.join(sample_ids))}")

    for s in samples:
        sid = sanitize(s["id"])
        print(f"EXP_R1_{sid}={shquote(s['r1'])}")
        print(f"EXP_R2_{sid}={shquote(s['r2'])}")
        print(f"EXP_GROUP_{sid}={shquote(s.get('group', ''))}")

    return 0


if __name__ == "__main__":
    sys.exit(main())
