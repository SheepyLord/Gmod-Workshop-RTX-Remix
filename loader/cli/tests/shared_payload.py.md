# shared_payload.py

Exercises private payload updates through the CLI on generated GMA archives. It checks exact folder reuse, extra files, changed timestamps, known and unexplained hard links, read-only files, sharing conflicts, independent extraction, reinstall over a preserved edit, mixed-case paths and rollback ownership. It checks the exit codes and paths from `status --verify` and compares actual sizes and FILETIMEs with the activation records.

Run with `--nlctl <nlctl> --gmapack tools/gmapack/gmapack.py --scratch <test folder>`. Every run restores
the [frozen v0.16.0 journal and private directories](fixtures/v0.16.0/README.md). Without a second executable
the output labels live CLI operations candidate-only. For release QA pass `--released-nlctl <released executable>`.
That build also writes the first generation and rolls back candidate journals. The candidate then reads the
released writer's journal and hold. Each run creates and removes its own scratch subdirectory. Exit zero means every case passed.
