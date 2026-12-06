# 0345. Enhancement settings travel with actions

- Status: Accepted 2026-12-05 for the user's instruction to keep RTX and the enhancement packages active while
  reducing what unrelated servers learn about an RTX client.
- Supersedes [ADR 0343](0343-the-rtx-package-is-server-invisible.md)'s incomplete assessment of client userinfo:
  a named-key server probe found nine package-specific values at join, even without the server running these tools.
- Amends the Model Hotloader, Advanced Material Editor and Seamless Portals package inputs. No loader change.

## Context

The first dedicated-server audit used `Player:GetInfo()` without a key, so it did not measure userinfo. The
follow-up used named keys six seconds after join on `sv_allowcslua 0`: seven Model Hotloader preferences,
`advmat_backend` and `seamless_portals_drawdistance` reached an unrelated server. Their values were also visible
to its client-realm probe as `FCVAR_USERINFO`. The player-model choice `cl_playermodel` is a separate game setting.

The Hotloader's character library already sends collision, freeze and secondary settings in its spawn request;
static-prop library placement already sends its choices. The material editor already announces its RTX mode and
protocol with `AdvMat.RTX.Hello`. Portal draw distance is used for local drawing. Keeping these preferences in
userinfo at every join is unnecessary for those paths.

## Decision

1. The seven Hotloader preferences are saved **client-local** ConVars. Character spawn requests include NPC health
   along with their existing settings. Mesh Separator placement appends a versioned optional collision, gravity
   and surface tail to its existing net message. New servers read it; old servers ignore it. Old clients' userinfo
   still works with new servers, and a single-player or listen host reads its own client ConVars in-process when
   an action lacks explicit settings. The Static Prop tool's server click also reads that host's local collision,
   gravity and surface values; a remote tool still uses its server's tool protocol/defaults. A remote server
   without the Hotloader receives no Hotloader preference at
   join. A server with an older Hotloader may use defaults for an action that did not carry its preference.
2. `advmat_backend` becomes client-local. A cooperating server selects the RTX tool route only after a matching
   positive HELLO; HELLO zero, absence or a protocol mismatch selects the ordinary editor. The client still chooses
   `auto`, `vanilla` or `rtx` locally.
3. `seamless_portals_drawdistance` becomes client-local; it controls local portal drawing and needs no server
   value. Portal creation tool settings, which are deliberately server-backed when that tool is used, retain
   their own protocol.
4. The source and package index are updated together through `tools/inputs.py import`; each changed script has
   adjacent documentation. These changes do not mask files, hooks, globals, native modules or the picture from
   server-provided client Lua. No general API result is falsified for a probe.

## Consequences and verification

An unrelated dedicated server's named userinfo probe saw **nine** project-specific keys before and **zero**
after, with `sv_allowcslua 0`. Stock Nova Defender 1.12.0 still completed verification with zero detections;
both maps retained 63 verified scripts, no payload errors and 116/107 remaster lights. The remaining
`cl_playermodel` key is a normal game choice that can reveal a chosen imported model.

In single-player and on a listen host, a live server-side probe received the client's chosen collision flag,
freeze choice, NPC health and static-prop collision value while `Player:GetInfo` for those names was empty.
The material editor's matching HELLO selected its RTX tool route without `advmat_backend` userinfo. LuaJIT tests
cover the server fallback, legacy client compatibility, separator's optional tail, Static Prop tool host click,
NPC-health spawn request and HELLO mode. Full build and
test evidence, including limits, is in the [server-invisible report](../handover/server-invisible-report.md).
