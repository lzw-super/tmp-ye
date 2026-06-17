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
    args = parser.parse_args(argv)

    text = args.report.read_text()
    critical_path = _extract_float(text, "Critical Path Length")
    slack = _extract_float(text, "Critical Path Slack")

    failures = []
    if args.max_critical_path is not None and critical_path > args.max_critical_path:
        failures.append(
            f"critical path {critical_path:.2f}ns > limit {args.max_critical_path:.2f}ns"
        )
    if args.min_slack is not None and slack < args.min_slack:
        failures.append(f"slack {slack:.2f}ns < limit {args.min_slack:.2f}ns")

    if failures:
        for failure in failures:
            print(f"FAIL: {failure}")
        return 1

    print(f"PASS: critical path={critical_path:.2f}ns slack={slack:.2f}ns")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
