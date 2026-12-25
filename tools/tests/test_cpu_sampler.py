"""Exercise the sampler against this test's own named Windows threads."""
import ctypes as ct
import hashlib
import io
import json
import os
from pathlib import Path
import queue
import re
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import uuid
from contextlib import contextmanager, redirect_stderr
from functools import partial
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "qa"))
import cpu_sampler as cpu


def child(parse_hex=False):
    name_thread = ct.WinDLL("kernel32").SetThreadDescription
    name_thread.argtypes = [ct.c_void_p, ct.c_wchar_p]
    counters = [0] * 4
    retire = threading.Event()
    ready = [threading.Event() for _ in range(3)]
    if parse_hex:
        parse = cpu.bind(ct.pythonapi, "PyLong_FromUnicodeObject", ct.py_object, ct.py_object, ct.c_int)
        library_work = partial(parse, "f" * 1024**2, 16)
    else:
        # Reuse one context and buffer. PBKDF2's heap calls can put ntdll first in the leaf
        # table even when OpenSSL leads the owner table. Long native calls also keep the
        # interpreter lock free for the Python worker across multiple scheduling intervals.
        library_work = partial(hashlib.sha3_512().update, bytes(64 * 1024**2))

    def run(i, name):
        name_thread(ct.c_void_p(-2), "P1 " + name)
        ready[i].set()
        while True:
            if i == 0:
                library_work()
            elif i == 2 or parse_hex:
                time.sleep(.03)
                if i == 2 and retire.is_set():
                    return
            counters[i] += 1
    name_thread(ct.c_void_p(-2), "P1 control")
    workers = [threading.Thread(target=run, args=(i, name), daemon=True)
               for i, name in enumerate(("library", "python", "sleeper"))]
    for worker in workers:
        worker.start()
    for event in ready:
        event.wait()
    print("ready", flush=True)
    for command in sys.stdin:
        if command.strip() == "quit":
            return
        if command.strip() == "retire":
            retire.set()
            workers[2].join()
            continue
        if command.strip() == "regions":
            alloc = cpu.kernel.VirtualAlloc
            alloc.argtypes, alloc.restype = [cpu.PTR, ct.c_size_t, cpu.DWORD, cpu.DWORD], cpu.PTR
            print(json.dumps([alloc(None, 4096, 0x3000, protection) for protection in (0x20, 0x04)]), flush=True)
            continue
        if command.strip() in ("netapi32.dll", "winspool.drv", "version.dll"):
            load = cpu.kernel.LoadLibraryExW
            load.argtypes, load.restype = [ct.c_wchar_p, cpu.PTR, cpu.DWORD], cpu.PTR
            print(json.dumps(load(command.strip(), None, 0x801)), flush=True)  # System32, no initialization
            continue
        counters[3] += 1
        print(json.dumps(counters), flush=True)


@contextmanager
def child_process(*, parse_hex=False):
    command = [sys.executable, "-I", "-B", __file__, "--child"]
    if parse_hex:
        command.append("--parse-hex")
    process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
                               creationflags=subprocess.HIGH_PRIORITY_CLASS)
    lines = queue.Queue()
    def read():
        for line in process.stdout:
            lines.put(line.strip())
    reader = threading.Thread(target=read, daemon=True)
    reader.start()
    def progress(command="counters"):
        process.stdin.write(command + "\n")
        process.stdin.flush()
        return json.loads(lines.get(timeout=10))
    try:
        if lines.get(timeout=15) != "ready":
            raise RuntimeError("child failed to start its named threads")
        yield process, progress
    finally:
        if process.poll() is None:
            process.stdin.write("quit\n")
            process.stdin.flush()
            try:
                process.wait(4)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        reader.join(5)
        process.stdin.close()
        process.stdout.close()


LIBRARY = re.compile(r"^(?:libcrypto.*\.dll|_hashlib\.pyd|libeay32\.dll)$", re.I)
PYTHON = re.compile(r"^python\d+t?(?:_d)?\.dll$", re.I)


@unittest.skipUnless(os.name == "nt" and ct.sizeof(ct.c_void_p) == 8, "x64 Windows sampler")
class CpuSamplerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # The sampler and its target run ahead of other programs' threads. The tests check how the sampler divides its
        # target's time; how Windows divides the processors between the target and another checkout's build is no part
        # of them, and beside three busy threads a processor it decided three runs in four.
        process = cpu.bind(cpu.kernel, "GetCurrentProcess", cpu.PTR)()
        usual = cpu.bind(cpu.kernel, "GetPriorityClass", cpu.DWORD, cpu.PTR)(process)
        change = cpu.bind(cpu.kernel, "SetPriorityClass", ct.c_int, cpu.PTR, cpu.DWORD)
        if not usual or not change(process, subprocess.HIGH_PRIORITY_CLASS):
            raise ct.WinError(ct.get_last_error())
        cls.addClassCleanup(change, process, usual)

    def test_marker_window_weights_and_progress(self):
        with child_process() as (process, progress):
            with cpu.Sampler(process.pid, threads=["^P1 "], stack_scan=True,
                             groups=["python-test=^python[0-9]"]) as sampler:
                sampler.start()
                time.sleep(1.8)
                sampler.stop()
                before = progress()
                result = json.loads(json.dumps(sampler.report(), allow_nan=False))
                deadline = time.monotonic() + 6
                while True:
                    time.sleep(.12)
                    after = progress()
                    if all(a > b for a, b in zip(after, before)) or time.monotonic() >= deadline:
                        break
                self.assertTrue(all(a > b for a, b in zip(after, before)), (before, after))
        rows = {r["name"]: r for r in result["threads"]}
        self.assertEqual(set(rows), {"P1 library", "P1 python", "P1 sleeper", "P1 control"})
        self.assertGreater(result["achieved_hz"], 10)
        self.assertGreaterEqual(result["suspend_worst_us"], result["suspend_median_us"])
        self.assertGreaterEqual(result["sampler_cpu_ms"], 0)  # counted in ticks of 15.6 ms: less than one is 0
        self.assertGreaterEqual(result["profiler_process_cpu_ms"], 0)
        self.assertEqual(result["no_owner_samples"], sum(r["no_owner_samples"] for r in rows.values()))
        total = sum(r["cycles"] for r in rows.values())
        self.assertGreater(total, 0)
        self.assertGreater((rows["P1 library"]["cycles"] + rows["P1 python"]["cycles"]) / total, .90)
        self.assertLess(rows["P1 sleeper"]["cycles"] / total, .06)
        for name in ("P1 library", "P1 python"):
            self.assertGreater(rows[name]["cycles"] / total, .08)
        for r in rows.values():
            self.assertEqual(r["top_chains"], [])
            self.assertNotIn("chains_through", r)
            self.assertGreater(r["samples"], 12)
            for kind in ("by_group", "by_owner_group", "by_module", "by_owner_module"):
                self.assertEqual(sum(b["samples"] for b in r[kind]), r["samples"])
                self.assertEqual(sum(b["cycles"] for b in r[kind]), r["cycles"])
                self.assertAlmostEqual(sum(b["share"] for b in r[kind]), float(r["cycles"] > 0))
                ms = sum(b["ms"] for b in r[kind]) + r["unweighted_cpu_ms"]
                self.assertAlmostEqual(ms, r["user_ms"] + r["kernel_ms"], places=6)
            self.assertAlmostEqual(r["cpu_ms_per_second"], (r["user_ms"] + r["kernel_ms"]) / result["seconds"])
            for kind in ("top_functions", "top_owner_functions", "top_owner_pairs"):
                self.assertTrue({"module", "function", "source", "samples", "cycles", "ms", "share"} <= r[kind][0].keys())
            self.assertIn("owner_module", r["top_owner_pairs"][0])
        lib = rows["P1 library"]
        self.assertRegex(lib["by_module"][0]["module"], LIBRARY)
        self.assertTrue(LIBRARY.match(lib["by_owner_module"][0]["module"]) or
                        PYTHON.match(lib["by_owner_module"][0]["module"]))
        self.assertRegex(rows["P1 python"]["by_module"][0]["module"], PYTHON)
        self.assertEqual(rows["P1 python"]["by_group"][0]["group"], "python-test")
        self.assertTrue(any(b["source"] in ("nearest-export", "pdb") for b in lib["top_functions"]))
        self.assertTrue(any(PYTHON.match(b["owner_module"]) and cpu.INFRA.fullmatch(b["module"])
                            for r in rows.values() for b in r["top_owner_pairs"]))

    def test_live_chain_order_and_filter(self):
        with child_process(parse_hex=True) as (process, _):
            with cpu.Sampler(process.pid, threads=["library$|sleeper$"], seconds=1.2, chains=8, chain_rows=12,
                             chain_leaf=["^PyLong_FromString$", "!PyLong_FromUnicodeObject$"]) as sampler:
                sampler.start()
                sampler.wait()
                report = sampler.report()
        self.assertEqual(report["stack_bytes"], 4096)  # chains enable the existing stack scan
        by_name = {r["name"]: r for r in report["threads"]}
        sleeper = by_name["P1 sleeper"]
        self.assertTrue(any(cpu.INFRA.fullmatch(frame["symbol"].split("!")[0])
                            for row in sleeper["top_chains"] for frame in row["chain"][1:]))
        thread = by_name["P1 library"]
        self.assertGreater(thread["samples"], 15)
        self.assertTrue(0 < len(thread["top_chains"]) <= 12)
        groups = {g["symbol"].split("!", 1)[1]: g for g in thread["chains_through"]}
        inner, outer = groups["PyLong_FromString"], groups["PyLong_FromUnicodeObject"]
        self.assertGreater(inner["cycles"], 0)
        for row in inner["chains"]:
            frames = row["chain"]
            self.assertLessEqual(len(frames), 9)
            names = [f["symbol"] for f in frames]
            self.assertIn(inner["symbol"], names)
            self.assertTrue(all(f["source"] for f in frames))
            if outer["symbol"] in names and names.index(inner["symbol"]) < names.index(outer["symbol"]):
                later = names[names.index(outer["symbol"]) + 1:]
                # ctypes calls Python's native parser through libffi (or a statically linked _ctypes).
                if any(re.search(r"(?:ffi[^!]*\.dll|_ctypes\.pyd)!", n, re.I) for n in later):
                    self.assertGreater(row["ms"], 0)
                    break
        else:
            self.fail(f"expected parse <- PyLong_FromUnicodeObject <- ffi in {inner['chains']}")

    def test_chain_aggregation_before_limits(self):
        ip_names = {1: ("Wait", "nearest-export"), 2: ("Sync", "pdb-unverified"), 3: ("Sync", "pdb-unverified"),
                    4: ("Lock", "pdb"), 5: ("Upload", "pdb"), 6: ("Busy", "pdb")}
        wait, sync, sync2 = ("ntdll.dll", 1), ("runtime.dll", 2), ("runtime.dll", 3)
        lock, upload = ("game.dll", 4), ("game.dll", 5)
        raw = {(("game.dll", 6),): (2, 600), (wait, sync, sync2, lock): (2, 100),
               (wait, sync2, lock): (1, 80), (wait, sync, upload, sync2): (4, 120)}
        filters = [re.compile(p) for p in ("^Sync$", "runtime.dll!Sync", "Wait")]
        tables = cpu.chain_tables(raw, lambda m, ip: ip_names[ip], 1000, 20, 1, filters)
        self.assertEqual(tables["top_chains"][0]["cycles"], 600)
        matched = {g["symbol"]: g for g in tables["chains_through"]}
        self.assertEqual(set(matched), {"runtime.dll!Sync", "ntdll.dll!Wait"})
        group = matched["runtime.dll!Sync"]
        self.assertEqual((group["samples"], group["cycles"], group["share"], group["ms"]), (7, 300, .3, 6))
        self.assertEqual(len(group["chains"]), 1)
        heavy = group["chains"][0]
        self.assertEqual((heavy["samples"], heavy["cycles"]), (3, 180))
        self.assertAlmostEqual(heavy["ms"], 3.6)
        self.assertEqual([(f["symbol"], f["source"]) for f in heavy["chain"]],
                         [("ntdll.dll!Wait", "nearest-export"), ("runtime.dll!Sync", "pdb-unverified"),
                          ("game.dll!Lock", "pdb")])
        self.assertEqual(matched["ntdll.dll!Wait"]["chains"], group["chains"])
        raw = {(("anonymous-exec", 9), ("anonymous-exec", 10), ("anonymous-exec", 10)): (1, 20)}
        plain = cpu.chain_tables(raw, lambda m, ip: ("(unresolved)", "unresolved"), 20, 1, 2, [])
        self.assertNotIn("chains_through", plain)
        self.assertEqual([f["address"] for f in plain["top_chains"][0]["chain"]], [9, 10])

    def test_chain_options(self):
        for options in ({"chains": -1}, {"chains": 9}, {"chain_rows": 0}, {"chain_leaf": ["Sync"]}):
            with self.subTest(options=options), self.assertRaises(ValueError):
                cpu.Sampler(1, **options)

    def test_pdb_section_layout(self):
        def section(name, vsize, raw, flags):
            return struct.pack("<8sIII16xI", name, vsize, 4096, raw, flags)
        text = section(b".text", 190, 512, 0x60000020)
        rdata = section(b".rdata", 64, 512, 0x40000040)
        headers = text + rdata
        # A small MSF directory with a two-page, non-contiguous DBI stream. Its
        # SectionHdr stream number straddles the page boundary at byte 511.
        block = 512
        data = bytearray(8 * block)
        data[:32] = b"Microsoft C/C++ MSF 7.00\r\n\x1aDS\0\0\0"
        directory = struct.pack("<10I", 6, cpu.INVALID, cpu.INVALID, cpu.INVALID, 513, cpu.INVALID, 80, 5, 7, 6)
        struct.pack_into("<6I", data, 32, block, 1, 8, len(directory), 0, 3)
        struct.pack_into("<I", data, 3 * block, 4)
        data[4 * block:4 * block + len(directory)] = directory
        struct.pack_into("<iI", data, 5 * block, -1, 19990903)
        struct.pack_into("<II", data, 5 * block + 48, 12, 437)
        data[6 * block - 1] = 5
        data[6 * block:6 * block + len(headers)] = headers
        scratch = ROOT / "out" / "tmp"
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=scratch) as tmp:
            pdb = Path(tmp) / "sections.pdb"
            pdb.write_bytes(data)
            image = SimpleNamespace(section_headers=headers, size_of_code=512)
            self.assertEqual(cpu.check_pdb_layout(image, pdb)["status"], "match")
            for different in (section(b".code", 190, 512, 0x20), section(b".text", 192, 512, 0x20)):
                image.section_headers = different + rdata
                self.assertEqual(cpu.check_pdb_layout(image, pdb)["status"], "mismatch")
            image.section_headers, image.size_of_code = headers, 1024
            layout = cpu.check_pdb_layout(image, pdb)
            self.assertEqual((layout["status"], layout["pdb_code_bytes"]), ("mismatch", 512))
            self.assertTrue(layout["section_names_and_sizes_match"])
            data[6 * block - 1] = data[7 * block] = 255
            pdb.write_bytes(data)
            self.assertEqual(cpu.check_pdb_layout(image, pdb)["status"], "unavailable")

    def test_rebuilt_pdb_names_are_unverified_only_for_mapped_module(self):
        scratch = ROOT / "out" / "tmp"
        scratch.mkdir(parents=True, exist_ok=True)
        with child_process(parse_hex=True) as (process, _), tempfile.TemporaryDirectory(dir=scratch) as tmp:
            with cpu.Sampler(process.pid, main=True) as inventory:
                runtime = next(m for m in inventory.modules.history if PYTHON.fullmatch(m.name))
            pdb = Path(runtime.path).with_suffix(".pdb")
            reader = cpu.Symbols([])
            if not pdb.is_file() or not runtime.pdb or reader.file_id(pdb) != runtime.pdb:
                self.skipTest("optional matching interpreter PDB is absent")
            # Simulate a rebuild of the same code in a private copy of the symbol file.
            # Change the info stream's GUID, including any older copy from incremental
            # linking. The functions and the final section headers stay in place.
            age = struct.pack("<I", runtime.pdb["age"])
            marker = age + uuid.UUID(runtime.pdb["guid"]).bytes_le
            data = pdb.read_bytes()
            self.assertIn(marker, data)
            changed = uuid.uuid4()
            rebuilt = Path(tmp) / pdb.name
            rebuilt.write_bytes(data.replace(marker, age + changed.bytes_le))
            self.assertEqual(reader.file_id(rebuilt), {"guid": str(changed), "age": runtime.pdb["age"]})

            with cpu.Sampler(process.pid, threads=["library$"], seconds=.15, symbols=[rebuilt]) as strict:
                strict.start()
                strict.wait()
                base_report = strict.report()
            original = next(m for m in base_report["modules"] if m["module"] == runtime.name)
            self.assertEqual(original["pdb_status"], "mismatch")

            exe = Path(sys.executable).name
            options = [f"{runtime.name.upper()}={rebuilt}", f"{exe}={rebuilt}"]
            errors = io.StringIO()
            with redirect_stderr(errors), cpu.Sampler(process.pid, threads=["library$"], seconds=.7, chains=8,
                                                      chain_leaf=["PyLong_FromString"], symbols_for=options) as sampler:
                sampler.start()
                sampler.wait()
                report = sampler.report()
                self.assertIs(report, sampler.report())
            warnings = [line for line in errors.getvalue().splitlines() if line.startswith("WARNING ")]
            self.assertEqual(len(warnings), 2, warnings)
            self.assertEqual(sum(runtime.name in line for line in warnings), 1)
            records = {m["module"].lower(): m for m in report["modules"]}
            used = records[runtime.name.lower()]
            self.assertEqual(used["pdb_status"], "pdb-unverified")
            self.assertEqual(used["layout_check"]["status"], "match")
            self.assertEqual(used["loaded_pdb_id"], reader.file_id(rebuilt))
            self.assertNotEqual(used["image_pdb_id"], used["loaded_pdb_id"])
            self.assertEqual(records[exe.lower()]["pdb_status"], "layout-mismatch")
            thread = report["threads"][0]
            for table in ("top_functions", "top_owner_functions", "top_owner_pairs"):
                sources = {r["source"] for r in thread[table] if r["module"] == runtime.name}
                self.assertIn("pdb-unverified", sources)
                self.assertNotIn("pdb", sources)
            groups = thread["chains_through"]
            self.assertTrue(groups)
            self.assertTrue(all(g["source"] == "pdb-unverified" for g in groups))
            for row in thread["top_chains"] + groups[0]["chains"]:
                for frame in row["chain"]:
                    if frame["symbol"].startswith(runtime.name + "!"):
                        self.assertNotEqual(frame["source"], "pdb")

    def test_selection_and_process_exit(self):
        with child_process() as (process, _):
            with cpu.Sampler(process.pid, threads=["sleeper$"], top=2, main=True, hz=100) as sampler:
                sampler.start()
                time.sleep(.12)
                process.stdin.write("quit\n")
                process.stdin.flush()
                process.wait(5)
                sampler.stop()
                report = sampler.report()
        self.assertEqual(report["main_source"], "oldest")
        names = {r["name"] for r in report["threads"]}
        self.assertTrue({"P1 sleeper", "P1 control"} <= names)
        self.assertTrue({"P1 library", "P1 python"} & names)
        self.assertTrue(all(r["exited"] for r in report["threads"]))

    def test_thread_exit_while_peers_continue(self):
        with child_process() as (process, progress):
            with cpu.Sampler(process.pid, threads=["sleeper|python"], hz=100) as sampler:
                sampler.start()
                time.sleep(.1)
                process.stdin.write("retire\n")
                process.stdin.flush()
                progress()  # child acknowledges after the sleeper has joined
                time.sleep(.1)
                sampler.stop()
                report = sampler.report()
                before = progress()
                time.sleep(.1)
                self.assertGreater(progress()[1], before[1])
        rows = {t["name"]: t for t in report["threads"]}
        self.assertTrue(rows["P1 sleeper"]["exited"])
        self.assertFalse(rows["P1 python"]["exited"])
        self.assertLess(rows["P1 sleeper"]["samples"], rows["P1 python"]["samples"])

    def test_context_exception_resumes_thread(self):
        with child_process() as (process, progress):
            with cpu.Sampler(process.pid, threads=["python$"], seconds=.2) as sampler:
                with patch.object(cpu.kernel, "GetThreadContext", side_effect=RuntimeError("context test")):
                    with self.assertRaisesRegex(RuntimeError, "context test"):
                        sampler.start()
                        sampler.wait()
            before = progress()
            time.sleep(.12)
            self.assertGreater(progress()[1], before[1])

    def test_cli_rejects_unreadable_symbols_and_keeps_module_totals(self):
        scratch = ROOT / "out" / "tmp"
        scratch.mkdir(parents=True, exist_ok=True)
        with child_process() as (process, _), tempfile.TemporaryDirectory(dir=scratch) as tmp:
            result = Path(tmp) / "report.json"
            pdb = Path(tmp) / Path(sys.executable).with_suffix(".pdb").name
            pdb.write_bytes(b"incomplete PDB")
            command = [sys.executable, "-B", str(Path(cpu.__file__)), "--pid", str(process.pid), "--threads",
                       "python$", "--seconds", ".15", "--symbols", str(pdb), "--out", str(result)]
            output = subprocess.run(command, capture_output=True, text=True, timeout=20,
                                    creationflags=subprocess.HIGH_PRIORITY_CLASS)
            self.assertEqual(output.returncode, 0, output.stdout + output.stderr)  # say why, where it fails
            report = json.loads(result.read_bytes())
        self.assertIn("PDB unreadable", output.stdout)
        record = next(m for m in report["modules"] if m["module"].lower() == Path(sys.executable).name.lower())
        self.assertEqual(record["pdb_status"], "unreadable")
        self.assertGreater(report["threads"][0]["cycles"], 0)

    def test_refuses_own_and_missing_process(self):
        with self.assertRaises(ValueError):
            cpu.Sampler(os.getpid())
        with self.assertRaises(OSError):
            cpu.Sampler(0xfffffffe)

    def test_private_code_and_new_module(self):
        with child_process() as (process, request):
            with cpu.Sampler(process.pid, main=True) as sampler:
                modules = sampler.modules
                executable, data = request("regions")
                self.assertEqual(modules.locate(executable), "anonymous-exec")
                self.assertEqual(modules.locate(data), "anonymous")
                loaded = {image.name.lower() for image in modules.history}
                name = next(n for n in ("netapi32.dll", "winspool.drv", "version.dll") if n not in loaded)
                base = request(name)
                self.assertTrue(base)
                self.assertEqual(modules.locate(base).name.lower(), name)

    def test_call_encodings(self):
        for hex_bytes in ("e8 00 00 00 00", "ff d0", "ff 10", "41 ff d2", "ff 50 04",
                          "ff 14 24", "ff 54 24 08", "ff 15 00 00 00 00", "ff 90 00 00 00 00",
                          "ff 14 25 00 00 00 00", "ff 94 24 00 00 00 00"):
            code = bytes.fromhex(hex_bytes)
            self.assertTrue(cpu.call_ends_at(code, len(code)), hex_bytes)
        for hex_bytes in ("", "90", "ff e0", "ff 18", "ff 14", "ff 15", "ff 14 25", "ff 10 90"):
            code = bytes.fromhex(hex_bytes)
            self.assertFalse(cpu.call_ends_at(code, len(code)), hex_bytes)

    def test_groups_from_session_layout(self):
        exe = Path("fixture/bin/win64/gmod.exe")
        groups = cpu.Groups([], exe)
        modules = {"lua": ["lua_shared.dll", "anonymous-exec"],
                   "runtime": ["d3d9.dll", "_nvngx.dll", "nvngx_dlssd.dll", "NRC_Vulkan.dll", "NRD.dll",
                               "sl.interposer.dll", "usd_usdShade.dll", "tbb12.dll", "NvLowLatencyVk.dll"],
                   "gpu-driver": ["nvoglv64.dll", "nvgpucomp64.dll"],
                   "native-addons": ["gmcl_rtxdebug_win64.dll", "gmsv_mmdhl_win64.dll", "mmdhl_runtime_win64.dll"],
                   "game": ["engine.dll", "client.dll", "shaderapidx9.dll"]}
        for group, names in modules.items():
            for name in names:
                self.assertEqual(groups.classify(name), group, name)
        self.assertEqual(groups.classify("example.dll", exe.parent / "example.dll"), "game")
        self.assertEqual(groups.classify("user32.dll", Path(os.environ["SystemRoot"]) / "System32/user32.dll"), "os")
        override = cpu.Groups(["runtime=^only-test$"], exe)
        self.assertEqual(override.classify("d3d9.dll"), "other")
        self.assertEqual(override.classify("only-test"), "runtime")


if __name__ == "__main__":
    if sys.argv[1:2] == ["--child"]:
        child(parse_hex="--parse-hex" in sys.argv[2:])
    else:
        unittest.main()
