"""Run the learning evidence experiment.

Live (default): proposals + blind selection over the configured model.
Offline: the deterministic leg, no model attached.

    python3 scripts/learning_experiment.py            # live, k=2, 2 cycles
    python3 scripts/learning_experiment.py --offline # deterministic proof
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

from april.learning.experiment import run_experiment


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--k", type=int, default=2, help="base rollouts per cycle")
    parser.add_argument("--cycles", type=int, default=2)
    parser.add_argument("--runs-root", default="runs/experiment")
    parser.add_argument("--offline", action="store_true")
    args = parser.parse_args()

    report = run_experiment(
        k=args.k,
        cycles=args.cycles,
        runs_root=Path(args.runs_root),
        offline=args.offline,
    )
    path = Path(args.runs_root) / "experiment-report.json"
    path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))
    print(f"\nreport: {path}")
    return 0 if report["verdict"]["cycle1_improved"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
