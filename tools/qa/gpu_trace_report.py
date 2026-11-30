"""Account for VulkanProfiler command time between real InjectRTX frames."""
from __future__ import annotations

import argparse
from bisect import bisect_right
from collections import Counter, defaultdict
from dataclasses import dataclass
import json
import math
from pathlib import Path
from statistics import median
import sys


@dataclass
class Label:
    name: str
    start: float
    frame_start: float | None
    has_child: bool = False


def path_key(labels, depth):
    names = [label.name for label in labels]
    if "InjectRTX" in names:
        start = names.index("InjectRTX")
        return ("label", *names[start:start + depth + 1])
    return ("label", *names[:depth])


def gpu_report(trace, depth=1):
    if depth < 1:
        raise ValueError("depth must be positive")
    # The layer emits its command buffers in serialization order. Every debug label
    # says "Debug labels" for tid, even when the commands belong to different queues.
    buffers = []
    labels = defaultdict(list)
    pending = defaultdict(list)
    starts = []
    commands = []
    leaves = []
    for event in trace["traceEvents"]:
        category, phase = event.get("cat"), event.get("ph")
        if category not in ("Command buffers", "Debug", "Drawcalls") or phase not in ("B", "E", "X"):
            continue
        queue = (event.get("pid"), event["tid"])
        name = event.get("name")
        if phase != "E" and not isinstance(name, str):
            raise ValueError("trace event missing a name")
        stamp = float(event["ts"])
        if not math.isfinite(stamp):
            raise ValueError("non-finite timestamp")
        if category == "Command buffers":
            if phase == "B":
                buffers.append(queue)
            elif phase == "E" and (not buffers or buffers.pop() != queue):
                raise ValueError("unbalanced command buffers")
        elif category == "Debug":
            if not buffers or phase == "X":
                raise ValueError("expected a begin/end debug label inside a command buffer")
            stack = labels[buffers[-1]]
            if phase == "B":
                if stack:
                    stack[-1].has_child = True
                frame = stack[-1].frame_start if stack else None
                if name == "InjectRTX":
                    starts.append(stamp)
                    frame = stamp
                stack.append(Label(name, stamp, frame))
            else:
                if not stack or (name and stack[-1].name != name) or stamp < stack[-1].start:
                    raise ValueError("unbalanced debug labels")
                label = stack[-1]
                if not label.has_child:
                    leaves.append((label.start, label.frame_start, path_key(stack, depth)))
                stack.pop()
        else:
            if phase == "E":
                if not pending[queue]:
                    raise ValueError("drawcall end without begin")
                begin_name, begin, frame, key = pending[queue].pop()
                if name and name != begin_name:
                    raise ValueError("mismatched drawcall end")
                duration = stamp - begin
            else:
                stack = labels[queue]
                begin = stamp
                frame = stack[-1].frame_start if stack else None
                key = path_key(stack, depth) if stack else ("command", name)
                if phase == "B":
                    pending[queue].append((name, begin, frame, key))
                    continue
                duration = float(event["dur"])
            if not math.isfinite(duration) or duration < 0:
                raise ValueError("invalid drawcall duration")
            commands.append((begin, frame, key, duration))
    if buffers or any(labels.values()) or any(pending.values()):
        raise ValueError("trace ended with open buffers, labels or drawcalls")
    starts.sort()
    if len(starts) < 3 or len(set(starts)) != len(starts):
        raise ValueError("need at least three distinct real InjectRTX starts")

    def frame_index(begin, frame):
        return bisect_right(starts, begin if frame is None else frame) - 1

    interior = range(1, len(starts) - 1)
    totals_us = [0.0 for _ in interior]
    times = [Counter() for _ in interior]
    calls = [Counter() for _ in interior]
    keys = {key for begin, frame, key in leaves if frame_index(begin, frame) in interior}
    for begin, frame, key, duration in commands:
        index = frame_index(begin, frame)
        if index in interior:
            keys.add(key)
            totals_us[index - 1] += duration
            times[index - 1][key] += duration
            calls[index - 1][key] += 1

    frames = [{"real_frame": i + 1, "start_us": starts[i],
               "start_interval_ms": (starts[i + 1] - starts[i]) / 1000,
               "summed_command_ms": totals_us[i - 1] / 1000} for i in interior]
    total = sum(f["summed_command_ms"] for f in frames)
    rows = []
    for key in sorted(keys):
        values = [t[key] / 1000 for t in times]
        counts = [c[key] for c in calls]
        ordered = sorted(values)
        rows.append({"kind": key[0], "path": list(key[1:]), "calls_per_frame": sum(counts) / len(frames),
                     "median_ms": median(ordered), "p10_ms": ordered[math.ceil(.1 * len(frames)) - 1],
                     "p90_ms": ordered[math.ceil(.9 * len(frames)) - 1], "min_ms": ordered[0],
                     "max_ms": ordered[-1], "share": sum(values) / total if total else 0,
                     "frame_ms": values, "frame_calls": counts})
    return {"format": "gpu-trace-report-1", "depth": depth, "real_frames": len(starts),
            "frames": frames, "rows": sorted(rows, key=lambda row: -row["share"])}


def compare(a, b):
    if any(report.get("format") != "gpu-trace-report-1" for report in (a, b)):
        raise ValueError("--compare needs two GPU reports")
    if a["depth"] != b["depth"]:
        raise ValueError("reports must have the same depth")
    def medians(report):
        return {(r["kind"], *r["path"]): r["median_ms"] for r in report["rows"]}
    left, right = medians(a), medians(b)
    rows = []
    for key in sorted(left.keys() | right.keys()):
        x, y = left.get(key), right.get(key)
        rows.append({"kind": key[0], "path": list(key[1:]), "a_ms": x, "b_ms": y,
                     "delta_ms": (y or 0) - (x or 0)})
    return {"format": "gpu-trace-compare-1", "depth": a["depth"], "rows": rows}


def show(report):
    comparing = report["format"] == "gpu-trace-compare-1"
    if comparing:
        print("    A ms     B ms      B-A  Pass")
    else:
        frames = report["frames"]
        print(f'{len(frames)} of {report["real_frames"]} real frames, depth {report["depth"]}. '
              f'Median command sum {median(f["summed_command_ms"] for f in frames):.3f} ms, '
              f'median start interval {median(f["start_interval_ms"] for f in frames):.3f} ms.')
        print(" Calls/f   Median      P10      P90      Min      Max   Share  Pass")
    for row in report["rows"]:
        if comparing:
            values = [row[k] for k in ("a_ms", "b_ms", "delta_ms")]
            columns = " ".join(f"{v:8.3f}" if v is not None else "       -" for v in values)
        else:
            columns = f'{row["calls_per_frame"]:8.2f} ' + " ".join(
                f"{row[k]:8.3f}" for k in ("median_ms", "p10_ms", "p90_ms", "min_ms", "max_ms"))
            columns += f' {row["share"]:7.2%}'
        print(columns, " / ".join(row["path"]))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace", nargs="?", type=Path)
    parser.add_argument("--depth", type=int, default=1)
    parser.add_argument("--compare", nargs=2, type=Path, metavar=("A.json", "B.json"))
    parser.add_argument("--out", type=Path)
    args = parser.parse_args(argv)
    if bool(args.trace) == bool(args.compare):
        parser.error("give one trace or --compare A.json B.json")
    try:
        if args.compare:
            result = compare(*(json.loads(p.read_bytes()) for p in args.compare))
        else:
            result = gpu_report(json.loads(args.trace.read_bytes()), args.depth)
            result["trace"] = args.trace.name
        if args.out:
            args.out.write_text(json.dumps(result, indent=2, allow_nan=False) + "\n", encoding="utf-8")
        show(result)
    except (OSError, KeyError, TypeError, ValueError) as exc:
        print(f"gpu_trace_report: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
