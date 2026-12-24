# 0466. Lua work on busy maps and in a large library

Local trial on `codex/perf23`, 2026-12-23. Package only. Related decisions include
[0258](0258-the-library-window-adds-rows-for-new-characters.md) and
[0511](0511-the-render-guard-looks-a-drawing-calls-caller-up-once.md).

## Context

In a library with 737 entries, changing the scale of one character checked the
metadata of all 737 and rebuilt rows. On a map with 5,801 static props, moving
light helpers to valid positions took over four million distance comparisons.
Each frame also copied a pending texture queue just to visit up to 64 entries.

## Decision

For a local placement relist the changed entry. A missing or hidden record,
shared character or broader edit still goes through a full listing. Reuse open
panels only while library, sort order, view, search, translated names and language
still agree. A listing prepared during the initial single-player Workshop scan
shares the scan's time limit. Publish it atomically. A concurrent edit invalidates
the work. Cache successful texture metadata reads only until the scan yields
and avoid rewriting an unchanged install journal. Retired characters can still
load in saves without keeping all their decoded metadata in the library.

During initial helper placement and a forced recalculation, index nearby prop
origins in XY cells. Keep map order, include a margin larger than the largest
search radius and use the original three-dimensional distance test. Discard
the index when placement ends. Keep every light submission. Permanent helpers
can skip the search for a player-model copy.

The render guard remembers the policy for a callback's source by weak function
identity. It evaluates the active event, material and dynamic conditions at call
time. Matched scopes may reuse the last record of their own undo log. Preserve
failure unwinding, inherited scopes, native return values and the original
diagnostic location. Outline tracking shares immutable material sets for a model
and skin while keeping entity-specific overrides private. Repeated particle names
and the character alpha scan use their existing limits without repeating the
whole normalization pass.

The category queue visits only the current window and compacts in order after
expirations. Start or renew the watch before a callback can re-enter or replace the
queue. A reset leaves the replacement queue in charge. An exception closes gaps
before the original error propagates. Preserve the ten-second watch for additional
texture variants and the hard limit on pending entries.

## Consequences

The model library and pending material queue keep their synchronous public APIs.
Ordinary draws still perform shader checks and all helpers still reach the engine.
The scan's budget limits work between file calls. One slow file operation can
still exceed it.

## Alternatives considered

Temporarily detaching the normal draw override from each light helper increased
median time in a live test and was removed. Sharing mutable model tables or hiding
fields until their first read would change what add-ons see. Neither was adopted.
