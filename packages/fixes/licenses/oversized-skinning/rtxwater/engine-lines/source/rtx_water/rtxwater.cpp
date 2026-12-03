// RTX Water native core (gmcl_rtxwater_win64.dll).
//
// Builds the water surface and its ripples in C++ and hands them straight to RTX
// Remix through its C API, so the water costs no per-frame Lua or D3D9 work:
// * Calm water: one flat mesh per 1024-unit block, each behind a persistent Remix
//   instance. Nothing is submitted per frame.
// * Waves: a simulated height field (wavesim.cpp: dispersive like real water, pushed by
//   the actual shapes of the bodies in it). The tiles that carry visible waves are
//   tessellated (indexed, shared vertices) on a worker thread, at the caller's update
//   rate, into one mesh behind one persistent instance; blocks that contain them swap to
//   a mesh without those tiles. Update only hands the worker the view, so the game thread
//   pays microseconds however busy the water is.
// * The water material is a Remix API translucent material, so colour, clarity and
//   refraction change at run time without a mesh rebuild (meshes refer to it by
//   handle).
//
// Geometry conventions match lua/rtx_water/cl_surface.lua: polygons are flat
// {x1, y1, x2, y2, ...} arrays, counter-clockwise seen from above; triangles are
// emitted clockwise (Remix API meshes treat clockwise as the front), so the surface
// faces up and rays enter the water volume through it.
//
// Threading: GMod renders on its own thread (mat_queue_mode -2) while Lua runs on the
// main thread. Remix API calls that emit device commands straight away
// (DestroyMesh, CreateMaterial, DestroyMaterial) take no device lock, so calling them
// from Lua races the render thread's D3D9 calls and corrupts Remix's command stream.
// Here they run on the render thread through the material system's call queue (the
// main thread only touches D3D9 itself under IMaterialSystem::Lock, which first waits
// for the render thread to go idle). Meshes are made with CreateMeshBatched and shown
// with persistent instances; both are only queued, and Remix applies them at Present
// under its device lock.
//
// Lua interface: global table RTXWaterNative (see lua/rtx_water/cl_native.lua).

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>

#include <GarrysMod/Lua/Interface.h>
#include <remix/remix_c.h>

#include "../game_root.h"
#include "../live_vtable.h"
#include "engine_open.h"
#include "water_queue.h"
#include "queue_arena.h"
#include "surface_limits.h"
#include "matrix_input.h"
#include "wavesim.h"
#include "lua_input.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

using namespace GarrysMod::Lua;

namespace {

// ---------------------------------------------------------------- constants

constexpr float kTile = 64.0f;       // must match cl_surface.lua and wavesim.h
constexpr int kBlock = 16;           // tiles per block side
constexpr float kAmpMin = 0.02f;     // wave height below which a simulated tile is drawn flat
constexpr int kMaxImpulses = 256;    // queued between two updates at most
constexpr uint64_t kHashBase = 0x5277617465720000ull;  // "Rwater\0\0"
// Frames before a replaced mesh is destroyed. The instance switch away from it is
// applied at the render thread's next Present, which comes before the render thread
// runs anything queued in a later frame.
constexpr int kGraveDelay = 3;

// ---------------------------------------------------------------- Remix API

remixapi_Interface g_api {};
bool g_apiOk = false;
PFN_remixapi_CreatePersistentInstance g_createInst = nullptr;
PFN_remixapi_UpdatePersistentInstance g_updateInst = nullptr;
PFN_remixapi_DestroyPersistentInstance g_destroyInst = nullptr;
std::string g_initError;

std::atomic<uint64_t> g_hashCounter { 1 };
uint64_t nextHash() { return kHashBase + g_hashCounter++; }

bool initApi() {
	if (g_apiOk) return true;
	HMODULE d3d9 = GetModuleHandleW(L"d3d9.dll");
	if (!d3d9) { g_initError = "d3d9.dll (RTX Remix) is not loaded"; return false; }
	auto init = reinterpret_cast<PFN_remixapi_InitializeLibrary>(GetProcAddress(d3d9, "remixapi_InitializeLibrary"));
	g_createInst = reinterpret_cast<PFN_remixapi_CreatePersistentInstance>(GetProcAddress(d3d9, "remixapi_CreatePersistentInstance"));
	g_updateInst = reinterpret_cast<PFN_remixapi_UpdatePersistentInstance>(GetProcAddress(d3d9, "remixapi_UpdatePersistentInstance"));
	g_destroyInst = reinterpret_cast<PFN_remixapi_DestroyPersistentInstance>(GetProcAddress(d3d9, "remixapi_DestroyPersistentInstance"));
	if (!init || !g_createInst || !g_updateInst || !g_destroyInst) {
		g_initError = "this RTX Remix runtime lacks the API functions RTX Water needs (persistent instances)";
		return false;
	}
	remixapi_InitializeLibraryInfo info {};
	info.sType = REMIXAPI_STRUCT_TYPE_INITIALIZE_LIBRARY_INFO;
	info.version = REMIXAPI_VERSION_MAKE(REMIXAPI_VERSION_MAJOR, REMIXAPI_VERSION_MINOR, REMIXAPI_VERSION_PATCH);
	remixapi_ErrorCode r = init(&info, &g_api);
	if (r != REMIXAPI_ERROR_CODE_SUCCESS || !g_api.CreateMeshBatched || !g_api.DestroyMesh ||
	    !g_api.CreateMaterial || !g_api.DestroyMaterial) {
		g_initError = "remixapi_InitializeLibrary failed (" + std::to_string(static_cast<int>(r)) + ")";
		return false;
	}
	g_apiOk = true;
	return true;
}

// ---------------------------------------------------------------- render thread

// GMod's material system has no ICallQueue object behind IMatRenderContext::GetCallQueue:
// in queued mode it returns the queued context's own CMatCallQueue, which client.dll fills
// with inlined code. This does the same, appending { next, functor } elements taken from
// the queue's inline memory stack. The render thread calls each element's functor through
// vtable slot 3 and never touches it again (it then resets the queue's memory), so a job
// deletes itself once it has run. That layout is checked against materialsystem.dll's code
// before first use; if it does not match, the native core stays off.
ILuaBase* g_owner = nullptr;
void* g_materials = nullptr;
using GetContext = void* (*)(void*);
GetContext g_getContext = nullptr;
struct PendingJob {
	std::function<void()> run;
	uint64_t material = 0;
	bool firstMaterial = false;
};
std::vector<PendingJob> g_jobs;  // waiting for the next flush
// Stats: jobs queued and run, and the thread the last one ran on (vs Lua's).
std::atomic<int> g_jobsQueued { 0 }, g_jobsRun { 0 };
std::atomic<DWORD> g_jobThread { 0 };
DWORD g_luaThread = 0;

// Laid out like tier1's CFunctor: IRefCounted (AddRef, Release), virtual destructor,
// operator(), user id. Only operator() is called.
class RenderJob {
public:
	explicit RenderJob(std::vector<PendingJob>&& fns) : fns_(std::move(fns)) {}
	virtual int AddRef() { return 1; }
	virtual int Release() { return 1; }
	virtual ~RenderJob() = default;
	virtual void operator()() {
		for (auto& job : fns_) job.run();
		g_jobThread = GetCurrentThreadId();
		++g_jobsRun;
		delete this;
	}
	unsigned userId = 0;

private:
	std::vector<PendingJob> fns_;
};

template<size_t N>
bool matches(const uint8_t* bytes, const int (&pattern)[N]) {
	for (size_t i = 0; i < N; ++i)
		if (pattern[i] >= 0 && bytes[i] != pattern[i]) return false;
	return true;
}

template<size_t N>
bool codeAt(HMODULE module, const void* address, const int (&pattern)[N]) {
	MEMORY_BASIC_INFORMATION page{};
	if (!LiveVTable::ExecutableTarget(address, page) || page.AllocationBase != module || page.Type != MEM_IMAGE)
		return false;
	uint8_t bytes[N];
	SIZE_T read = 0;
	return ReadProcessMemory(GetCurrentProcess(), address, bytes, N, &read) && read == N && matches(bytes, pattern);
}

// Follow a witnessed call or tail jump from this queued context's own vtable.
template<size_t N, size_t M>
bool linkedCode(HMODULE module, const void* method, int site, const int (&call)[N], int body, const int (&pattern)[M]) {
	const auto at = reinterpret_cast<uintptr_t>(method) + site;
	if (!codeAt(module, reinterpret_cast<void*>(at), call)) return false;
	int32_t delta = 0;
	SIZE_T read = 0;
	if (!ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<void*>(at + N), &delta, sizeof(delta), &read) ||
	    read != sizeof(delta)) return false;
	return codeAt(module, reinterpret_cast<void*>(at + N + sizeof(delta) + delta + body), pattern);
}

void* renderContext() {
	__try { return g_getContext ? g_getContext(g_materials) : nullptr; }
	__except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
}

template<size_t Slot, size_t N>
GetContext contextGetter(HMODULE module, const int (&pattern)[N]) {
	const void* slots[Slot + 1]{};
	if (!LiveVTable::ReadImageSlots(module, g_materials, slots) || !codeAt(module, slots[Slot], pattern))
		return nullptr;
	return reinterpret_cast<GetContext>(const_cast<void*>(slots[Slot]));
}

// A context can change when the engine switches threading modes. Decode only the
// two witnessed getters. Calling an unknown method or running a job on an unknown thread is unsafe.
bool currentQueue(char*& queue) {
	queue = nullptr;
	if (!g_getContext) return false;
	void* context = renderContext();
	const auto provider = GetModuleHandleW(L"materialsystem.dll");
	const void* slots[WaterQueue::RunnerXSlot + 1]{};
	if (!LiveVTable::ReadImageSlots(provider, context, slots)) return false;
	const auto getter = slots[WaterQueue::QueueSlot];
	if (codeAt(provider, getter, WaterQueue::Immediate)) return true;
	if (!codeAt(provider, getter, WaterQueue::Queued)) return false;
	using namespace WaterQueue;
	const bool verified = OptionalEngine::IsClassic()
		? linkedCode(provider, slots[AppendClassicSlot], AppendClassicSite, AppendCallClassic, AppendClassicBody, AppendClassic)
		  && linkedCode(provider, slots[RunnerClassicSlot], RunnerClassicSite, RunCallClassic, RunnerClassicBody, Runner)
		: linkedCode(provider, slots[AppendXSlot], AppendXSite, AppendCallX, AppendXBody, AppendX)
		  && linkedCode(provider, slots[RunnerXSlot], RunnerXSite, RunCallX, RunnerXBody, Runner);
	if (!verified) return false;
	queue = static_cast<char*>(context) + WaterQueue::QueueOffset;
	return true;
}

bool initMaterials() {
	const auto provider = GetModuleHandleW(L"materialsystem.dll");
	g_getContext = OptionalEngine::IsClassic()
		? contextGetter<WaterQueue::ContextSlotClassic>(provider, WaterQueue::ContextClassic)
		: contextGetter<WaterQueue::ContextSlotX>(provider, WaterQueue::ContextX);
	char* queue = nullptr;
	if (!currentQueue(queue)) {
		g_initError = "this build of GMod's material system is not recognised (render queue layout)";
		return false;
	}
	if (!GameRoot::Get()) {
		g_initError = "could not locate the game from the installed Water module";
		return false;
	}
	return true;
}

// Runs fn on the thread that drives D3D9, at the next flush.
void onRenderThread(std::function<void()> fn, uint64_t material = 0, bool first = false) {
	g_jobs.push_back({std::move(fn), material, first});
}

// Hands the waiting jobs to the render thread as one job, queued behind the frame being
// built, or runs them here when the material system is not threaded (Lua is then the
// render thread). Called while the frame is being drawn, when the queue takes calls.
// False if the queue cannot be used.
bool writable(uintptr_t at, size_t size, void* allocation) {
	while (size) {
		MEMORY_BASIC_INFORMATION page{};
		if (!VirtualQuery(reinterpret_cast<void*>(at), &page, sizeof(page)) || page.State != MEM_COMMIT || page.AllocationBase != allocation ||
		    (page.Protect & PAGE_GUARD)) return false;
		const DWORD protection = page.Protect & 0xff;
		if (protection != PAGE_READWRITE && protection != PAGE_WRITECOPY &&
		    protection != PAGE_EXECUTE_READWRITE && protection != PAGE_EXECUTE_WRITECOPY) return false;
		const auto available = page.RegionSize - (at - reinterpret_cast<uintptr_t>(page.BaseAddress));
		if (available >= size) return true;
		size -= available;
		at += available;
	}
	return true;
}

WaterArena::Space queueSpace(WaterArena::Header* live) {
	using namespace WaterArena;
	const auto address = reinterpret_cast<uintptr_t>(live);
	MEMORY_BASIC_INFORMATION storage{};
	if (address % alignof(Header) || !VirtualQuery(live, &storage, sizeof(storage)) ||
	    !writable(address, sizeof(Header), storage.AllocationBase)) return Space::Invalid;
	__try {
		const uintptr_t first = address + sizeof(Header), next = reinterpret_cast<uintptr_t>(live->cursor);
		if (next < first || next - first > Capacity ||
		    !writable(first, next - first, storage.AllocationBase)) return Space::Invalid;
		const auto status = Inspect(*live, first, Capacity);
		if (status != Space::Ready) return status;
		if (!writable(next, sizeof(Node), storage.AllocationBase)) return Space::Invalid;
		return Space::Ready;
	} __except (EXCEPTION_EXECUTE_HANDLER) { return Space::Invalid; }
}

bool flushJobs() {
	if (g_jobs.empty()) return true;
	char* queue = nullptr;
	if (!currentQueue(queue)) return false;
	if (!queue) {
		std::vector<PendingJob> jobs;
		jobs.swap(g_jobs);
		for (auto& job : jobs) job.run();
		return true;
	}
	auto* live = reinterpret_cast<WaterArena::Header*>(queue);
	return WaterArena::Append(live, queueSpace, []() -> RenderJob* {
		auto* job = new (std::nothrow) RenderJob(std::move(g_jobs));
		if (job) ++g_jobsQueued;
		return job;
	});
}

// Queued jobs run after Lua may have closed this module, so it stays loaded for the
// life of the game (it is reused, state and all, by the next map's Lua state).
void pinModule() {
	HMODULE self = nullptr;
	GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
	                   reinterpret_cast<LPCWSTR>(&pinModule), &self);
}

std::wstring widen(const std::string& s) {
	if (s.empty()) return {};
	int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), nullptr, 0);
	std::wstring w(n, L'\0');
	MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), w.data(), n);
	return w;
}

// ---------------------------------------------------------------- polygons

using Poly = std::vector<float>;  // x1, y1, x2, y2, ... counter-clockwise

float area(const Poly& p) {
	size_t n = p.size();
	float a = 0, px = p[n - 2], py = p[n - 1];
	for (size_t k = 0; k < n; k += 2) {
		a += px * p[k + 1] - p[k] * py;
		px = p[k];
		py = p[k + 1];
	}
	return a * 0.5f;
}

// Sutherland-Hodgman against a convex counter-clockwise polygon.
struct SurfaceRefusal { const char* reason; };

Poly clip(const Poly& subject, const Poly& poly, size_t* work = nullptr) {
	Poly out = subject;
	size_t n = poly.size();
	for (size_t i = 0; i < n && !out.empty(); i += 2) {
		size_t j = (i + 2 >= n) ? 0 : i + 2;
		float ax = poly[i], ay = poly[i + 1];
		float ex = poly[j] - ax, ey = poly[j + 1] - ay;
		Poly in;
		in.swap(out);
		size_t m = in.size();
		if (work && !SurfaceLimits::Spend(*work, m / 2)) throw SurfaceRefusal{"native water clipping limit"};
		float px = in[m - 2], py = in[m - 1];
		float dp = ex * (py - ay) - ey * (px - ax);
		for (size_t k = 0; k < m; k += 2) {
			float qx = in[k], qy = in[k + 1];
			float dq = ex * (qy - ay) - ey * (qx - ax);
			if ((dq >= -1e-6f) != (dp >= -1e-6f)) {
				float t = dp / (dp - dq);
				out.push_back(px + (qx - px) * t);
				out.push_back(py + (qy - py) * t);
			}
			if (dq >= -1e-6f) {
				out.push_back(qx);
				out.push_back(qy);
			}
			px = qx; py = qy; dp = dq;
		}
	}
	return out;
}

bool inside(const Poly& p, float x, float y) {
	size_t n = p.size();
	float px = p[n - 2], py = p[n - 1];
	for (size_t k = 0; k < n; k += 2) {
		float qx = p[k], qy = p[k + 1];
		if ((qx - px) * (y - py) - (qy - py) * (x - px) < -1e-6f) return false;
		px = qx; py = qy;
	}
	return true;
}

// ---------------------------------------------------------------- water layout

struct CellLayout {
	int n = 0;
	std::vector<uint8_t> full;         // n*n, 1 = cell wholly on the water
	int nfull = 0;
	struct Part { int i, j; std::vector<Poly> polys; };
	std::vector<Part> parts;           // cells on the water's edge
	int partVerts = 0, partTris = 0;
};

struct Tile {
	int gx = 0, gy = 0, plane = 0, block = 0;
	float x0 = 0, y0 = 0;
	std::vector<Poly> pieces;
	bool full = false;
	// drawn with waves
	bool active = false;
	int keep = 0, n = 0;
	float dist = 0, score = 0;
	std::unique_ptr<CellLayout> cells[6];  // by log2(n)
};

struct Block {
	int plane = 0;
	float z = 0;
	std::vector<int> tiles;
	remixapi_MeshHandle full = nullptr, part = nullptr;
	remixapi_PersistentInstanceHandle inst = 0;
	remixapi_MeshHandle shown = nullptr;
	int active = 0;
	bool dirty = false;
};

struct Plane {
	float z = 0;
	std::unordered_map<int64_t, int> tileAt;
};

// The water: owned by the worker while it updates, by the main thread (Lua) while it
// reshapes things; g_state guards it all.
std::mutex g_state;
std::vector<Plane> g_planes;
std::vector<Tile> g_tiles;
std::vector<Block> g_blocks;
std::vector<int> g_active;           // tiles drawn with waves
std::unique_ptr<wave::Sim> g_sim;
float g_repeatInv = 1.0f / 256.0f;

remixapi_MaterialHandle g_material = nullptr;
uint64_t g_materialHash = 0;
remixapi_InstanceCategoryFlags g_categories = 0;
remixapi_MeshHandle g_rippleMesh = nullptr;
remixapi_PersistentInstanceHandle g_rippleInst = 0;

// Meshes waiting to be destroyed (filled under g_state, emptied by Flush).
struct Grave { uint64_t due; remixapi_MeshHandle mesh; };
std::mutex g_graveMutex;
std::vector<Grave> g_graves;
std::atomic<uint64_t> g_frames { 0 };  // frames seen by Flush
int g_lastFrame = -1;

struct Stats {
	int verts = 0, tiles = 0, simTiles = 0, simSteps = 0, bodies = 0, staticMeshes = 0, tilesTotal = 0;
	double ms = 0, simMs = 0;
};
Stats g_stats;  // under g_state
std::mutex g_statsMutex;
Stats g_published;  // copy for the main thread, under g_statsMutex

void publishStats() {
	std::lock_guard lock(g_statsMutex);
	g_published = g_stats;
}

int64_t key(int gx, int gy) { return static_cast<int64_t>((static_cast<uint64_t>(static_cast<uint32_t>(gx)) << 32) | static_cast<uint32_t>(gy)); }

int log2i(int n) { int k = 0; while ((1 << k) < n && k < 5) ++k; return k; }

const CellLayout& layout(Tile& t, int n) {
	auto& slot = t.cells[log2i(n)];
	if (slot && slot->n == n) return *slot;
	slot = std::make_unique<CellLayout>();
	CellLayout& c = *slot;
	c.n = n;
	c.full.assign(static_cast<size_t>(n) * n, 0);
	float cs = kTile / n;
	for (int j = 0; j < n; ++j) {
		for (int i = 0; i < n; ++i) {
			float x0 = t.x0 + i * cs, y0 = t.y0 + j * cs;
			bool whole = t.full;
			if (!whole) {
				for (const Poly& p : t.pieces) {
					if (inside(p, x0, y0) && inside(p, x0 + cs, y0) && inside(p, x0 + cs, y0 + cs) && inside(p, x0, y0 + cs)) {
						whole = true;
						break;
					}
				}
			}
			if (whole) {
				c.full[static_cast<size_t>(j) * n + i] = 1;
				++c.nfull;
				continue;
			}
			Poly sq { x0, y0, x0 + cs, y0, x0 + cs, y0 + cs, x0, y0 + cs };
			CellLayout::Part part { i, j, {} };
			for (const Poly& p : t.pieces) {
				Poly q = clip(sq, p);
				if (q.size() >= 6 && area(q) > 0.01f) {
					c.partVerts += static_cast<int>(q.size() / 2);
					c.partTris += static_cast<int>(q.size() / 2 - 2);
					part.polys.push_back(std::move(q));
				}
			}
			if (!part.polys.empty()) c.parts.push_back(std::move(part));
		}
	}
	return c;
}

// ---------------------------------------------------------------- meshes

remixapi_HardcodedVertex vert(float x, float y, float z, float nx, float ny, float nz, float repeatInv = g_repeatInv) {
	remixapi_HardcodedVertex v {};
	v.position[0] = x; v.position[1] = y; v.position[2] = z;
	v.normal[0] = nx; v.normal[1] = ny; v.normal[2] = nz;
	v.texcoord[0] = x * repeatInv;
	v.texcoord[1] = y * repeatInv;
	v.color = 0xFFFFFFFFu;
	return v;
}

remixapi_MeshHandle createMesh(const std::vector<remixapi_HardcodedVertex>& v, const std::vector<uint32_t>& idx) {
	if (!g_apiOk || !g_material || v.empty() || idx.empty()) return nullptr;
	remixapi_MeshInfoSurfaceTriangles surf {};
	surf.vertices_values = v.data();
	surf.vertices_count = v.size();
	surf.indices_values = idx.data();
	surf.indices_count = idx.size();
	surf.skinning_hasvalue = 0;
	surf.material = g_material;
	remixapi_MeshInfo info {};
	info.sType = REMIXAPI_STRUCT_TYPE_MESH_INFO;
	info.hash = nextHash();
	info.surfaces_values = &surf;
	info.surfaces_count = 1;
	remixapi_MeshHandle h = nullptr;
	if (g_api.CreateMeshBatched(&info, &h) != REMIXAPI_ERROR_CODE_SUCCESS) return nullptr;
	return h;
}

void bury(remixapi_MeshHandle m) {
	if (!m) return;
	std::lock_guard lock(g_graveMutex);
	g_graves.push_back({ g_frames + kGraveDelay, m });
}

// Destroys the meshes whose instances have moved on, in a render-thread job. Graves left
// at shutdown are kept (the module stays loaded) and reaped in the next map's frames: a
// mesh made in the last frame may still be waiting to be created.
void reap() {
	std::lock_guard lock(g_graveMutex);
	const auto end = std::find_if(g_graves.begin(), g_graves.end(),
		[](const Grave& grave) { return grave.due > g_frames; });
	if (end == g_graves.begin() || !g_apiOk) return;
	std::vector<Grave> due(g_graves.begin(), end);
	onRenderThread([due = std::move(due)] {
		for (const auto& grave : due) g_api.DestroyMesh(grave.mesh);
	});
	g_graves.erase(g_graves.begin(), end);
}

remixapi_InstanceInfo instanceInfo(remixapi_MeshHandle mesh) {
	remixapi_InstanceInfo info {};
	info.sType = REMIXAPI_STRUCT_TYPE_INSTANCE_INFO;
	info.categoryFlags = g_categories;
	info.mesh = mesh;
	info.transform.matrix[0][0] = info.transform.matrix[1][1] = info.transform.matrix[2][2] = 1.0f;
	info.doubleSided = 1;
	return info;
}

// Point a persistent instance at a mesh, creating or destroying it as needed.
void showMesh(remixapi_PersistentInstanceHandle& inst, remixapi_MeshHandle mesh) {
	if (!mesh) {
		if (inst) { g_destroyInst(inst); inst = 0; }
		return;
	}
	remixapi_InstanceInfo info = instanceInfo(mesh);
	if (inst) g_updateInst(inst, &info);
	else g_createInst(&info, &inst);
}

struct FlatGeometry {
	std::vector<remixapi_HardcodedVertex> vertices;
	std::vector<uint32_t> indices;
};

FlatGeometry flatGeometry(const Block& b, const std::vector<Tile>& tiles, float repeatInv, bool skipActive) {
	FlatGeometry geometry;
	auto& v = geometry.vertices;
	auto& idx = geometry.indices;
	for (int ti : b.tiles) {
		const Tile& t = tiles[ti];
		if (skipActive && t.active) continue;
		for (const Poly& p : t.pieces) {
			uint32_t base = static_cast<uint32_t>(v.size());
			uint32_t m = static_cast<uint32_t>(p.size() / 2);
			for (uint32_t k = 0; k < m; ++k) v.push_back(vert(p[2 * k], p[2 * k + 1], b.z, 0, 0, 1, repeatInv));
			for (uint32_t k = 1; k + 1 < m; ++k) {  // fan, reversed: clockwise from above
				idx.push_back(base);
				idx.push_back(base + k + 1);
				idx.push_back(base + k);
			}
		}
	}
	return geometry;
}

remixapi_MeshHandle flatBlockMesh(const Block& b, bool skipActive) {
	auto geometry = flatGeometry(b, g_tiles, g_repeatInv, skipActive);
	return createMesh(geometry.vertices, geometry.indices);
}

void destroyStatic(std::vector<Block>& blocks = g_blocks) {
	for (Block& b : blocks) {
		if (b.inst && g_apiOk) g_destroyInst(b.inst);
		b.inst = 0;
		bury(b.full);
		bury(b.part);
		b.full = b.part = b.shown = nullptr;
	}
}

void buildStatic() {
	destroyStatic();
	int n = 0;
	for (Block& b : g_blocks) {
		b.full = flatBlockMesh(b, false);
		b.part = nullptr;
		b.dirty = b.active > 0;
		b.shown = b.active > 0 ? nullptr : b.full;
		if (b.shown) showMesh(b.inst, b.shown);
		if (b.full) ++n;
	}
	g_stats.staticMeshes = n;
}

void refreshInstances() {
	for (Block& b : g_blocks)
		if (b.inst && b.shown) showMesh(b.inst, b.shown);
	if (g_rippleInst && g_rippleMesh) showMesh(g_rippleInst, g_rippleMesh);
}

// ---------------------------------------------------------------- waves

struct View { float ex, ey, ez, fx, fy, fz, cosView; int n; int budget; float nearD, farD; };

int g_stamp = 0;

// Simulated tiles with visible waves, near the camera and roughly in view, most important
// first within the vertex budget; the rest stay in the flat block meshes.
void selectTiles(const View& v, std::vector<int>& out) {
	std::vector<int> sim, keep;
	g_sim->simulatedTiles(sim);
	for (int ti : sim) {
		Tile& t = g_tiles[ti];
		float amp = g_sim->amplitude(ti);
		if (amp < (t.active ? kAmpMin * 0.5f : kAmpMin)) continue;  // hysteresis
		float dx = t.x0 + kTile * 0.5f - v.ex, dy = t.y0 + kTile * 0.5f - v.ey, dz = g_planes[t.plane].z - v.ez;
		float d = std::sqrt(dx * dx + dy * dy + dz * dz);
		if (d >= v.farD) continue;
		if (d > kTile * 2 && dx * v.fx + dy * v.fy + dz * v.fz <= v.cosView * d) continue;
		t.dist = d;
		t.score = amp / (d + 150);
		keep.push_back(ti);
	}
	std::sort(keep.begin(), keep.end(), [](int a, int b) { return g_tiles[a].score > g_tiles[b].score; });
	int used = 0;
	out.clear();
	for (int ti : keep) {
		Tile& t = g_tiles[ti];
		int n = t.dist < v.nearD ? v.n : std::max(2, v.n / 2);
		const CellLayout& c = layout(t, n);
		int cost = (n + 1) * (n + 1) + c.partVerts;
		if (used + cost > v.budget) continue;
		t.n = n;
		used += cost;
		out.push_back(ti);
	}
}

void setActive(const std::vector<int>& list) {
	++g_stamp;
	for (int ti : list) g_tiles[ti].keep = g_stamp;
	for (int ti : g_active) {
		Tile& t = g_tiles[ti];
		if (t.keep != g_stamp) {
			t.active = false;
			Block& b = g_blocks[t.block];
			--b.active;
			b.dirty = true;
		}
	}
	for (int ti : list) {
		Tile& t = g_tiles[ti];
		if (!t.active) {
			t.active = true;
			Block& b = g_blocks[t.block];
			++b.active;
			b.dirty = true;
		}
	}
	g_active = list;
}

// Static blocks whose set of rippling tiles changed get a mesh without those tiles.
void refreshBlocks() {
	for (Block& b : g_blocks) {
		if (!b.dirty) continue;
		b.dirty = false;
		bury(b.part);
		b.part = nullptr;
		if (b.active > 0) b.part = flatBlockMesh(b, true);
		b.shown = b.active > 0 ? b.part : b.full;
		showMesh(b.inst, b.shown);
	}
}

std::vector<float> g_h, g_nx, g_ny, g_nz;

// Heights and normals of a tile's (n + 1)^2 nodes, from the simulation.
void sampleTile(int ti, int n) {
	size_t cnt = static_cast<size_t>(n + 1) * (n + 1);
	if (g_h.size() < cnt) { g_h.resize(cnt); g_nx.resize(cnt); g_ny.resize(cnt); g_nz.resize(cnt); }
	g_sim->sampleNodes(ti, n, g_h.data(), g_nx.data(), g_ny.data());
	for (size_t k = 0; k < cnt; ++k) {
		float sx = g_nx[k], sy = g_ny[k];
		float inv = 1.0f / std::sqrt(sx * sx + sy * sy + 1);
		g_nx[k] = -sx * inv;
		g_ny[k] = -sy * inv;
		g_nz[k] = inv;
	}
}

std::vector<remixapi_HardcodedVertex> g_rv;
std::vector<uint32_t> g_ri;

void buildRipples() {
	g_rv.clear();
	g_ri.clear();
	for (int ti : g_active) {
		Tile& t = g_tiles[ti];
		int n = t.n;
		const CellLayout& c = layout(t, n);
		sampleTile(ti, n);
		float cs = kTile / n;
		float z = g_planes[t.plane].z;
		int row = n + 1;
		uint32_t base = static_cast<uint32_t>(g_rv.size());
		for (int j = 0; j <= n; ++j)
			for (int i = 0; i <= n; ++i) {
				size_t k = static_cast<size_t>(j) * row + i;
				g_rv.push_back(vert(t.x0 + i * cs, t.y0 + j * cs, z + g_h[k], g_nx[k], g_ny[k], g_nz[k]));
			}
		for (int j = 0; j < n; ++j)
			for (int i = 0; i < n; ++i) {
				if (!c.full[static_cast<size_t>(j) * n + i]) continue;
				uint32_t a = base + j * row + i, b = a + 1, cc = a + row, d = cc + 1;
				// clockwise from above: (a, c, d) and (a, d, b)
				g_ri.push_back(a); g_ri.push_back(cc); g_ri.push_back(d);
				g_ri.push_back(a); g_ri.push_back(d); g_ri.push_back(b);
			}
		// edge cells: clipped polygons, heights and normals interpolated from the nodes
		for (const auto& part : c.parts) {
			for (const Poly& p : part.polys) {
				uint32_t pb = static_cast<uint32_t>(g_rv.size());
				uint32_t m = static_cast<uint32_t>(p.size() / 2);
				for (uint32_t q = 0; q < m; ++q) {
					float x = p[2 * q], y = p[2 * q + 1];
					float fx = std::clamp((x - t.x0) / cs - part.i, 0.0f, 1.0f);
					float fy = std::clamp((y - t.y0) / cs - part.j, 0.0f, 1.0f);
					size_t a = static_cast<size_t>(part.j) * row + part.i, b = a + 1, cc = a + row, d = cc + 1;
					float w00 = (1 - fx) * (1 - fy), w10 = fx * (1 - fy), w01 = (1 - fx) * fy, w11 = fx * fy;
					float hh = g_h[a] * w00 + g_h[b] * w10 + g_h[cc] * w01 + g_h[d] * w11;
					float nx = g_nx[a] * w00 + g_nx[b] * w10 + g_nx[cc] * w01 + g_nx[d] * w11;
					float ny = g_ny[a] * w00 + g_ny[b] * w10 + g_ny[cc] * w01 + g_ny[d] * w11;
					float nz = g_nz[a] * w00 + g_nz[b] * w10 + g_nz[cc] * w01 + g_nz[d] * w11;
					float l = 1.0f / std::sqrt(nx * nx + ny * ny + nz * nz);
					g_rv.push_back(vert(x, y, z + hh, nx * l, ny * l, nz * l));
				}
				for (uint32_t q = 1; q + 1 < m; ++q) {
					g_ri.push_back(pb);
					g_ri.push_back(pb + q + 1);
					g_ri.push_back(pb + q);
				}
			}
		}
	}
	remixapi_MeshHandle mesh = g_ri.empty() ? nullptr : createMesh(g_rv, g_ri);
	showMesh(g_rippleInst, mesh);
	bury(g_rippleMesh);
	g_rippleMesh = mesh;
}

void clearRipples() {
	g_sim->clear();
	setActive({});
	refreshBlocks();
	if (g_rippleInst && g_apiOk) g_destroyInst(g_rippleInst);
	g_rippleInst = 0;
	bury(g_rippleMesh);
	g_rippleMesh = nullptr;
}

void destroyAll() {
	if (g_rippleInst && g_apiOk) g_destroyInst(g_rippleInst);
	g_rippleInst = 0;
	bury(g_rippleMesh);
	g_rippleMesh = nullptr;
	destroyStatic();
	if (g_material && g_apiOk) {
		remixapi_MaterialHandle m = g_material;
		const bool unsubmitted = std::any_of(g_jobs.begin(), g_jobs.end(), [](const PendingJob& j) {
			return j.material == g_materialHash && j.firstMaterial;
		});
		g_jobs.erase(std::remove_if(g_jobs.begin(), g_jobs.end(), [](const PendingJob& j) {
			return j.material == g_materialHash;
		}), g_jobs.end());
		if (!unsubmitted) onRenderThread([m] { g_api.DestroyMaterial(m); });
	}
	g_material = nullptr;
	g_materialHash = 0;
	g_planes.clear();
	g_tiles.clear();
	g_blocks.clear();
	g_active.clear();
	g_sim->setSurface({}, {});
	g_stats = Stats {};
	publishStats();
}

// ---------------------------------------------------------------- worker

uint64_t g_generation = 0;  // changed under both request and state locks
struct Request {
	uint64_t generation;
	double now;
	View view;
};

// What Lua sent since the last update: body samples (each a snapshot of all bodies) and
// impulses.
struct Input {
	std::vector<std::pair<double, std::vector<wave::BodyInput>>> bodies;
	struct Impulse { int plane; float x, y, depth, radius; };
	std::vector<Impulse> impulses;
};

std::mutex g_requestMutex;  // the request and the input gathered since the last update
std::condition_variable g_requestCv;
std::optional<Request> g_request;  // the latest view: an update still running skips the ones in between
Input g_input;
bool g_quit = false;
// never destroyed: a joinable std::thread left at process exit would call std::terminate
std::thread* g_worker = nullptr;

void runUpdate(const Request& req, Input& in) {
	LARGE_INTEGER f, t0, t1;
	QueryPerformanceFrequency(&f);
	QueryPerformanceCounter(&t0);
	for (auto& b : in.bodies) g_sim->setBodies(b.first, std::move(b.second));
	for (const Input::Impulse& im : in.impulses) g_sim->addImpulse(im.plane, im.x, im.y, im.depth, im.radius);
	if (g_apiOk && g_material) {
		g_sim->advance(req.now);
		std::vector<int> list;
		selectTiles(req.view, list);
		setActive(list);
		refreshBlocks();
		if (!g_active.empty() || g_rippleMesh) buildRipples();
	}
	QueryPerformanceCounter(&t1);
	wave::Stats ss = g_sim->stats();
	g_stats.ms = (t1.QuadPart - t0.QuadPart) * 1000.0 / f.QuadPart;
	g_stats.simMs = ss.ms;
	g_stats.simTiles = ss.tiles;
	g_stats.simSteps = ss.steps;
	g_stats.bodies = ss.bodies;
	g_stats.verts = g_active.empty() ? 0 : static_cast<int>(g_rv.size());
	g_stats.tiles = static_cast<int>(g_active.size());
	publishStats();
}

void workerMain() {
	for (;;) {
		Request req;
		Input in;
		{
			std::unique_lock lock(g_requestMutex);
			g_requestCv.wait(lock, [] { return g_quit || g_request.has_value(); });
			if (g_quit) return;
			req = *g_request;
			g_request.reset();
			std::swap(in, g_input);
		}
		std::lock_guard state(g_state);
		if (req.generation == g_generation) runUpdate(req, in);
	}
}

void startWorker() {
	if (g_worker) return;
	{
		std::lock_guard lock(g_requestMutex);
		g_quit = false;
	}
	g_worker = new std::thread(workerMain);
}

void stopWorker() {
	if (!g_worker) return;
	{
		std::lock_guard lock(g_requestMutex);
		g_quit = true;
	}
	g_requestCv.notify_all();
	g_worker->join();
	delete g_worker;
	g_worker = nullptr;
}

// Forgets input not yet picked up by the worker.
void dropRequests() {
	std::lock_guard lock(g_requestMutex);
	g_request.reset();
	g_input = Input {};
}

// ---------------------------------------------------------------- Lua helpers

double field(ILuaBase* L, int t, const char* name, double def) {
	L->GetField(t, name);
	double v = L->IsType(-1, Type::Number) ? L->GetNumber(-1) : def;
	L->Pop();
	return v;
}

std::string fieldStr(ILuaBase* L, int t, const char* name) {
	L->GetField(t, name);
	std::string v = L->IsType(-1, Type::String) ? L->GetString(-1) : "";
	L->Pop();
	return v;
}

bool fieldBool(ILuaBase* L, int t, const char* name, bool def) {
	L->GetField(t, name);
	bool v = L->IsType(-1, Type::Bool) ? L->GetBool(-1) : def;
	L->Pop();
	return v;
}

// ---------------------------------------------------------------- Lua functions

LUA_FUNCTION(Native_Init) {
	bool ok = initApi() && initMaterials();
	if (ok) startWorker();
	LUA->PushBool(ok);
	LUA->PushString(ok ? "" : g_initError.c_str());
	return 2;
}

// SetMaterial{ color = {r, g, b}, distance, ior, normal = "rel/path.dds", diffuse = "rel/path.dds", animated }
// Texture paths are relative to the game folder. Meshes refer to the material by
// handle, so re-creating it under the same handle restyles all water in place.
LUA_FUNCTION(Native_SetMaterial) {
	if (!g_apiOk) { LUA->PushBool(false); return 1; }
	LUA->CheckType(1, Type::Table);
	double r = 0.62, g = 0.89, b = 0.97;
	LUA->GetField(1, "color");
	if (LUA->IsType(-1, Type::Table)) {
		LUA->PushNumber(1); LUA->GetTable(-2); r = LUA->GetNumber(-1); LUA->Pop();
		LUA->PushNumber(2); LUA->GetTable(-2); g = LUA->GetNumber(-1); LUA->Pop();
		LUA->PushNumber(3); LUA->GetTable(-2); b = LUA->GetNumber(-1); LUA->Pop();
	}
	LUA->Pop();
	float distance = static_cast<float>(field(LUA, 1, "distance", 150));
	float ior = static_cast<float>(field(LUA, 1, "ior", 1.333));
	const auto& game = GameRoot::Get();
	if (!game) { LUA->PushBool(false); return 1; }
	std::wstring root = game->wstring() + L"\\";
	std::string normalRel = fieldStr(LUA, 1, "normal"), diffuseRel = fieldStr(LUA, 1, "diffuse");
	// R19 (the native loader's ADR 0112): any server's client Lua reaches this, and Remix opens
	// these files. A path that would leave the game folder ("..", a drive, a network path) keeps
	// the current material.
	if ((!normalRel.empty() && !rtxwater_input::GameRelativePath(normalRel)) ||
		(!diffuseRel.empty() && !rtxwater_input::GameRelativePath(diffuseRel))) {
		LUA->PushBool(false);
		return 1;
	}
	std::wstring normal = normalRel.empty() ? L"" : root + widen(normalRel);
	std::wstring diffuse = diffuseRel.empty() ? L"" : root + widen(diffuseRel);
	bool animated = fieldBool(LUA, 1, "animated", false);

	{
		std::lock_guard state(g_state);
		// The handle is the hash, so meshes can be made against it before the render thread
		// has created the material.
		if (!g_materialHash) g_materialHash = nextHash();
		remixapi_MaterialHandle h = reinterpret_cast<remixapi_MaterialHandle>(g_materialHash);
		bool replace = g_material != nullptr;
		onRenderThread([=, normal = std::move(normal), diffuse = std::move(diffuse)] {
			remixapi_MaterialInfoTranslucentEXT tr {};
			tr.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_TRANSLUCENT_EXT;
			tr.transmittanceTexture = diffuse.empty() ? nullptr : diffuse.c_str();
			tr.refractiveIndex = ior;
			tr.transmittanceColor = { static_cast<float>(r), static_cast<float>(g), static_cast<float>(b) };
			tr.transmittanceMeasurementDistance = distance;
			tr.thinWallThickness_hasvalue = 0;
			tr.useDiffuseLayer = diffuse.empty() ? 0 : 1;
			remixapi_MaterialInfo info {};
			info.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO;
			info.pNext = &tr;
			info.hash = g_materialHash;
			info.normalTexture = normal.empty() ? nullptr : normal.c_str();
			info.emissiveIntensity = 0;
			info.spriteSheetRow = info.spriteSheetCol = 1;  // animated water samples through the sprite-sheet maths
			info.filterMode = 1;
			info.wrapModeU = info.wrapModeV = 1;  // repeat
			if (replace) g_api.DestroyMaterial(h);
			remixapi_MaterialHandle created = nullptr;
			g_api.CreateMaterial(&info, &created);
		}, g_materialHash, !replace);
		bool first = g_material == nullptr;
		g_material = h;
		remixapi_InstanceCategoryFlags cats = animated ? REMIXAPI_INSTANCE_CATEGORY_BIT_ANIMATED_WATER : 0;
		if (cats != g_categories) {
			g_categories = cats;
			refreshInstances();
		}
		if (first && !g_blocks.empty()) buildStatic();
		publishStats();
	}
	LUA->PushBool(true);
	return 1;
}

// Read raw arrays and named fields without invoking Lua metamethods. Every Lua access
// finishes before the worker-state mutex is acquired.
struct FaceInput { Poly points; SurfaceLimits::Bounds bounds{}; };
struct PlaneInput { float z = 0; std::vector<FaceInput> faces; };
struct SurfaceInput { std::vector<PlaneInput> planes; float repeatInv = 0; };
struct PreparedSurface {
	std::vector<Plane> planes;
	std::vector<Tile> tiles;
	std::vector<Block> blocks;
	std::unique_ptr<wave::Sim> simulation;
	std::vector<FlatGeometry> geometry;
};

int arrayLength(ILuaBase* L, int index, int max) {
	if (!L->IsType(index, Type::Table)) throw SurfaceRefusal{"expected a water array"};
	const int n = L->ObjLen(index);
	if (n < 0 || n > max) throw SurfaceRefusal{"native water array limit"};
	return n;
}
void rawItem(ILuaBase* L, int table, int i) {
	L->PushNumber(i);
	L->RawGet(table);
}
std::optional<double> rawNumber(ILuaBase* L, int table, const char* name, double lo, double hi) {
	L->PushString(name);
	L->RawGet(table);
	if (L->IsType(-1, Type::Nil)) { L->Pop(); return {}; }
	const bool numeric = L->IsType(-1, Type::Number);
	const double value = numeric ? L->GetNumber(-1) : 0;
	L->Pop();
	if (!numeric || !SurfaceLimits::InRange(value, lo, hi)) throw SurfaceRefusal{"invalid water setting"};
	return value;
}
SurfaceInput readSurface(ILuaBase* L) {
	SurfaceInput input;
	const double repeat = L->IsType(2, Type::Number) ? L->GetNumber(2) : 256;
	if (!SurfaceLimits::InRange(repeat, 1, SurfaceLimits::Coordinate)) throw SurfaceRefusal{"invalid water repeat"};
	input.repeatInv = static_cast<float>(1 / repeat);
	size_t remainingFaces = SurfaceLimits::Faces, remainingVertices = SurfaceLimits::InputVertices;
	size_t visits = SurfaceLimits::CandidateTiles;
	const int planes = arrayLength(L, 1, SurfaceLimits::Planes);
	for (int i = 1; i <= planes; ++i) {
		rawItem(L, 1, i);
		const int table = L->Top();
		if (!L->IsType(table, Type::Table)) throw SurfaceRefusal{"invalid water plane"};
		auto& plane = input.planes.emplace_back();
		plane.z = static_cast<float>(rawNumber(L, table, "z", -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate).value_or(0));
		L->PushString("polys"); L->RawGet(table);
		const int polygons = L->Top();
		const int n = arrayLength(L, polygons, static_cast<int>(remainingFaces));
		remainingFaces -= n;
		for (int j = 1; j <= n; ++j) {
			rawItem(L, polygons, j);
			const int coords = L->Top();
			const int count = arrayLength(L, coords, 2 * SurfaceLimits::VerticesPerFace);
			if (count < 6 || count % 2 || !SurfaceLimits::Spend(remainingVertices, count / 2))
				throw SurfaceRefusal{"invalid water polygon or vertex limit"};
			auto& face = plane.faces.emplace_back();
			face.points.reserve(count);
			double lo[2] = {SurfaceLimits::Coordinate, SurfaceLimits::Coordinate};
			double hi[2] = {-SurfaceLimits::Coordinate, -SurfaceLimits::Coordinate};
			for (int k = 0; k < count; ++k) {
				rawItem(L, coords, k + 1);
				const bool numeric = L->IsType(-1, Type::Number);
				const double value = numeric ? L->GetNumber(-1) : 0;
				L->Pop();
				if (!numeric || !SurfaceLimits::InRange(value, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate))
					throw SurfaceRefusal{"invalid water coordinate"};
				const float f = static_cast<float>(value);
				face.points.push_back(f);
				lo[k % 2] = (std::min)(lo[k % 2], double(f));
				hi[k % 2] = (std::max)(hi[k % 2], double(f));
			}
			if (!SurfaceLimits::TileBounds(lo[0], lo[1], hi[0], hi[1], face.bounds, visits))
				throw SurfaceRefusal{"native water candidate tile limit"};
			L->Pop();
		}
		L->Pop(2);
	}
	return input;
}

PreparedSurface prepareSurface(const SurfaceInput& input) {
	PreparedSurface result;
	size_t clipSteps = SurfaceLimits::ClipSteps, maskSteps = SurfaceLimits::MaskSteps;
	size_t outputVertices = SurfaceLimits::OutputVertices;
	for (const auto& plane : input.planes) {
		const int planeIndex = static_cast<int>(result.planes.size());
		result.planes.emplace_back().z = plane.z;
		std::unordered_map<int64_t, int> blockAt;
		for (const auto& face : plane.faces) {
			const Poly& poly = face.points;
			for (int gx = face.bounds.x0; gx <= face.bounds.x1; ++gx) {
				for (int gy = face.bounds.y0; gy <= face.bounds.y1; ++gy) {
					float tx = gx * kTile, ty = gy * kTile;
					Poly piece = clip(Poly { tx, ty, tx + kTile, ty, tx + kTile, ty + kTile, tx, ty + kTile }, poly, &clipSteps);
					if (piece.size() < 6 || area(piece) <= 0.05f) continue;
					Plane& pl = result.planes[planeIndex];
					auto it = pl.tileAt.find(key(gx, gy));
					int ti;
					if (it == pl.tileAt.end()) {
						if (result.tiles.size() >= SurfaceLimits::Tiles) throw SurfaceRefusal{"native water tile limit"};
						int64_t bk = key(static_cast<int>(std::floor(gx / static_cast<float>(kBlock))), static_cast<int>(std::floor(gy / static_cast<float>(kBlock))));
						auto bit = blockAt.find(bk);
						int bi;
						if (bit == blockAt.end()) {
							bi = static_cast<int>(result.blocks.size());
							Block b;
							b.plane = planeIndex;
							b.z = pl.z;
							result.blocks.push_back(std::move(b));
							blockAt[bk] = bi;
						} else {
							bi = bit->second;
						}
						ti = static_cast<int>(result.tiles.size());
						Tile t;
						t.gx = gx; t.gy = gy; t.x0 = tx; t.y0 = ty; t.plane = planeIndex; t.block = bi;
						result.tiles.push_back(std::move(t));
						pl.tileAt[key(gx, gy)] = ti;
						result.blocks[bi].tiles.push_back(ti);
					} else {
						ti = it->second;
					}
					auto& pieces = result.tiles[ti].pieces;
					if (pieces.size() >= SurfaceLimits::PiecesPerTile || !SurfaceLimits::Spend(outputVertices, piece.size() / 2))
						throw SurfaceRefusal{"native water clipped vertex or overlap limit"};
					pieces.push_back(std::move(piece));
				}
			}
		}
	}
	for (Tile& t : result.tiles) t.full = t.pieces.size() == 1 && area(t.pieces[0]) >= kTile * kTile - 0.5f;
	// the simulation's nodes are on the water where any piece of their tile covers them
	std::vector<float> planeZ;
	for (const Plane& pl : result.planes) planeZ.push_back(pl.z);
	std::vector<wave::TileDesc> descs(result.tiles.size());
	for (size_t i = 0; i < result.tiles.size(); ++i) {
		const Tile& t = result.tiles[i];
		wave::TileDesc& d = descs[i];
		d.plane = t.plane;
		d.gx = t.gx;
		d.gy = t.gy;
		d.water.assign(wave::kN * wave::kN, t.full ? 1 : 0);
		if (t.full) continue;
		for (const auto& piece : t.pieces)
			if (!SurfaceLimits::Spend(maskSteps, wave::kN * wave::kN * (piece.size() / 2)))
				throw SurfaceRefusal{"native water mask work limit"};
		for (int ly = 0; ly < wave::kN; ++ly)
			for (int lx = 0; lx < wave::kN; ++lx) {
				float x = t.x0 + lx * wave::kCell, y = t.y0 + ly * wave::kCell;
				for (const Poly& p : t.pieces)
					if (inside(p, x, y)) {
						d.water[ly * wave::kN + lx] = 1;
						break;
					}
			}
	}
	result.simulation = std::make_unique<wave::Sim>();
	if (!result.simulation->setSurface(planeZ, descs, SurfaceLimits::GhostSteps))
		throw SurfaceRefusal{"native water simulation preparation limit"};
	result.geometry.reserve(result.blocks.size());
	for (const Block& block : result.blocks)
		result.geometry.push_back(flatGeometry(block, result.tiles, input.repeatInv, false));
	return result;
}

void commitSurface(PreparedSurface& ready, float repeatInv) {
	std::lock_guard state(g_state);
	// Reserve the retirement ledger before touching either set of handles, including rollback.
	{
		std::lock_guard graves(g_graveMutex);
		g_graves.reserve(g_graves.size() + 2 * g_blocks.size() + ready.blocks.size() + 1);
	}
	if (g_material) {
		for (size_t i = 0; i < ready.blocks.size(); ++i) {
			Block& block = ready.blocks[i];
			const auto& geometry = ready.geometry[i];
			block.full = createMesh(geometry.vertices, geometry.indices);
			if (block.full) showMesh(block.inst, block.full);
			if (!block.full || !block.inst) {
				destroyStatic(ready.blocks);
				throw SurfaceRefusal{"the renderer could not create the water surface"};
			}
			block.shown = block.full;
		}
	}
	{
		std::lock_guard lock(g_requestMutex);
		++g_generation;
		g_request.reset();
		g_input = {};
	}
	destroyStatic();
	if (g_rippleInst && g_apiOk) g_destroyInst(g_rippleInst);
	g_rippleInst = 0;
	bury(g_rippleMesh);
	g_rippleMesh = nullptr;
	g_active.clear();
	ready.simulation->inheritShapes(*g_sim);
	g_sim.swap(ready.simulation);
	g_planes.swap(ready.planes);
	g_tiles.swap(ready.tiles);
	g_blocks.swap(ready.blocks);
	g_repeatInv = repeatInv;
	g_stats = {};
	g_stats.tilesTotal = static_cast<int>(g_tiles.size());
	g_stats.staticMeshes = g_material ? static_cast<int>(g_blocks.size()) : 0;
	publishStats();
}

LUA_FUNCTION(Native_SetSurface) {
	const int top = LUA->Top();
	const char* failure = nullptr;
	int count = 0;
	try {
		const auto input = readSurface(LUA);
		auto ready = prepareSurface(input);
		count = static_cast<int>(ready.tiles.size());
		if (g_apiOk) startWorker();
		commitSurface(ready, input.repeatInv);
	} catch (const SurfaceRefusal& e) { failure = e.reason; }
	catch (const std::bad_alloc&) { failure = "insufficient memory for the water surface"; }
	LUA->Pop(LUA->Top() - top);
	if (failure) { LUA->PushNil(); LUA->PushString(failure); return 2; }
	LUA->PushNumber(count);
	return 1;
}

// SetRepeat(units): texture repeat of the wave pattern (rebuilds the static meshes)
LUA_FUNCTION(Native_SetRepeat) {
	const double repeat = LUA->CheckNumber(1);
	if (!SurfaceLimits::InRange(repeat, 1, SurfaceLimits::Coordinate)) return 0;
	float inv = static_cast<float>(1 / repeat);
	std::lock_guard state(g_state);
	if (std::fabs(inv - g_repeatInv) > 1e-9f) {
		g_repeatInv = inv;
		if (g_material) buildStatic();
		publishStats();
	}
	return 0;
}

// SetShape(key, parts): parts = { {x1, y1, z1, x2, ...}, ... }, each a convex part as a
// triangle soup in the space of the matrix that places it (see SetBodies).
LUA_FUNCTION(Native_SetShape) {
	const double id = LUA->CheckNumber(1);
	if (!SurfaceLimits::InRange(id, 0, INT_MAX)) return 0;
	int key = static_cast<int>(id);
	LUA->CheckType(2, Type::Table);
	std::vector<std::vector<float>> parts;
	int np = LUA->ObjLen(2);
	if (np < 0 || np > 512) return 0;
	size_t shapeVertices = 196608;
	for (int i = 1; i <= np; ++i) {
		LUA->PushNumber(i);
		LUA->GetTable(2);
		std::vector<float> v;
		if (LUA->IsType(-1, Type::Table)) {
			int nv = LUA->ObjLen(-1);
			if (nv < 0 || !SurfaceLimits::Spend(shapeVertices, nv)) return 0;
			v.reserve(nv);
			for (int k = 1; k <= nv; ++k) {
				LUA->PushNumber(k);
				LUA->GetTable(-2);
				const double coord = LUA->GetNumber(-1);
				if (!LUA->IsType(-1, Type::Number) || !SurfaceLimits::InRange(coord, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate)) return 0;
				v.push_back(static_cast<float>(coord));
				LUA->Pop();
			}
		}
		LUA->Pop();
		v.resize(v.size() - v.size() % 9);
		if (!v.empty()) parts.push_back(std::move(v));
	}
	std::lock_guard state(g_state);
	g_sim->setShape(key, parts);
	return 0;
}

static_assert(Type::Matrix == 29, "unexpected Matrix userdata type");

// SetBodies(time, bodies): bodies = { { entityIndex, shapeKey, matrix [, matrix ...] }, ... },
// one matrix placing every part of the shape or one per part. Every body in or near the
// water: those left out are gone.
LUA_FUNCTION(Native_SetBodies) {
	double time = LUA->CheckNumber(1);
	LUA->CheckType(2, Type::Table);
	std::vector<wave::BodyInput> bodies;
	int nb = LUA->ObjLen(2);
	if (nb < 0 || nb > 8192 || !SurfaceLimits::InRange(time, -1e12, 1e12)) return 0;
	size_t matrices = 16384;
	bodies.reserve(nb);
	for (int i = 1; i <= nb; ++i) {
		LUA->PushNumber(i);
		LUA->GetTable(2);
		int bt = LUA->Top();
		if (LUA->IsType(bt, Type::Table)) {
			wave::BodyInput b;
			int n = LUA->ObjLen(bt);
			if (n < 3 || !SurfaceLimits::Spend(matrices, n - 2)) return 0;
			rawItem(LUA, bt, 1); const double id = LUA->GetNumber(-1); LUA->Pop();
			rawItem(LUA, bt, 2); const double shape = LUA->GetNumber(-1); LUA->Pop();
			if (!SurfaceLimits::InRange(id, 0, INT_MAX) || !SurfaceLimits::InRange(shape, 0, INT_MAX)) return 0;
			b.id = static_cast<int>(id); b.shape = static_cast<int>(shape);
			for (int k = 3; k <= n; ++k) {
				LUA->PushNumber(k);
				LUA->GetTable(bt);
				wave::Mat34 matrix{};
				if (LUA->IsType(-1, Type::Matrix) && WaterMatrix::Read(
				        LUA->GetUserdata(-1), LUA->ObjLen(-1), matrix)) b.parts.push_back(matrix);
				LUA->Pop();
			}
			if (!b.parts.empty()) bodies.push_back(std::move(b));
		}
		LUA->Pop();
	}
	std::lock_guard lock(g_requestMutex);
	auto& queue = g_input.bodies;
	if (queue.size() >= 16) queue.erase(queue.begin());  // the worker is behind: keep the latest
	queue.emplace_back(time, std::move(bodies));
	return 0;
}

// AddImpulse(plane, x, y, depth, radius): a dent in the surface (bullets).
LUA_FUNCTION(Native_AddImpulse) {
	Input::Impulse im;
	const double plane = LUA->CheckNumber(1);
	if (!SurfaceLimits::InRange(plane, 1, SurfaceLimits::Planes)) return 0;
	im.plane = static_cast<int>(plane) - 1;
	const double x = LUA->CheckNumber(2);
	if (!SurfaceLimits::InRange(x, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate)) return 0;
	im.x = static_cast<float>(x);
	const double y = LUA->CheckNumber(3);
	if (!SurfaceLimits::InRange(y, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate)) return 0;
	im.y = static_cast<float>(y);
	const double depth = LUA->CheckNumber(4);
	if (!SurfaceLimits::InRange(depth, -1024, 1024)) return 0;
	im.depth = static_cast<float>(depth);
	const double radius = LUA->CheckNumber(5);
	if (!SurfaceLimits::InRange(radius, 0, 512)) return 0;
	im.radius = static_cast<float>(radius);
	std::lock_guard lock(g_requestMutex);
	if (g_input.impulses.size() < kMaxImpulses) g_input.impulses.push_back(im);
	return 0;
}

// SetWaves{ damping, strength, headMax, tau, maxTiles }: simulation settings (missing ones
// stay as they are).
LUA_FUNCTION(Native_SetWaves) {
	LUA->CheckType(1, Type::Table);
	const int top = LUA->Top();
	const char* failure = nullptr;
	try {
		auto damping = rawNumber(LUA, 1, "damping", 0, 16);
		auto strength = rawNumber(LUA, 1, "strength", 0, 16);
		auto head = rawNumber(LUA, 1, "headMax", 0, 256);
		auto tau = rawNumber(LUA, 1, "tau", 0.001, 60);
		auto tiles = rawNumber(LUA, 1, "maxTiles", 1, 2048);
		std::lock_guard lock(g_state);
		auto& settings = g_sim->settings;
		if (damping) settings.damping = static_cast<float>(*damping);
		if (strength) settings.strength = static_cast<float>(*strength);
		if (head) settings.headMax = static_cast<float>(*head);
		if (tau) settings.tau = static_cast<float>(*tau);
		if (tiles) settings.maxTiles = static_cast<int>(*tiles);
	} catch (const SurfaceRefusal& e) { failure = e.reason; }
	if (failure) { LUA->Pop(LUA->Top() - top); LUA->PushNil(); LUA->PushString(failure); return 2; }
	return 0;
}

// Update(now, ex, ey, ez, fx, fy, fz, cosView, cellsPerTile, vertexBudget, near, far)
// Asks the worker for an update from this view and returns the last finished update's
// vertices, tiles and milliseconds (worker time).
LUA_FUNCTION(Native_Update) {
	double now = LUA->CheckNumber(1);
	View v{};
	if (!SurfaceLimits::InRange(now, -1e12, 1e12)) return 0;
	float* fields[] = {&v.ex, &v.ey, &v.ez, &v.fx, &v.fy, &v.fz, &v.cosView};
	for (int i = 0; i < 7; ++i) {
		const double value = LUA->CheckNumber(2 + i);
		const double limit = i < 3 ? SurfaceLimits::Coordinate : 2.0;
		if (!SurfaceLimits::InRange(value, -limit, limit)) return 0;
		*fields[i] = static_cast<float>(value);
	}
	const double cells = LUA->CheckNumber(9), budget = LUA->CheckNumber(10);
	const double nearD = LUA->CheckNumber(11), farD = LUA->CheckNumber(12);
	if (!SurfaceLimits::InRange(cells, 2, 32) || !SurfaceLimits::InRange(budget, 0, 150000) ||
	    !SurfaceLimits::InRange(nearD, 0, SurfaceLimits::Coordinate) ||
	    !SurfaceLimits::InRange(farD, nearD, 2 * SurfaceLimits::Coordinate)) return 0;
	v.n = static_cast<int>(cells);
	v.budget = static_cast<int>(budget);
	v.nearD = static_cast<float>(nearD);
	v.farD = static_cast<float>(farD);
	{
		std::lock_guard lock(g_requestMutex);
		g_request = Request { g_generation, now, v };
	}
	g_requestCv.notify_one();
	Stats s;
	{
		std::lock_guard lock(g_statsMutex);
		s = g_published;
	}
	LUA->PushNumber(s.verts);
	LUA->PushNumber(s.tiles);
	LUA->PushNumber(s.ms);
	return 3;
}

// Flush(frameNumber): once per drawn frame, from the draw hook. Destroys meshes that
// have been out of use long enough and hands waiting work to the render thread.
// Returns false if the render queue cannot be used (the native core must then stop).
LUA_FUNCTION(Native_Flush) {
	const double supplied = LUA->CheckNumber(1);
	if (!SurfaceLimits::InRange(supplied, INT_MIN, INT_MAX)) { LUA->PushBool(false); return 1; }
	int frame = static_cast<int>(supplied);
	if (frame != g_lastFrame) {
		g_lastFrame = frame;
		++g_frames;
		reap();
	}
	const bool ok = (g_jobs.empty() || g_getContext || initMaterials()) && flushJobs();
	bool drained;
	{
		std::lock_guard lock(g_graveMutex);
		drained = g_jobs.empty() && g_graves.empty() && g_jobsRun.load() == g_jobsQueued.load();
	}
	LUA->PushBool(ok);
	LUA->PushBool(drained);
	return 2;
}

LUA_FUNCTION(Native_ClearRipples) {
	dropRequests();
	std::lock_guard state(g_state);
	clearRipples();
	publishStats();
	return 0;
}

LUA_FUNCTION(Native_Shutdown) {
	stopWorker();
	dropRequests();
	std::lock_guard state(g_state);
	destroyAll();
	return 0;
}

LUA_FUNCTION(Native_Stats) {
	Stats s;
	{
		std::lock_guard lock(g_statsMutex);
		s = g_published;
	}
	size_t graves;
	{
		std::lock_guard lock(g_graveMutex);
		graves = g_graves.size();
	}
	LUA->CreateTable();
	LUA->PushNumber(s.verts); LUA->SetField(-2, "verts");
	LUA->PushNumber(s.tiles); LUA->SetField(-2, "tiles");
	LUA->PushNumber(s.ms); LUA->SetField(-2, "ms");
	LUA->PushNumber(s.simTiles); LUA->SetField(-2, "simTiles");
	LUA->PushNumber(s.bodies); LUA->SetField(-2, "bodies");
	LUA->PushNumber(s.simMs); LUA->SetField(-2, "simMs");
	LUA->PushNumber(s.simSteps); LUA->SetField(-2, "simSteps");
	LUA->PushNumber(s.staticMeshes); LUA->SetField(-2, "staticMeshes");
	LUA->PushNumber(s.tilesTotal); LUA->SetField(-2, "tilesTotal");
	LUA->PushNumber(static_cast<double>(graves)); LUA->SetField(-2, "pendingDestroys");
	LUA->PushNumber(g_jobsQueued); LUA->SetField(-2, "jobsQueued");
	LUA->PushNumber(g_jobsRun); LUA->SetField(-2, "jobsRun");
	LUA->PushBool(g_jobThread != 0 && g_jobThread != g_luaThread); LUA->SetField(-2, "jobsOnRenderThread");
	return 1;
}

}  // namespace

GMOD_MODULE_OPEN() {
	void* verified = OptionalEngine::VerifiedMaterials();
	if (!verified) {
		LUA->ThrowError("rtxwater: engine line mismatch (cvar registration or VMaterialSystem080 table)");
		return 0;
	}
	if (g_owner) {
		if (g_owner != LUA) LUA->ThrowError("rtxwater: already open in another Lua state");
		return 0;
	}
	try { g_sim = std::make_unique<wave::Sim>(); }
	catch (const std::bad_alloc&) {}
	if (!g_sim) { LUA->ThrowError("rtxwater: cannot allocate simulation"); return 0; }
	g_materials = verified;
	g_getContext = nullptr;
	pinModule();
	g_luaThread = GetCurrentThreadId();
	LUA->PushSpecial(SPECIAL_GLOB);
	LUA->CreateTable();
	LUA->PushCFunction(Native_Init); LUA->SetField(-2, "Init");
	LUA->PushCFunction(Native_SetMaterial); LUA->SetField(-2, "SetMaterial");
	LUA->PushCFunction(Native_SetSurface); LUA->SetField(-2, "SetSurface");
	LUA->PushCFunction(Native_SetRepeat); LUA->SetField(-2, "SetRepeat");
	LUA->PushCFunction(Native_SetShape); LUA->SetField(-2, "SetShape");
	LUA->PushCFunction(Native_SetBodies); LUA->SetField(-2, "SetBodies");
	LUA->PushCFunction(Native_AddImpulse); LUA->SetField(-2, "AddImpulse");
	LUA->PushCFunction(Native_SetWaves); LUA->SetField(-2, "SetWaves");
	LUA->PushCFunction(Native_Update); LUA->SetField(-2, "Update");
	LUA->PushCFunction(Native_Flush); LUA->SetField(-2, "Flush");
	LUA->PushCFunction(Native_ClearRipples); LUA->SetField(-2, "ClearRipples");
	LUA->PushCFunction(Native_Shutdown); LUA->SetField(-2, "Shutdown");
	LUA->PushCFunction(Native_Stats); LUA->SetField(-2, "Stats");
	LUA->PushNumber(4); LUA->SetField(-2, "Version");
	LUA->SetField(-2, "RTXWaterNative");
	LUA->Pop();
	g_owner = LUA;
	return 0;
}

GMOD_MODULE_CLOSE() {
	if (g_owner != LUA) return 0;
	stopWorker();
	dropRequests();
	std::lock_guard state(g_state);
	destroyAll();
	g_sim.reset();
	g_owner = nullptr;
	g_getContext = nullptr;
	g_materials = nullptr;
	return 0;
}
