"""Small VulkanProfiler traces with independently countable command intervals."""
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "qa"))
import gpu_trace_report as gpu


def trace():
    events = []
    def put(cat, ph, ts, name, tid="graphics", **extra):
        events.append(dict(cat=cat, ph=ph, ts=ts, name=name, tid=tid, pid=0, **extra))
    def label(ph, when, name):
        put("Debug", ph, when, name, "Debug labels")
    for frame in range(5):
        t = frame * 10000
        put("Command buffers", "B", t, "cb")
        label("B", t, "InjectRTX")
        put("Drawcalls", "X", t, "copy", dur=20)
        label("B", t + 20, "Lighting")
        put("Drawcalls", "X", t + 20, "barrier", dur=100)
        label("B", t + 120, "Shade")
        put("Drawcalls", "B", t + 150, "dispatch")
        put("Drawcalls", "E", t + 150 + frame * 1000, "dispatch")
        label("E", t + 4500, "Shade")
        label("E", t + 4500, "Lighting")
        label("E", t + 4500, "InjectRTX")
        label("B", t + 5000, "UI")
        label("B", t + 5000, "Paint")
        put("Drawcalls", "X", t + 5010, "draw", dur=200)
        label("E", t + 5250, "Paint")
        label("E", t + 5250, "UI")
        label("B", t + 6000, "Queue Present")
        label("E", t + 6500, "Queue Present")
        put("Command buffers", "E", t + 6500, "cb")
    # A second queue serialized later overlaps graphics. Its first command crosses
    # an InjectRTX start. The second starts exactly on one.
    put("Command buffers", "B", 19500, "fg", "compute")
    put("Drawcalls", "X", 19500, "copy", "compute", dur=1000)
    label("B", 20000, "DLFG")
    put("Drawcalls", "X", 20000, "interpolate", "compute", dur=250)
    label("E", 20250, "DLFG")
    put("Command buffers", "E", 20500, "fg", "compute")
    return {"traceEvents": events}


def rows(report):
    return {tuple(r["path"]): r for r in report["rows"]}


class GpuTraceTests(unittest.TestCase):
    def test_frames_paths_zeros_and_distribution(self):
        report = gpu.gpu_report(trace())
        self.assertEqual(report["real_frames"], 5)
        self.assertEqual([f["real_frame"] for f in report["frames"]], [2, 3, 4])
        for f, expected in zip(report["frames"], (2.32, 2.57, 3.32)):
            self.assertAlmostEqual(f["summed_command_ms"], expected)
            self.assertEqual(f["start_interval_ms"], 10)
        by_path = rows(report)
        light = by_path["InjectRTX", "Lighting"]
        self.assertEqual(light["calls_per_frame"], 2)
        self.assertEqual([light[k] for k in ("median_ms", "p10_ms", "p90_ms", "min_ms", "max_ms")],
                         [2.1, 1.1, 3.1, 1.1, 3.1])
        self.assertAlmostEqual(light["share"], 6.3 / 8.21)
        self.assertEqual(by_path["copy",]["kind"], "command")
        self.assertEqual(by_path["copy",]["frame_ms"], [1, 0, 0])
        self.assertEqual(by_path["DLFG",]["frame_calls"], [0, 1, 0])
        self.assertEqual(by_path["DLFG",]["calls_per_frame"], 1 / 3)
        self.assertEqual(by_path["Queue Present",]["max_ms"], 0)
        self.assertAlmostEqual(sum(r["share"] for r in by_path.values()), 1)
        deep = gpu.gpu_report(trace(), 2)
        deeper = rows(deep)
        self.assertEqual(report["frames"], deep["frames"])
        self.assertEqual(deeper["InjectRTX", "Lighting", "Shade"]["median_ms"], 2)
        self.assertEqual(deeper["InjectRTX", "Lighting"]["median_ms"], .1)
        self.assertEqual(deeper["InjectRTX",]["median_ms"], .02)
        self.assertEqual(deeper["UI", "Paint"]["median_ms"], .2)

    def test_compare_cli_roundtrip(self):
        scratch = ROOT / "out" / "tmp"
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=scratch) as tmp, redirect_stdout(io.StringIO()):
            folder = Path(tmp)
            input_file, a, b, comparison = [folder / n for n in ("input.json", "a.json", "b.json", "diff.json")]
            data = trace()
            input_file.write_text(json.dumps(data), encoding="utf-8")
            self.assertEqual(gpu.main([str(input_file), "--out", str(a)]), 0)
            for event in data["traceEvents"]:
                if event["name"] == "interpolate":
                    event["dur"] *= 2
                elif event["name"] == "draw":
                    event["dur"] = 100
                elif event["name"] == "DLFG":
                    event["name"] = "New FG"
            input_file.write_text(json.dumps(data), encoding="utf-8")
            self.assertEqual(gpu.main([str(input_file), "--out", str(b)]), 0)
            self.assertEqual(gpu.main(["--compare", str(a), str(b), "--out", str(comparison)]), 0)
            diff = rows(json.loads(comparison.read_bytes()))
        self.assertEqual(diff["UI",]["a_ms"], .2)
        self.assertEqual(diff["UI",]["delta_ms"], -.1)
        self.assertIsNone(diff["New FG",]["a_ms"])
        self.assertIsNone(diff["DLFG",]["b_ms"])
        self.assertEqual(diff["DLFG",]["delta_ms"], 0)

    def test_rejects_incomplete_and_incomparable_inputs(self):
        with self.assertRaisesRegex(ValueError, "open buffers"):
            gpu.gpu_report({"traceEvents": trace()["traceEvents"][:-1]})
        with self.assertRaisesRegex(ValueError, "three distinct"):
            gpu.gpu_report({"traceEvents": []})
        with self.assertRaisesRegex(ValueError, "same depth"):
            gpu.compare(gpu.gpu_report(trace(), 1), gpu.gpu_report(trace(), 2))


if __name__ == "__main__":
    unittest.main()
