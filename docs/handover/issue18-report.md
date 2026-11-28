# Issue 18 · Reviewed draw guard

Round 4 on `issue18-fix`, reviewing `96ad5024`. This package fixes the binding scope regression and skips r55’s reversed CPU ground. The sky ownership and capability rules remain in effect. [ADR 0279](../decisions/0279-omit-unsupported-draws-and-protect-the-rtx-sky.md) · [Original investigation](issue18-dynsnow-plan.md)

## Review changes

| Finding | Result |
| --- | --- |
| Unrelated draws disappeared | The mesh material, textured surface material, studio overrides and brush override have separate consumers. Wireframes and lines bind their own utility materials. Emitters, particles, panels, HUD, flashlight rendering, complete secondary views and untextured surface draws have only the general sky omission. An unsafe world override is declined at the setter so the rest of the scene can render. [Native evidence](../RESEARCH.md#issue-18-review-evidence) |
| A refusal crossed callbacks | A protected callback’s outstanding refusals expire on success and error. Each nested callback has its own scope. Untouched outer slots resume, and a real inner rebind supersedes the old slot. The frame backstop remains for draws outside protected callbacks. |
| Another caller’s refusal affected the package | Only the exceptional path looks up the draw caller. A bundled caller can draw, including through stock `render.Model`’s entity forwarding. Unknown timing metadata cannot grant a bundled exemption. |
| Existing bind messages disappeared | Refused setter call sites again emit their original `[nativeloader] RTX guard:` line. The separate bounded compatibility notice names the add-on, reports why its draw was omitted, and is available in the client lag report. |
| CPU fallback darkened the lawn | The sole procedural exception matches r55, `lua/dynsnow/cl_snowmesh.lua`, the `dsnow10_fallback_mat` binding and the retained-mesh draw. The material can still be used by other sources. The notice explains the down-facing layer and its blocking of light. No steering to CPU mode. |

## Diagnosis and field evidence

Runs 09 and 13v found clean ground with the layer off, but the CPU flakes were visible only without RTX. Run 10 showed the ordinary map ground in primary-hit views underneath r55’s black final image. Disabling the depth helper had no effect. Vanilla draw on/off changed 2.6% of pixels, including edges, particles and distant roofs. Claude’s **12c** isolated the mechanism with a single 480 × 480 sheet, 16 units above the lawn. Its downward front face blocked incoming light while the primary hits stayed on the grass. Removing the sheet restored the lawn. A general rule about white textures or normals would misclassify legitimate meshes.

**The original 12b stopped in its own Lua hook before submission.** The early return used the second sky flag, which is true even in the main view on this setup. The rerun recorded `depth=false, sky=true, sky3d=false`. With depth and the third flag excluded, all six upward-facing quads appeared, including the white material both with and without explicit normals. Only the no-cull quad appeared in the reverse row. `SM.SetupView` calculates culling numbers, the runtime rejects zero primitives, and the fixes’ category manager examines materials and hashes. None caused those missing draws. The zero hash lookups were unresolved. The corrected draw controls and the sheet provide the attribution. [Call sites and console evidence](../RESEARCH.md#issue-18-review-evidence)

On the **previous** QA archive, run 14 counted 31 2D sky callbacks with black samples and zero 3D sky callbacks under the RTX sky. Run 15 counted 31 of each under the map sky, with bright samples. The world controls were bright and refused columns black. Run 16 showed the courtyard at noon with GPU mode active. These earlier runs are separate from round 4 archive validation.

## Archive and tests

The new archive is `out/iss18/issue18-round4/gmod-rtx-remix-0.0.0-dev.20261128205851_i18r4.8fdf1330.gma` in the main checkout, 3,497,083,197 bytes. SHA-256 is `2bbf323132c0416293e80d4bb5da83b0270b634970056527f9f0480e04472881`. Release `nlctl manifest` and `nlctl verify` accepted it (2,281 entries, matching CRC trailer, zero trailing bytes). The archived guard, sky controller and lag-report Lua match the worktree byte for byte. The original archive in `out/iss18/issue18-fix/` still hashes to `376c8ae2a140cf22d7c98dcdec00ac00edf442f37e1eff8617fb050d0afefd64`.

The focused guard/add-on suite passed 63 tests, including consuming bindings, native model/brush controls, caller trust, callback expiry, errors, DLib/ULib, legacy diagnostics and exception negatives. Sky-controller (66), ARC9 (34), DX-level (8) and lag-report (1) suites also passed.

`tools/test.ps1 -Config Release -SkipNative` exited 0. Repository conventions passed. The three Python groups ran 29, 26 and 2,294 tests, with 16 skips in the last group. The pinned fixes-tree replay needs `NL_FIXES_CLONE` or a suitable local clone. The gate log is `out/iss18/round4-gate.log`.

| Ordinary draw | JIT paired overhead | Interpreter paired overhead |
| --- | ---: | ---: |
| `IMesh:Draw` | −0.021 ns | +7.876 ns |
| `Entity:DrawModel` | −0.001 ns | +8.334 ns |

The JIT differences are within measurement noise. Each number is the median of three fresh processes, each with 11 alternating pairs of 500,000 calls. Vertex emitters remain native. The normal model path does no model-type lookup, including when only a render material was refused. [Fixture](../../tools/tests/render_guard_draws.lua.md)

## In the PoC (Claude, 2026-11-28)

`gm_construct`, 1280 × 720, noon with time not passing, guard 1, the RTX sky unless a row says otherwise. dynSnow r55
was a loose add-on with its settings written into the PoC's `client.vdf` before each launch. The evidence is in the
main checkout's `out/iss18/`: `poc-fix` (first archive), `poc-round4` (round 4 archive), and `poc/summary.md`.

| Run | Archive | Result |
| --- | --- | --- |
| 14 · draw probe, RTX sky | first and round 4 | The engine ran `PostDraw2DSkyBox` 31 times, with all of its surface, immediate and retained draws omitted. `PreDrawSkyBox` and `PostDrawSkyBox` did not run (`r_3dsky 0`). World control 255, refused column 0. |
| 15 · draw probe, the map's own sky | first | `shown=own`, `r_3dsky 1`. All three sky callbacks ran 31 times and drew (254-255). Refused column 0. |
| 16 · dynSnow at its defaults (sky, fog, shaders, draw 1) | first | No blue frame, white coat or black patches: the courtyard with dynSnow's haze. The published package showed a flat blue frame here (run 01). **But the weapon was gone**: the first archive's merged refusal had also omitted later model draws. The sky notice named the load accelerator, whose timing wrapper held dynSnow's callback. |
| 19 · dynSnow CPU mode (`dynsnow_shaders 0`), draw 1 | round 4 | The ground stays lit with the draw on, off and on again (10A, 10C, 10D). The albedo view shows the map's ground. One notice explains the face-down layer. The published package's ground was black (runs 07 and 10). |
| 20 · dynSnow at its defaults | round 4 | Clean courtyard, gravity gun, toolgun with its screen, a third-party `DModelPanel` (Kleiner) and physgun all drawn. The original `RTX guard: render.SetMaterial` lines name the six refused binds, and the two notices credit dynSnow's `cl_atmosphere.lua` and `cl_snowfall.lua`. |

Not checked in the game: DLib and ULib sessions, whose Workshop copies are no longer on this machine (the harness covers
both); a map add-on's own sky (15b, which a Remix API sky handles without these callbacks); a mirror or ARC9 scope; and
the user's own game.

## State

Merged as `cf494b95` and uploaded to item 3829070317 as `0.0.0-dev.20261128213619+627cf7f5` (content digest
`2c0495d8936e4961`), its change note the CHANGELOG entry. Not yet tried in the user's own game. A reply on GitHub
issue 18 waits for the user's word.
