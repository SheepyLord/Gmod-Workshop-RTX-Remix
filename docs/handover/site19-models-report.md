# Site 19 weapons and characters RTX

> Status on landing (2026-12-21): the package of 2026-12-04, kept as a record. The Workshop item 3850506859 has had its
> textures in `.usdz` archives since 2026-12-05 ([usdz-textures-report.md](usdz-textures-report.md)) and has held a remake of
> the whole pack since 2026-12-08.

2026-12-04, Codex. Separate local GMA from `main` at `163891f0`. The display name is Site 19 Weapons and Characters RTX and the package ID is `site19-models-rtx`. The inputs, tools, captures and receipts are under `out/site19-model-pbr`.

## Subscribed models and finishes

The local Steam subscription catalog listed 861 items and supplied 777 readable GMA records. The pass targets the RXSEND Site 19 family, including its weapon, model, Breach Character, Breach SCP and NPC archives. The original subscriptions provide the meshes, heads, animations and other game content used with the pack. Their IDs are listed in the local README. The map GMA and the model GMA can be used together.

The model inventory resolved 2,002 compiled model tables and 3,277 material names through actual mesh slots, bodygroups and skins. At least one replacement applies to 1,555 distinct model paths, including 1,257 weapon-model and attachment paths with 378 viewmodels, 131 playable bodies, 96 NPCs, 48 equipment paths and 23 headgear paths. The detailed mesh pass traced 775 atlas footprints and clipped 218 metallic masks to the sampled UVs. Compiled weapon geometry also located the steel slides on three shared dark sidearm sheets. Twenty-eight weapon camouflage sheets use the coated-hardware finish. Authored bump and specular data guide the response where the source supplies them, and 73 texture sets use locally inferred PBRify detail. Source facial shading, separate hand materials, and the optics' original overlays follow their native paths.

The GMA contains 2,372 source texture sets across 2,517 Remix hashes. Its 8,039 unique DDS assets include 2,340 normal maps, 2,307 roughness maps, 1,027 metallic masks, 22 optic transmittance maps, and 15 emissive masks. Prominent color and normal maps reach 2K and 1K. Mip chains support runtime streaming. The model-specific layer supplies the finish at the 96 hashes shared with the map pack when both are loaded.

## Archive and loader verification

The deliverable is `out/site19-model-pbr/site19-weapons-characters-rtx.gma` at 2,665,066,963 bytes. SHA-256 `d81ce6cd8f7acc09365f60351be9fc0ad8d2ae84227a4bf6f3bb68dd04e58fca`. All 8,042 GMA members passed their CRC checks, and `nlctl manifest` and the Workshop content-pack check passed. The loader's 1 MiB manifest cap required shortening the internal file paths and compacting the manifest to 1,048,123 bytes. Texture data is byte-identical to the full encoded build. `work/compact-assets.json` records the file mapping. The scratch loader deployed 8,041 payload files, verified zero drift and uninstalled the fixture.

The baseline PoC drew the actual supplied weapon view and world meshes, playable clothing and NPC gear. An exact VMT probe identified the alternate solid-color upload hash of the SCP-912 visor. Both of its known hashes are in the delivered archive. The tests mount installed Workshop items directly and use an isolated GMod build with frame generation off.

## In-game verification

The exact packaged GMA loaded all 2,517 material bindings and all 8,039 DDS references in the isolated PoC. The cold Remix mod import took 31.92 s. The session mounted the 15 subscribed source items listed in the README, drew six representative compiled models and matched all 26 distinct authored texture sets observed on them. The rifle view and world models tracked the same ten sets, the sidearm used its traced slide and polymer atlas, the playable outfits used their assembled heads and the SCP-912 visor used the live alias. Ten captures finished with zero Lua errors and a normal exit. `runtime-verification.json`, the before-and-after comparison, and the individual captures record the shot evidence. The temporary mod and its PoC session lock were removed.
