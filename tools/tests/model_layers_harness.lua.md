# model_layers_harness.lua

The guest tests also run the alpha controller, supplied in place of the
outline controller for those cases. The fixture shares the runtime texture
settings across both hook sets and verifies discovery of a client-only
model and all 64 alpha entries. Neither set may repeat the other's work.
The `older_*` cases start with a host's copy that does not say it is ready. In
the `viewed_*` cases that copy has globals of its own, as in the server view,
and the local one starts.

GPU-free client fixture for the shipped outline module. Called by
[test_model_layers.py](test_model_layers.py.md) with the production Lua path, a scenario and a mode:
`default`, or `legacy` (`nativeloader_model_layers_revisit 0`, the rule before performance round 2:
every followed entity again within 256 slots a frame). Mocks only engine and native boundaries
(entities, `ents.GetAll`, `RemixMaterial`, `RemixConfig`, a clock) and counts the engine and native
calls.

- Revisits (`revisit`): the period is a switch (default 0.25, not archived); a settled entity is looked
  at three to five times in a second by default and every frame in `legacy`; a changed sub-material
  is seen within 16 frames at 60 frames a second (the next frame in `legacy`); a new entity is looked at
  in the next frame in both modes; a removed one is dropped at its turn.

- Both settings: `nativeloader_ignore_outlines` archived with default 1, and
  `nativeloader_ignore_outline_shells` archived with default 0; `rtx.gmod.ignoreOutlineMeshes` is
  sent `False` unless the shell setting is on, and the two rules toggle independently (`shells`).
- Names: the MMD family's hei/touming, ordinary-image protection (`collision`, `ordinary_hei`),
  sub-materials added and removed (`submaterial`), private proxies and slots without a material
  (`proxy`), clientside entities (`client_entity`), skin changes (`skin_change`).
- The `shared` case gives two entities of one skin separate overrides, then turns one into a
  brush and checks its old proxy can be collected. A model with late materials still contributes.
- Only model entities: map textures named `*_outline` in Remix's cached-material registry, on a brush
  entity or on the world are never hidden or tracked, and the registry is not scanned (`world`, and
  every scenario).
- Bounded work: settled frames look up and write nothing; an unresolved hash is retried with a
  growing delay (`late_hash`); 2001 entities are looked at a bounded share per frame, with at most a
  few dozen hash lookups and no `ents.GetAll` outside the sweep (`bounded`); without a revision names
  are re-read rarely and a changed binding is still seen (`nil_revision`); a revision change
  re-reads them (`revision`); a removed entity's names are dropped and no longer looked up, also
  while suppression is off (`prune`).
- A refused write waits 1 s, then 2 s, then 4 s before the next attempt (`retry`); missing APIs
  write nothing (`no_api`).

For a separate measurement use `luajit tools/tests/model_layers_harness.lua <source> profile default 65`.
The last argument is the percentage of brushes in 12,000 entities. The other entities repeat
113 models of eight materials each. The fixture adds one character, measures Lua heap growth
after collection at 800 frames, then times 10,000 frames and prints engine and tracker call
counts. All calls are stand-ins. The heap measurement excludes the cost of creating the entities.

No files, network or user settings are changed. Exit zero on success. Assertion failures are nonzero.

`helper`: a light helper of the RTX fixes, marked after its creation was told, is never looked at, by the sweeps neither.
The stand-in for the Entity metatable passes each call on to the entity's own function, so the counts stay per entity.
