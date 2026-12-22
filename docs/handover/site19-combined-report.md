# Combined Site 19 Gamma Final package

> Status on landing (2026-12-21): the package of 2026-12-04, kept as a record. The Workshop item 3850506859 has had its
> textures in `.usdz` archives since 2026-12-05 ([usdz-textures-report.md](usdz-textures-report.md)) and has held a remake of
> the whole pack since 2026-12-08.

The original build documented below is archived under `out/site19-noclip/qa/original-package`. The current build at the existing download path includes the [exterior noclip optimization](site19-noclip-report.md).

2026-12-04, Codex. The two Site 19 content GMAs now have one local-install package at `out/site19-combined/site19-gamma-final-complete-rtx.gma`. Its package ID is `site19-complete-rtx`. The archive has 15 members and is 4,401,582,462 bytes. SHA-256 `ea36e7de4b977feb85e04de4d514d8b7753dd45313883a8d68adda0b774c490a`.

The original Lua add-on and USD layers retain their deployment paths. The model mod retains precedence for the 96 hashes shared with the map mod. Five standard Remix texture containers keep the 11,985 original textures and their complete mip chains under one native manifest. Verification reconstructed every input DDS from its original header and its packaged mip data and matched the original hashes. The current loader's local allowlist supports this packaging. The build is larger than 4 GiB and the texture containers are for local deployment.

The loader verified the archive CRCs, deployed all 14 payload files from the merged GMA with zero drift and removed them from the scratch install. In the isolated PoC, Remix mounted all five containers. The map layer loaded 1,335 material bindings in 0.258 s and the model layer loaded 2,517 in 0.441 s. The PoC mounted the 17 original Workshop dependencies. The floor and sidearm used their expected hashes together in Gamma Final. PAS was active and the Containment 914 smoke test recorded a 5.67 ms median at 1080p on the RTX 5090 with frame generation disabled. The session captured four frames and exited normally with zero Lua errors. Its temporary files were removed. `out/site19-combined/README.md` gives the local install instructions.
