"""ADR 0343: what the RTX package registers in a client realm cannot trip a server anti-cheat's command or convar
rules, and the two reload commands are gone. Nova Defender 1.12.0's shared signature table is read from
out/server-invisible/nova-defender when that public checkout is present; the always-on rule names the one signature
that matched (`x_reload`)."""
from pathlib import Path
import re
import unittest

from test_leftovers_lua import REPO

FIXES = REPO / "packages/fixes/garrysmod/garrysmod/addons"
# Our own code: the two convar rules below apply to it. The other parts keep their add-ons' own server settings
# (ADR 0343), and so do the two third-party add-ons shipped inside the fixes part.
OURS = [
    REPO / "companion/nativeloader/lua",
    REPO / "glass/addon",
    REPO / "fluid/addon",
    REPO / "vr/addon",
    REPO / "fs_accel/addon",
    FIXES / "remixbinary",
    FIXES / "rtx_water",
    FIXES / "gm_poolrooms_rtx",
]
SHIPPED = OURS + [
    REPO / "packages/model-hotloader/mmd_hotloader",
    REPO / "packages/character-motion-importer/mmd_vmd_npc",
    REPO / "packages/advanced-material-editor/!advanced_material_editor",
    REPO / "packages/advanced-bodygroup-tool/!advanced_bodygroup_tool",
    REPO / "packages/procedural-bodygroup-destruction/!gmod_bullet_break_simulator",
    REPO / "packages/blood-overhaul-rtx/nlblood",
    REPO / "packages/toolgun-screen/dynamic_toolgun_screen",
    REPO / "packages/remove-halo/Remove_halo",
]
THIRD_PARTY_ADDONS = {"GMod-Seamless-Portals-Remix", "niknaks"}
# Their own userinfo or replicated convars are kept (ADR 0343): the server-side add-on reads them. Only the rest of
# the package must stay free of server-visible convars.
THIRD_PARTY_ADDONS = {"GMod-Seamless-Portals-Remix", "niknaks"}
COMMAND = re.compile(r'concommand\.Add\(\s*["\']([^"\']+)["\']')
CLIENT_CONVAR = re.compile(
    r'CreateClientConVar\(\s*["\']([^"\']+)["\']\s*,\s*[^,]+,\s*(?:true|false)\s*,\s*(true|false)')
SERVER_CONVAR = re.compile(r'CreateConVar\(\s*["\']([^"\']+)["\']\s*,\s*[^,]+,\s*([^\n]+)')
# The only Nova Defender 1.12.0 signature a shipped name matched: `x_reload` was a suffix of poolrtx_reload and
# cfrtx_reload. Nova lower-cases a command name and searches it for each signature
# (lua/nova/modules/anticheat/anticheatpayload.lua, check_bad_concommands).
RISKY = ("x_reload",)


def lua_files(root):
    if not root.is_dir():
        return
    for path in sorted(root.rglob("*.lua")):
        if path.is_file():
            yield path


def shipped_files():
    for root in SHIPPED:
        for path in lua_files(root):
            if any(part in THIRD_PARTY_ADDONS for part in path.parts):
                continue
            yield path


def our_files():
    for root in OURS:
        for path in lua_files(root):
            if any(part in THIRD_PARTY_ADDONS for part in path.parts):
                continue
            yield path


def command_names():
    for path in shipped_files():
        # GMod's server-realm convention: sv_ files never load in a client realm, so a server anti-cheat's client
        # command scan cannot see their commands. Shared and client files are checked.
        if path.name.startswith("sv_"):
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        for match in COMMAND.finditer(text):
            yield match.group(1).lower(), path


def nova_signatures():
    table = REPO / "out/server-invisible/nova-defender/lua/autorun/nova_sh_init.lua"
    if not table.is_file():
        return None
    text = table.read_text(encoding="utf-8", errors="replace")
    start = text.index("NOVA_SHARED.ac_cc = {")
    end = text.index('"luaeditor"}', start) + len('"luaeditor"}')
    return re.findall(r'"([^"]*)"', text[start:end])


class ServerInvisibleTests(unittest.TestCase):
    def test_join_time_enhancement_settings_are_local_not_userinfo(self):
        hotloader = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
        for relative in ('settings.lua', 'props/library.lua'):
            text = (hotloader / relative).read_text(encoding='utf-8')
            for line in text.splitlines():
                if 'CreateClientConVar(' in line and not line.lstrip().startswith('--'):
                    self.assertNotRegex(line, r',\s*true\s*,\s*true\s*,', relative)

        backend = (REPO / 'packages/advanced-material-editor/!advanced_material_editor/lua/advmat/cl_23_backend.lua')
        self.assertRegex(backend.read_text(encoding='utf-8'),
                         r'CreateClientConVar\(\s*"advmat_backend"\s*,\s*"auto"\s*,\s*true\s*,\s*false')
        portal = (FIXES / 'GMod-Seamless-Portals-Remix/lua/entities/seamless_portal/cl_init.lua')
        self.assertRegex(portal.read_text(encoding='utf-8'),
                         r'CreateClientConVar\(\s*"seamless_portals_drawdistance"\s*,\s*"250"\s*,\s*true\s*,\s*false')

    def test_no_shipped_command_name_matches_the_nova_reload_signature(self):
        for name, path in command_names():
            for signature in RISKY:
                self.assertNotIn(signature, name,
                                 f"{name} in {path.relative_to(REPO).as_posix()} would be reported by Nova 1.12.0")

    def test_the_two_reload_commands_are_gone(self):
        names = {name for name, _ in command_names()}
        self.assertNotIn("poolrtx_reload", names)
        self.assertNotIn("cfrtx_reload", names)
        pool = REPO / "packages/fixes/garrysmod/garrysmod/addons/gm_poolrooms_rtx/lua/autorun/poolrooms_rtx.lua"
        text = pool.read_text(encoding="utf-8")
        self.assertNotIn('concommand.Add("poolrtx_reload"', text)
        self.assertIn('hook.Add("PopulateMenuBar"', text)  # the action is on the RTX Remix menu bar now

    def test_no_client_only_convar_of_ours_is_userinfo_or_replicated(self):
        # A client convar's fourth argument is the userinfo flag (FCVAR_USERINFO, sent to the server); a replicated
        # server convar is mirrored to clients. The companion, the glass, VR and load-accelerator add-ons and the
        # fixes' own remaster add-ons may not add either; the other add-ons the package ships keep their own server
        # settings (ADR 0343).
        for path in our_files():
            text = path.read_text(encoding="utf-8", errors="replace")
            for name, userdata in CLIENT_CONVAR.findall(text):
                self.assertEqual(userdata, "false",
                                 f"{name} in {path.relative_to(REPO).as_posix()} is a userinfo convar")
            for name, flags in SERVER_CONVAR.findall(text):
                self.assertNotIn("FCVAR_REPLICATED", flags,
                                 f"{name} in {path.relative_to(REPO).as_posix()} is replicated")
                self.assertNotIn("FCVAR_USERINFO", flags,
                                 f"{name} in {path.relative_to(REPO).as_posix()} is a userinfo convar")

    def test_no_shipped_command_matches_any_nova_signature_when_its_table_is_present(self):
        signatures = nova_signatures()
        if signatures is None:
            self.skipTest("out/server-invisible/nova-defender is not present")
        for name, path in command_names():
            for signature in signatures:
                # Nova's string.find is a Lua pattern; every signature is literal for a lower-case name without
                # punctuation, which is the only shape we ship. A hit would be a false positive.
                if signature and signature.lower() in name:
                    self.fail(f"{name} in {path.relative_to(REPO).as_posix()} matches Nova's {signature!r}")


if __name__ == "__main__":
    unittest.main()
