#!/usr/bin/env python3
"""Check a Design Compiler QoR report against simple numeric thresholds."""

from __future__ import annotations

import argparse
import re
from pathlib import Path


def _extract_float(text: str, label: str) -> float:
    pattern = rf"{re.escape(label)}:\s+([-+]?[0-9]*\.?[0-9]+)"
    match = re.search(pattern, text)
    if not match:
        raise ValueError(f"missing QoR field: {label}")
    return float(match.group(1))


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Check DC QoR thresholds")
    parser.add_argument("report", type=Path)
    parser.add_argument("--max-critical-path", type=float)
    parser.add_argument("--min-slack", type=float)
    parser.add_argument("--max-cell-area", type=float)
    args = parser.parse_args(argv)

    text = args.report.read_text()
    critical_path = _extract_float(text, "Critical Path Length")
    slack = _extract_float(text, "Critical Path Slack")
    cell_area = (
        _extract_float(text, "Cell Area") if args.max_cell_area is not None else None
    )

    failures = []
    if args.max_critical_path is not None and critical_path > args.max_critical_path:
        failures.append(
            f"critical path {critical_path:.2f}ns > limit {args.max_critical_path:.2f}ns"
        )
    if args.min_slack is not None and slack < args.min_slack:
        failures.append(f"slack {slack:.2f}ns < limit {args.min_slack:.2f}ns")
    if cell_area is not None and cell_area > args.max_cell_area:
        failures.append(
            f"cell area {cell_area:.2f} > limit {args.max_cell_area:.2f}"
        )

    if failures:
        for failure in failures:
            print(f"FAIL: {failure}")
        return 1

    summary = f"PASS: critical path={critical_path:.2f}ns slack={slack:.2f}ns"
    if cell_area is not None:
        summary += f" cell_area={cell_area:.2f}"
    print(summary)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
