# test_av_check.py

Unit tests for [tools/av_check.py](../av_check.py.md), the local antivirus check of a loader release. They never run
Windows Defender: they feed the tool's readers what Defender prints and records.

- `parse_scan`: a clean scan of `MpCmdRun.exe` ("found no threats", exit 0) is clean; a detection's "Threat : <name>"
  lines name the threat; an error, an unfinished scan or an exit code that disagrees with the text is not clean.
- `matching_detections`: a record of `Get-MpThreatDetection` counts when it is no older than the check and its
  resources name a checked file (without case); older records and other files are left out; a single record (not a
  list) and ISO times are read as well as Windows PowerShell's `/Date(...)/`.

```powershell
python -m unittest tools/tests/test_av_check.py
```

Part of `tools\test.ps1`'s Python tests. No side effects. Exit code 0 when every test passes.
