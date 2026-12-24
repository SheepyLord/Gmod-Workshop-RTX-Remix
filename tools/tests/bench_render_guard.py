"""Measure guard time on material lookups, HUD draws or world rendering with mocked engine calls."""
import argparse
import json
from pathlib import Path
import statistics
import subprocess
import sys

import test_render_guard as guard_tests


SCENARIOS = {"materials": "r8_material_bench", "drawing": "hud_bench", "world": "world_bench"}


def benchmark(guard, repeats, lookup_ms, workload="materials"):
    runs = []
    for _ in range(repeats):
        done = subprocess.run(
            [guard_tests.LUAJIT, str(Path(__file__).with_name("render_guard_harness.lua")),
             str(guard), SCENARIOS[workload], str(lookup_ms)], cwd=guard_tests.REPO,
            capture_output=True, encoding="utf-8", errors="replace", timeout=120)
        if done.returncode:
            raise RuntimeError(done.stdout + done.stderr)
        runs.append([json.loads(line[6:]) for line in done.stdout.splitlines() if line.startswith("BENCH ")])
    cases = []
    for position, first in enumerate(runs[0]):
        rows = [run[position] for run in runs]
        measures = {"elapsed_ms", "heap_kib"}
        for row in rows:
            if {key: value for key, value in row.items() if key not in measures} != {
                    key: value for key, value in first.items() if key not in measures}:
                raise RuntimeError("nondeterministic counters: " + first["case"])
        case = dict(first)
        for key in measures.intersection(first):
            case[key] = round(statistics.median(row[key] for row in rows), 6)
        if workload == "materials":
            case["modeled_lookup_ms"] = first["file_reads"] * lookup_ms
        cases.append(case)
    return {"guard": str(guard), "cases": cases, "runs": runs}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--guard", type=Path, default=guard_tests.GUARD)
    parser.add_argument("--baseline-guard", type=Path)
    parser.add_argument("--workload", choices=sorted(SCENARIOS), default="materials")
    parser.add_argument("--lookup-ms", type=float, default=1.0)
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    if not guard_tests.LUAJIT:
        parser.error("LuaJIT is required")
    if args.repeats < 1 or not 0 <= args.lookup_ms <= 10:
        parser.error("repeats must be positive; lookup-ms must be in [0, 10]")
    drawing = args.workload != "materials"
    if not args.out:
        args.out = guard_tests.REPO / (f"out/guard/{args.workload}-cost.json" if drawing else "out/r8-compat/material-cost.json")
    result = {"schema": 1, "workload": args.workload, "repeats": args.repeats,
              "scope": "Added guard I/O and harness elapsed time only; no engine/VFS/GPU or game measurement"}
    if not drawing:
        result.update({"paths_per_case": 1200, "modeled_mounts": 761, "failed_lookup_ms": args.lookup_ms})
    if args.baseline_guard:
        result["baseline"] = benchmark(args.baseline_guard.resolve(), args.repeats, args.lookup_ms, args.workload)
    result["current"] = benchmark(args.guard.resolve(), args.repeats, args.lookup_ms, args.workload)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    for variant in ("baseline", "current"):
        for case in result.get(variant, {}).get("cases", []):
            detail = (f"a frame of {case['calls']} calls" if drawing else
                      f"{case['file_reads']:4d} reads {case['archive_probes']:7d} modeled mount probes")
            if "heap_kib" in case:
                detail += f", {case['heap_kib']:.2f} KiB allocated per frame"
            print(f"{variant:8s} {case['case']:16s} {case['elapsed_ms']:9.3f} ms {detail}")
    print("Receipt:", args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
