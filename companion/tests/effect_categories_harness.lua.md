# effect_categories_harness.lua

Fake Source/Remix engine running the complete production effect category observer in LuaJIT.
Invoked by test_effect_categories.py, with observer path and scenario arguments. Scenarios:
normal, off, server, no_api, changes, wrappers, retry, bounded, late_hash and quiet (R28: no rebuild of the
lists while nothing changes, one after a change, counted by the sorts). Asserts category
contents, API behavior, no cold material loads, malformed/shared texture exclusion, lookup
budgets and failed-publication backoff. Prints PASS on success; exits nonzero on assertion.
No files, game sessions, configs, Steam state or network are changed.

R20-D bounds animated/hash-heavy materials to 64 input hashes each and each published category
to 4,096 hashes. `hash_budget` checks a 10,000-hash response; no unbounded CSV reaches the API.

Live DX7 coverage: normalize shader _DX suffixes, read packed $flags, recognize standard white
aliases and clear stale observer bindings on both color-material helpers. The packed_flags and
color_helper scenarios supplement the hash budgets and normal classifications.

`burst` draws 500 sprites with one material alias and then changes its name twice.
The observer still reads every name and treats a doubled prefix separately. The test counts
normalizations and checks that a world texture's 64 hashes need no effect-list formatting.

`revision` gives the native stand-in a revision: the draw cache is read again only after it changed, ordinary materials
are not looked up again, a new effect, a late hash and a material the render guard reports as changed are published within
the times of before, a change nobody reports within the twenty-second look, and effects still drawn do not expire. A
changed material that cannot say its name has all of them looked at again. `revision_gone`: the tracker stops answering,
and a new effect is still published within 2.5 s.
