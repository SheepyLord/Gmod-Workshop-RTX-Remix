#ifdef _WIN64

#include "culling_patches.h"
#include "patch_manager.h"
#include "culling_sites.h"
#include "engine_line.h"
#include "e_utils.h"
#include "vis_pas_policy.h"
#include "skybox_room_lua.h"
#include <cdll_int.h>
#include <cstring>
#include "tier1/convar.h"
#include <GarrysMod/FactoryLoader.hpp>
#include <GarrysMod/InterfacePointers.hpp>
#include <GarrysMod/Lua/Interface.h>
#include <GarrysMod/Lua/LuaShared.h>
#include <GarrysMod/Lua/LuaConVars.h>
#include "globalconvars.h"
#include "icvar.h"
#include <tier0/dbg.h>

// ===================================================================
//      CONVAR REGISTRATION (via ILuaConVars, like garrys-mod-rtx-remixed)
// ===================================================================

static GarrysMod::Lua::ILuaConVars* g_pLuaConVars = nullptr;

static ConVar* cv_frustumcull_engine = nullptr;
static ConVar* cv_brush_backfaces = nullptr;
static ConVar* cv_world_backfaces1 = nullptr;
static ConVar* cv_world_backfaces2 = nullptr;
static ConVar* cv_cullnode = nullptr;
static ConVar* cv_frustumcull_client = nullptr;
static ConVar* cv_forcenovis = nullptr;
static ConVar* cv_skip_world_draw = nullptr;
static ConVar* cv_vis_pas = nullptr;
static ConVar* cv_hide_skybox_room = nullptr;

static ConVar* CreatePatchConVar(const char* name, const char* defaultVal, const char* help) {
	ConVar* cv = nullptr;

	if (g_pLuaConVars) {
		cv = g_pLuaConVars->CreateConVar(name, defaultVal, help, FCVAR_ARCHIVE);
	}

	if (!cv) cv = GlobalConvars::FindOrRegisterFallback(name, defaultVal, help, FCVAR_ARCHIVE);

	if (cv) {
		Msg("[PatchManager] ConVar '%s' ready\n", name);
	} else {
		Warning("[PatchManager] Failed to create ConVar '%s'\n", name);
	}
	return cv;
}

static void RegisterPatchConVars() {
	static SourceSDK::FactoryLoader loader_lua_shared("lua_shared");
	g_pLuaConVars = loader_lua_shared.GetInterface<GarrysMod::Lua::ILuaConVars>(GMOD_LUACONVARS_INTERFACE);
	if (!g_pLuaConVars) {
		Warning("[PatchManager] Failed to get ILuaConVars interface (lua_shared)\n");
		// Continue anyway - patches will still work, just no ConVar toggling
	} else {
		Msg("[PatchManager] Got ILuaConVars interface\n");
	}

	cv_frustumcull_engine = CreatePatchConVar("rtx_patch_frustumcull_engine", "1", "Disable engine frustum culling");
	cv_brush_backfaces    = CreatePatchConVar("rtx_patch_brush_backfaces", "1", "Force render brush entity backfaces");
	cv_world_backfaces1   = CreatePatchConVar("rtx_patch_world_backfaces1", "1", "Force render world backfaces #1");
	cv_world_backfaces2   = CreatePatchConVar("rtx_patch_world_backfaces2", "1", "Force render world backfaces #2");
	cv_cullnode           = CreatePatchConVar("rtx_patch_cullnode", "1", "Disable R_CullNode BSP culling");
	cv_frustumcull_client = CreatePatchConVar("rtx_patch_frustumcull_client", "1", "Disable client frustum culling");
	cv_forcenovis         = CreatePatchConVar("rtx_patch_forcenovis", "1", "Force r_novis (disable PVS culling)");
	cv_skip_world_draw    = CreatePatchConVar("rtx_patch_skip_world_draw", "0", "Skip engine world surface drawing (Shader_DrawChains) so overlays/decals still render");
	cv_vis_pas            = CreatePatchConVar("rtx_patch_vis_pas", "0", "Widen the engine's PVS to the PAS (everything visible from anything visible) for the loaded map");
	cv_hide_skybox_room   = CreatePatchConVar("rtx_patch_hide_skybox_room", "1", "Leave the room of the map's 3D skybox out of the whole-map drawing (it stands over some maps and keeps the sun off them)");

	Msg("[PatchManager] ConVar registration complete\n");
}

// ===================================================================
//      PATCH DEFINITIONS
// ===================================================================

static void RegisterCullingPatches() {
	auto& pm = PatchManager::Instance();

	if constexpr (EngineLine::IsClassic)
		pm.RegisterTable(CullingSites::Classic);
	else
		pm.RegisterTable(CullingSites::X);
	pm.RegisterTable(CullingSites::Shared);
	pm.ResolveAll();
}

// ===================================================================
//      VIS WIDENING (rtx_patch_vis_pas)
// ===================================================================
// Path tracing needs more of a map than the camera can see: the room next door bounces light
// into this one, shades it and shows in its reflections. With the engine's PVS on, only the
// clusters visible from the camera's cluster are drawn (and the server sends only their
// entities), which on a maze of small rooms leaves the room next door out of the scene. vvis
// stores a second row per cluster beside the PVS, the PAS: everything visible from any cluster
// in the PVS. CM_Vis decompresses cluster c's row from dvis->bitofs[c][type] of the engine's
// copy of the vis lump, so pointing each cluster's PVS offset at its PAS row makes every PVS
// lookup of the loaded map (the client's world and entity culling, the server's choice of
// entities to send, PVS tests) return the PAS. The offsets are put back when the convar is
// cleared; a map change loads a fresh table.

struct dvis_t {
	int numclusters;
};

static int* g_pNumVisibility = nullptr;   // CCollisionBSPData::numvisibility
static dvis_t** g_ppMapVis = nullptr;     // CCollisionBSPData::map_vis
static IVEngineClient* g_visEngineClient = nullptr;
static VisPAS::State g_visSaved;

static bool ReadVisMemory(const void* from, void* to, size_t bytes) {
	SIZE_T copied = 0;
	return ReadProcessMemory(GetCurrentProcess(), from, to, bytes, &copied) && copied == bytes;
}

static bool VisRangeInModule(const DynLibInfo& module, const void* address, size_t bytes) {
	const uintptr_t begin = reinterpret_cast<uintptr_t>(module.baseAddress);
	const uintptr_t at = reinterpret_cast<uintptr_t>(address);
	return begin && at >= begin && at - begin < module.memorySize &&
		bytes <= module.memorySize - (at - begin);
}

static bool VisMemoryRange(const void* address, size_t bytes, bool writable) {
	uintptr_t at = reinterpret_cast<uintptr_t>(address);
	if (!at || at > UINTPTR_MAX - bytes) return false;
	const uintptr_t end = at + bytes;
	while (at < end) {
		MEMORY_BASIC_INFORMATION info = {};
		if (!VirtualQuery(reinterpret_cast<void*>(at), &info, sizeof(info)) ||
			info.State != MEM_COMMIT || (info.Protect & (PAGE_GUARD | PAGE_NOACCESS))) return false;
		const DWORD access = info.Protect & 0xff;
		const bool canWrite = access == PAGE_READWRITE || access == PAGE_WRITECOPY ||
			access == PAGE_EXECUTE_READWRITE || access == PAGE_EXECUTE_WRITECOPY;
		if (!canWrite && (writable || (access != PAGE_READONLY && access != PAGE_EXECUTE_READ))) return false;
		const uintptr_t base = reinterpret_cast<uintptr_t>(info.BaseAddress);
		if (base > UINTPTR_MAX - info.RegionSize || base + info.RegionSize <= at) return false;
		at = base + info.RegionSize;
	}
	return true;
}

static void ResolveVisData() {
	// CM_Vis, before it decompresses a row:
	//   cmp dword ptr [numvisibility], 0 / je / mov r9, [map_vis] / test r9, r9 / je /
	//   movsxd rcx, r8d / lea r15d, [rdx+7] / sar r15d, 3 / mov rdi, rbp /
	//   lea rcx, [rax+rcx*2] / movsxd rsi, dword ptr [r9+rcx*4+4]
	static const char sig[] =
		"83 3D ? ? ? ? 00 0F 84 ? ? ? ? 4C 8B 0D ? ? ? ? 4D 85 C9 0F 84 ? ? ? ? "
		"49 63 C8 44 8D 7A 07 41 C1 FF 03 48 8B FD 48 8D 0C 48 49 63 74 89 04";
	HMODULE engine = GetModuleHandleA("engine.dll");
	uint8_t* at = engine ? static_cast<uint8_t*>(ScanSign(engine, sig, sizeof(sig) - 1)) : nullptr;
	DynLibInfo module = {};
	MEMORY_BASIC_INFORMATION code = {};
	if (!at || !GetLibraryInfo(engine, module) || !VisRangeInModule(module, at, 52) ||
		ScanSign(engine, sig, sizeof(sig) - 1, at + 1) ||
		!VirtualQuery(at, &code, sizeof(code)) || code.State != MEM_COMMIT ||
		(code.Protect & (PAGE_GUARD | PAGE_NOACCESS)) ||
		!(code.Protect & (PAGE_EXECUTE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY))) {
		Warning("[PatchManager] rtx_patch_vis_pas: no unique executable CM_Vis, the PVS cannot be widened\n");
		return;
	}
	int32_t numDisplacement = 0, tableDisplacement = 0;
	if (!ReadVisMemory(at + 2, &numDisplacement, sizeof(numDisplacement)) ||
		!ReadVisMemory(at + 16, &tableDisplacement, sizeof(tableDisplacement))) return;
	auto* num = reinterpret_cast<int*>(reinterpret_cast<uintptr_t>(at) + 7 + numDisplacement);
	auto* table = reinterpret_cast<dvis_t**>(reinterpret_cast<uintptr_t>(at) + 20 + tableDisplacement);
	if (!VisRangeInModule(module, num, sizeof(*num)) ||
		!VisRangeInModule(module, table, sizeof(*table))) {
		Warning("[PatchManager] rtx_patch_vis_pas: CM_Vis data outside engine.dll, disabled\n");
		return;
	}
	static SourceSDK::FactoryLoader engineLoader("engine");
	g_visEngineClient = engineLoader.GetInterface<IVEngineClient>(VENGINE_CLIENT_INTERFACE_VERSION);
	if (!g_visEngineClient) return;
	g_pNumVisibility = num;
	g_ppMapVis = table;
	Msg("[PatchManager] rtx_patch_vis_pas: vis table pointer at %p\n", g_ppMapVis);
}

static void SyncVisPAS(bool closing = false) {
	const bool want = !closing && cv_vis_pas && cv_vis_pas->GetBool();
	if (!want && !g_visSaved.Active()) return; // default-off: no table reads or writes
	int bytes = 0;
	dvis_t* v = nullptr;
	dvis_t header = {};
	if (!g_ppMapVis || !g_pNumVisibility || !g_visEngineClient ||
		!ReadVisMemory(g_pNumVisibility, &bytes, sizeof(bytes)) || bytes < 4 || bytes > VisPAS::MaxVisibilityBytes ||
		!ReadVisMemory(g_ppMapVis, &v, sizeof(v)) || !v ||
		(reinterpret_cast<uintptr_t>(v) % alignof(int)) != 0 ||
		!ReadVisMemory(v, &header, sizeof(header)) || header.numclusters <= 0 ||
		header.numclusters > VisPAS::MaxClusters || bytes < 4 + header.numclusters * 8 ||
		!VisMemoryRange(v, static_cast<size_t>(bytes), false) ||
		!VisMemoryRange(v, 4 + static_cast<size_t>(header.numclusters) * 8, true)) {
		g_visSaved.Forget();
		return;
	}
	const char* map = g_visEngineClient->GetLevelName();
	auto* offsets = reinterpret_cast<int*>(reinterpret_cast<uint8_t*>(v) + 4);
	const auto result = g_visSaved.Sync(v, map ? map : "", bytes, header.numclusters, offsets, want);
	if (result == VisPAS::Result::Widened) {
		Msg("[PatchManager] rtx_patch_vis_pas: the PVS of %d clusters is their PAS\n", header.numclusters);
	} else if (result == VisPAS::Result::Restored) {
		Msg("[PatchManager] rtx_patch_vis_pas: the PVS of %d clusters is restored\n", header.numclusters);
	} else if (result == VisPAS::Result::OwnershipLost) {
		Warning("[PatchManager] rtx_patch_vis_pas: visibility table changed externally; saved offsets discarded\n");
	}
}

// ===================================================================
//      THE 3D SKYBOX'S ROOM (rtx_patch_hide_skybox_room)
// ===================================================================
// The whole-map drawing takes the room of the map's 3D skybox with it: skybox_room.h says why that room must not reach
// the path tracer, and which area it is. While a room is left out, R_DrawLeaf is detoured. It runs on the main thread,
// where the engine builds a view's list of the world, and only maps with such a room have the detour.

static SkyboxRoom::Areas g_skyboxRooms;           // of the loaded map
static const uint8_t* g_renderAreaBits = nullptr; // the engine's, per view
static void* g_drawLeaf = nullptr;

Define_method_Hook(void, R_DrawLeaf, void*, const uint8_t* leaf)
{
	int16_t area;
	memcpy(&area, leaf + SkyboxRoom::kAreaOffset, sizeof(area));
	if (!SkyboxRoom::LeftOut(area, g_skyboxRooms, g_renderAreaBits)) R_DrawLeaf_trampoline()(_this, leaf);
}

// Before the patches are applied: R_CullNode's signature starts with the bytes rtx_patch_cullnode replaces.
static void ResolveSkyboxRoom() {
	constexpr auto CullNodeAreas = EngineLine::Select(SkyboxRoom::CullNodeAreasX, SkyboxRoom::CullNodeAreasClassic);
	constexpr auto DrawLeaf = EngineLine::Select(SkyboxRoom::DrawLeafX, SkyboxRoom::DrawLeafClassic);
	auto engine = GetModuleHandle("engine.dll");
	auto cullNode = ScanFunctionEntry(engine, CullNodeAreas, "R_CullNode");
	auto drawLeaf = ScanFunctionEntry(engine, DrawLeaf, "R_DrawLeaf");
	DynLibInfo module = {};
	const uint8_t* bits = nullptr;
	if (cullNode && drawLeaf && GetLibraryInfo(engine, module))
		bits = SkyboxRoom::AreaBits(static_cast<const uint8_t*>(cullNode), EngineLine::Select(SkyboxRoom::kAreaBitsX, SkyboxRoom::kAreaBitsClassic));
	if (!bits || !VisRangeInModule(module, bits, SkyboxRoom::kMaxAreas / 8) ||
		!VisMemoryRange(bits, SkyboxRoom::kMaxAreas / 8, true)) {
		Warning("[PatchManager] rtx_patch_hide_skybox_room: R_DrawLeaf or the engine's areas not found, the 3D skybox's room stays in\n");
		return;
	}
	g_drawLeaf = drawLeaf;
	g_renderAreaBits = bits;
}

static void SyncSkyboxRoom(bool closing = false) {
	const bool want = !closing && g_drawLeaf && g_skyboxRooms.any() &&
		(!cv_hide_skybox_room || cv_hide_skybox_room->GetBool());
	if (want == R_DrawLeaf_hook.IsValid()) return;
	if (!want) {
		R_DrawLeaf_hook.Destroy();
		Msg("[PatchManager] Restored patch: rtx_patch_hide_skybox_room\n");
	} else if (R_DrawLeaf_hook.Create(Detouring::Hook::Target(g_drawLeaf), reinterpret_cast<void*>(R_DrawLeaf_detour)) &&
			R_DrawLeaf_hook.Enable()) {
		Msg("[PatchManager] Applied patch: rtx_patch_hide_skybox_room\n");
	} else {
		R_DrawLeaf_hook.Destroy();
		g_drawLeaf = nullptr; // once is enough
		Warning("[PatchManager] rtx_patch_hide_skybox_room: R_DrawLeaf could not be detoured, the 3D skybox's room stays in\n");
	}
}

void ShutdownCullingPatches() {
	SyncSkyboxRoom(true);
	g_skyboxRooms.reset();
	g_drawLeaf = nullptr;
	g_renderAreaBits = nullptr;
	SyncVisPAS(true);
	g_visSaved.Forget();
	g_pNumVisibility = nullptr;
	g_ppMapVis = nullptr;
	g_visEngineClient = nullptr;
}

// ===================================================================
//      APPLY INITIAL PATCHES
// ===================================================================

static void ApplyInitialPatches() {
	auto& pm = PatchManager::Instance();

	// Apply patches based on ConVar values (default to enabled if ConVar failed to create)
	if (!cv_frustumcull_engine || cv_frustumcull_engine->GetBool()) pm.ApplyPatch("rtx_patch_frustumcull_engine");
	if (!cv_brush_backfaces || cv_brush_backfaces->GetBool()) pm.ApplyPatch("rtx_patch_brush_backfaces");
	if (!cv_world_backfaces1 || cv_world_backfaces1->GetBool()) pm.ApplyPatch("rtx_patch_world_backfaces1");
	if (!cv_world_backfaces2 || cv_world_backfaces2->GetBool()) pm.ApplyPatch("rtx_patch_world_backfaces2");
	if (!cv_cullnode || cv_cullnode->GetBool()) pm.ApplyPatch("rtx_patch_cullnode");
	if (!cv_frustumcull_client || cv_frustumcull_client->GetBool()) pm.ApplyPatch("rtx_patch_frustumcull_client");
	if (!cv_forcenovis || cv_forcenovis->GetBool()) pm.ApplyPatch("rtx_patch_forcenovis");
	if (cv_skip_world_draw && cv_skip_world_draw->GetBool()) pm.ApplyPatch("rtx_patch_skip_world_draw");
}

// ===================================================================
//      SYNC PATCHES TO CONVAR VALUES (runtime toggling)
// ===================================================================

static void SyncPatch(const char* name, ConVar* cv) {
	auto& pm = PatchManager::Instance();
	if (!cv) return; // No ConVar, leave patch as-is

	bool wantEnabled = cv->GetBool();
	bool isApplied = pm.IsApplied(name);

	if (wantEnabled && !isApplied) {
		pm.ApplyPatch(name);
	} else if (!wantEnabled && isApplied) {
		pm.RestorePatch(name);
	}
}

void SyncCullingPatches() {
	SyncPatch("rtx_patch_frustumcull_engine", cv_frustumcull_engine);
	SyncPatch("rtx_patch_brush_backfaces", cv_brush_backfaces);
	SyncPatch("rtx_patch_world_backfaces1", cv_world_backfaces1);
	SyncPatch("rtx_patch_world_backfaces2", cv_world_backfaces2);
	SyncPatch("rtx_patch_cullnode", cv_cullnode);
	SyncPatch("rtx_patch_frustumcull_client", cv_frustumcull_client);
	SyncPatch("rtx_patch_forcenovis", cv_forcenovis);
	SyncPatch("rtx_patch_skip_world_draw", cv_skip_world_draw);
	SyncVisPAS();
	SyncSkyboxRoom();
}

// ===================================================================
//      LUA-CALLABLE FUNCTIONS
// ===================================================================

LUA_FUNCTION_STATIC(RTX_SyncPatches) {
	SyncCullingPatches();
	return 0;
}

LUA_FUNCTION_STATIC(RTX_FindSkyboxRoom) {
	return SkyboxRoom::FindFromLua(LUA, [](const SkyboxRoom::Areas& areas) {
		g_skyboxRooms = areas;
		SyncCullingPatches(); // before the next frame: Remix keeps what it has once seen while that is out of view
	});
}

void RegisterCullingPatchLuaFunctions(GarrysMod::Lua::ILuaBase* LUA) {
	LUA->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);
		LUA->PushCFunction(RTX_SyncPatches);
		LUA->SetField(-2, "RTX_SyncPatches");
		LUA->PushCFunction(RTX_FindSkyboxRoom);
		LUA->SetField(-2, "RTX_FindSkyboxRoom");
	LUA->Pop();
}

// ===================================================================
//      PUBLIC ENTRY POINT
// ===================================================================

void InitCullingPatches() {
	RegisterPatchConVars();
	RegisterCullingPatches();
	ResolveSkyboxRoom();
	ApplyInitialPatches();
	ResolveVisData();
	SyncVisPAS();
}

#endif // _WIN64
