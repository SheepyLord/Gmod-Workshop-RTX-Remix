# accelerator_grant.py

Runs one proxy and synthetic game layout against a generated schema-1 development package. CTest supplies the host, proxy, fake runtime directory, filesystem fixture directory, scratch directory and optional main-route launcher. Use `ctest -R nl_accelerator_grant_ --output-on-failure` in the Release build directory.

It compares ANSI and wide add-on and marker listings with the start’s report. Cases include opt-out, config and launch opt-in, a failed runtime, same-size Lua and DLL edits with restored timestamps, an extra Lua file, another runtime owner, a concurrent loader-off game and a stale marker. Files are confined to a temporary directory under the repository’s `out`. The script kills its own held synthetic process, removes its fixtures, and returns zero on success.
