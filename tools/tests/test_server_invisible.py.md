# test_server_invisible.py

The join-time setting check covers the Model Hotloader's client spawn/prop defaults, the Advanced Material
Editor's backend choice and Seamless Portals' draw distance. It requires these package-owned settings to be
client-local, with no `FCVAR_USERINFO` argument. The package-input verifier separately checks that the indexed
Lua matches these sources; the dedicated `sv_allowcslua 0` probe measures what the server actually receives.

Unit tests for [ADR 0343](../../docs/decisions/0343-the-rtx-package-is-server-invisible.md): the command names and
convars the RTX package registers in a client realm cannot trip a server anti-cheat that scans them, and the two
reload commands that Nova Defender 1.12.0 reported are gone.

- Every `concommand.Add` name in the shipped runtime code (companion, fixes add-ons, glass, VR, load accelerator,
  Model Hotloader, MMD player, Advanced Material Editor, Advanced Bodygroup Tool, Bullet Break Simulator, Blood
  Overhaul, Toolgun Screen, Remove Halo) is checked against `x_reload`, the one Nova 1.12.0 signature that matched
  `poolrtx_reload` and `cfrtx_reload`. `sv_` files are skipped: GMod loads them only in a server realm, which Nova's
  client command scan does not see.
- When the public Nova checkout is present at `out/server-invisible/nova-defender`, every name is also checked against
  the full 255-entry table of `NOVA_SHARED.ac_cc` (the test skips that case without it).
- `poolrtx_reload` and `cfrtx_reload` are absent, and the Poolrooms remaster registers its reload on the spawn menu's
  RTX Remix bar instead.
- `CreateClientConVar` never passes the userinfo flag in the companion, the glass, fire and smoke, VR and load-accelerator add-ons and
  the fixes' own remaster add-ons, and `CreateConVar` never uses `FCVAR_REPLICATED` or `FCVAR_USERINFO` there. The
  other add-ons the package ships keep their own server settings (ADR 0343).

Usage: `python -m unittest test_server_invisible` from `tools/tests` (part of `tools\test.ps1`). No game, network or
on-disk data. Exit code 0 when every test passes; the full-table case is skipped when its checkout is absent.
