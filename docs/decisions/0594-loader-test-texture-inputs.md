# 0594. Fetch just the texture inputs used by the loader tests

Accepted for the 1.1.1 release checks on 25 December 2026. This amends the loader workflow exception
in [ADR 0033](0033-one-repository-package-inputs-in-git-lfs.md), point 6.

## Why

The Water and Poolrooms tests inspect actual VTF contents. A fresh GitHub loader checkout
contains Git LFS pointers, which are text. Decompressing them as XZ failed before any content
assertion ran. A local checkout with all package inputs did not exercise that failure.

## Decision

The loader build job fetches only the two lists of VTF tags. At this revision those lists
cover 23 water tags and 11 Poolrooms tags, 70,108 stored bytes in all. The remaining package
payloads stay as pointers. Both test suites require actual content on GitHub Actions.
A developer checkout without LFS may skip the checks that need texture bytes after verifying
the pointer metadata against the package index. Other checks, including Lua behavior, still run.

The publication condition, release job, permissions and signing environment stay the same.
The [workflow tests](../../tools/tests/test_build_workflow.py.md) cover the includes, failure
handling and position of the fetch before the loader tests.
