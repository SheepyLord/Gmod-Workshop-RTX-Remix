# test_gpu_trace_report.py

Builds a five-frame VulkanProfiler trace in memory and checks that dropping the first and last frames leaves the three interior frames. A second queue overlaps the first, with a command crossing a frame boundary and another starting exactly on one. The fixture includes nested debug labels, direct commands on parents, an empty present label, unlabelled commands and both begin/end and complete events.

```powershell
python tools/tests/test_gpu_trace_report.py -v
```

The tests check depth-1 and depth-2 sums, per-frame counts, percentiles, shares, empty and absent rows, the comparison direction, and rejection of unbalanced traces and reports at different depths. The CLI round trip writes its input and reports into a temporary directory under `out/tmp`. It requires only the Python standard library. Exit 0 means success and a nonzero status indicates a failure. [GPU report usage](../qa/gpu_trace_report.py.md)
