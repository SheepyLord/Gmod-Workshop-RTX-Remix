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
// * Under water the camera starts inside that material (Remix's camera medium), so the
//   surface seen from below refracts out of the water: Snell's window overhead, total
//   internal reflection past the critical angle.
//
// Geometry conventions match lua/rtx_water/cl_surface.lua: polygons are flat
// {x1, y1, x2, y2, ...} arrays, counter-clockwise seen from above; triangles are
// emitted clockwise (Remix API meshes treat clockwise as the front), so the surface
// faces up and rays enter the water volume through it.
//
// Threading: GMod renders on its own thread (mat_queue_mode -2) while Lua runs on the
// main thread. Remix API calls that emit device commands straight away (DestroyMesh,
// CreateMaterial, DestroyMaterial, SetCameraMediumMaterial) take no device lock, so
// calling them from Lua races the render thread's D3D9 calls and corrupts Remix's
// command stream.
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
#include "wavemesh.h"
#include "spray.h"
#include "plunge.h"
#include "cards.h"
#include "breath.h"
#include "runoff.h"
#include "swirl.h"
#include "water_feed.h"
#include "lua_input.h"

#include <algorithm>
#include <array>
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
constexpr float kAmpMin = 0.005f;    // wave height below which a simulated tile is drawn flat
constexpr int kMaxImpulses = 1024;   // queued between two updates at most...
constexpr double kMaxDented = 4e6;   // ...and of so many units of radius squared together: 250 blasts, or 0.1 s of work
constexpr int kMaxDropsIn = 2048;    // the same of drops from Lua, and of splashes
constexpr int kMaxBursts = 64;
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

void findFeed(HMODULE renderer);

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
	findFeed(d3d9);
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
bool g_ranHere = false;  // the last hand-over found no queue: the jobs ran on Lua's thread at once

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

// The context whose queue was found last, and the methods it was found by. Reading and comparing
// their code takes a dozen questions to Windows, each frame that has something to hand over: it is
// done anew for another context, another method in its table, and every few seconds.
struct FoundQueue {
	void* context = nullptr;
	const void* const* table = nullptr;
	const void *getter = nullptr, *append = nullptr, *runner = nullptr;
	char* queue = nullptr;
	int uses = 0;
};
FoundQueue g_found;  // the main thread's
constexpr int kFoundFor = 512;
bool stillFound(void* context) {
	if (!context || context != g_found.context || ++g_found.uses > kFoundFor) return false;
	const int append = OptionalEngine::IsClassic() ? WaterQueue::AppendClassicSlot : WaterQueue::AppendXSlot;
	const int runner = OptionalEngine::IsClassic() ? WaterQueue::RunnerClassicSlot : WaterQueue::RunnerXSlot;
	__try {
		const auto table = *static_cast<const void* const* const*>(context);
		return table == g_found.table && table[WaterQueue::QueueSlot] == g_found.getter && table[append] == g_found.append && table[runner] == g_found.runner;
	} __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
void keepFound(void* context, const void* const* slots, char* queue) {
	const bool classic = OptionalEngine::IsClassic();
	g_found = {};
	__try { g_found.table = *static_cast<const void* const* const*>(context); }
	__except (EXCEPTION_EXECUTE_HANDLER) { return; }
	g_found.context = context;
	g_found.getter = slots[WaterQueue::QueueSlot];
	g_found.append = slots[classic ? WaterQueue::AppendClassicSlot : WaterQueue::AppendXSlot];
	g_found.runner = slots[classic ? WaterQueue::RunnerClassicSlot : WaterQueue::RunnerXSlot];
	g_found.queue = queue;
}

// A context can change when the engine switches threading modes. Decode only the
// two witnessed getters. Calling an unknown method or running a job on an unknown thread is unsafe.
const char* g_refused = "";        // which question about the render queue was answered with no last (Stats().refused)
bool refuseQueue(const char* why) {
	g_refused = why;
	return false;
}
bool currentQueue(char*& queue) {
	queue = nullptr;
	if (!g_getContext) return refuseQueue("getter");
	void* context = renderContext();
	if (stillFound(context)) {
		queue = g_found.queue;
		return true;
	}
	g_found = {};
	const auto provider = GetModuleHandleW(L"materialsystem.dll");
	const void* slots[WaterQueue::RunnerXSlot + 1]{};
	if (!LiveVTable::ReadImageSlots(provider, context, slots)) return refuseQueue("context");
	const auto getter = slots[WaterQueue::QueueSlot];
	if (codeAt(provider, getter, WaterQueue::Immediate)) {
		keepFound(context, slots, nullptr);
		return true;
	}
	if (!codeAt(provider, getter, WaterQueue::Queued)) return refuseQueue("queue");
	using namespace WaterQueue;
	const bool verified = OptionalEngine::IsClassic()
		? linkedCode(provider, slots[AppendClassicSlot], AppendClassicSite, AppendCallClassic, AppendClassicBody, AppendClassic)
		  && linkedCode(provider, slots[RunnerClassicSlot], RunnerClassicSite, RunCallClassic, RunnerClassicBody, Runner)
		: linkedCode(provider, slots[AppendXSlot], AppendXSite, AppendCallX, AppendXBody, AppendX)
		  && linkedCode(provider, slots[RunnerXSlot], RunnerXSite, RunCallX, RunnerXBody, Runner);
	if (!verified) return refuseQueue("append or runner");
	queue = static_cast<char*>(context) + WaterQueue::QueueOffset;
	keepFound(context, slots, queue);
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
// Up to where the memory from `at` can be written, `size` bytes at most.
uintptr_t writableEnd(uintptr_t at, size_t size, void* allocation) {
	while (size) {
		MEMORY_BASIC_INFORMATION page{};
		if (!VirtualQuery(reinterpret_cast<void*>(at), &page, sizeof(page)) || page.State != MEM_COMMIT || page.AllocationBase != allocation ||
		    (page.Protect & PAGE_GUARD)) return at;
		const DWORD protection = page.Protect & 0xff;
		if (protection != PAGE_READWRITE && protection != PAGE_WRITECOPY &&
		    protection != PAGE_EXECUTE_READWRITE && protection != PAGE_EXECUTE_WRITECOPY) return at;
		const auto available = page.RegionSize - (at - reinterpret_cast<uintptr_t>(page.BaseAddress));
		if (available >= size) return at + size;
		size -= available;
		at += available;
	}
	return at;
}
bool writable(uintptr_t at, size_t size, void* allocation) { return writableEnd(at, size, allocation) == at + size; }

WaterArena::Known g_knownQueues;  // the main thread's: Flush
// A queue that has been proven is only looked at from both ends, its memory not asked for again: it
// is part of its context, and another context is another queue (currentQueue).
WaterArena::Space provenSpace(WaterArena::Header* live, uintptr_t end) {
	using namespace WaterArena;
	__try {
		const uintptr_t first = reinterpret_cast<uintptr_t>(live) + sizeof(Header), next = reinterpret_cast<uintptr_t>(live->cursor);
		const auto status = InspectEnds(*live, first, Capacity);
		return status == Space::Ready && next + sizeof(Node) > end ? Space::Invalid : status;
	} __except (EXCEPTION_EXECUTE_HANDLER) { return Space::Invalid; }
}
WaterArena::Space queueSpace(WaterArena::Header* live) {
	using namespace WaterArena;
	if (const uintptr_t end = g_knownQueues.proven(live)) {
		const auto status = provenSpace(live, end);
		if (status != Space::Invalid) return status;
	}
	const auto address = reinterpret_cast<uintptr_t>(live);
	MEMORY_BASIC_INFORMATION storage{};
	g_refused = "arena: memory";
	if (address % alignof(Header) || !VirtualQuery(live, &storage, sizeof(storage)) ||
	    !writable(address, sizeof(Header), storage.AllocationBase)) return Space::Invalid;
	__try {
		const uintptr_t first = address + sizeof(Header), next = reinterpret_cast<uintptr_t>(live->cursor);
		g_refused = "arena: cursor";
		if (next < first || next - first > Capacity) return Space::Invalid;
		const uintptr_t end = writableEnd(first, Capacity, storage.AllocationBase);
		if (end < next) return Space::Invalid;
		g_refused = "arena: links";
		const auto status = Inspect(*live, first, Capacity);
		g_knownQueues.walked(live, status != Space::Invalid, !live->head, end);
		if (status == Space::Invalid) return status;
		g_refused = "";
		// The engine asks Windows for more of the arena as it goes. Where it stands just at the end of what it has, in
		// the first picture that queues more than any before it, nothing is broken: the next picture takes our calls.
		return status == Space::Ready && end - next < sizeof(Node) ? Space::Full : status;
	} __except (EXCEPTION_EXECUTE_HANDLER) { return Space::Invalid; }
}

bool flushJobs() {
	if (g_jobs.empty()) return true;
	char* queue = nullptr;
	if (!currentQueue(queue)) return false;
	g_ranHere = !queue;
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

struct CellLayouts {
	std::unique_ptr<CellLayout> byLog2[6];
};

struct Tile {
	int gx = 0, gy = 0, plane = 0, block = 0;
	float x0 = 0, y0 = 0;
	std::vector<Poly> pieces;            // none for a full tile: its square is implied
	bool full = false;
	int squares = 0;                     // while the surface is prepared: faces covering the whole tile
	uint8_t detail = 0;                  // cells a side it is drawn with, 0: flat, in its block's mesh
	std::unique_ptr<CellLayouts> cells;  // by log2(n), made when the tile is first drawn with waves
};

struct Block {
	int plane = 0, region = 0;
	float z = 0;
	std::vector<int> tiles;
	remixapi_MeshHandle full = nullptr, part = nullptr;
	remixapi_PersistentInstanceHandle inst = 0;
	remixapi_MeshHandle shown = nullptr;
	int active = 0;
	bool dirty = false;
};

// Calm water in one piece: the blocks of kRegion x kRegion are drawn as one mesh, whose full
// tiles are merged across them, until a wave runs in one of them. A sea of 1,500 blocks at rest
// is some two dozen instances.
struct Region {
	std::vector<int> blocks;
	remixapi_MeshHandle whole = nullptr;
	remixapi_PersistentInstanceHandle inst = 0;
	int active = 0;                      // tiles drawn with waves in its blocks
	bool split = false;                  // its blocks are drawn one by one
	uint64_t calmSince = 0;              // GetTickCount64 when the last wave had gone
};
constexpr int kRegion = 8;               // blocks a side
constexpr uint64_t kCalmFor = 1500;      // ms without a wave before its blocks are one again

// Where the water lies. It never changes once made, so any thread may read the one it has got.
struct WaterMap {
	struct Plane {
		float z = 0;
		std::unordered_map<int64_t, int> tileAt;
	};
	std::vector<Plane> planes;
	std::vector<int> mask;                          // a tile: its nodes on the water (in masks), or -1: all
	std::vector<std::array<uint32_t, 8>> masks;     // a bit a node of 16 x 16
	bool wet(int tile, int i, int j) const {
		const int m = mask[tile], k = j * wave::kN + i;
		return m < 0 || (masks[m][k >> 5] >> (k & 31)) & 1;
	}
};

// The heights that are drawn now, for whoever asks from other threads: 17 x 17 nodes a tile.
struct DrawnHeights {
	std::unordered_map<int, int> place;             // tile -> its nodes in h
	std::vector<float> h;
	static constexpr int kSide = wave::kN + 1;
};

std::mutex g_readMutex;                             // guards the two pointers below, nothing else
std::shared_ptr<const WaterMap> g_map;
std::shared_ptr<const DrawnHeights> g_heights;
std::atomic<uint64_t> g_heightsAsked { 0 };         // GetTickCount64 when somebody last read heights
constexpr uint64_t kHeightsKept = 2000;             // ms: copies are made for this long after

// The water: owned by the worker while it updates, by the main thread (Lua) while it
// reshapes things; g_state guards it all.
std::mutex g_state;
std::vector<Tile> g_tiles;
std::vector<Block> g_blocks;
std::vector<Region> g_regions;
std::vector<float> g_planeZ;
std::vector<int> g_active;           // tiles drawn with waves
std::unique_ptr<wave::Sim> g_sim;
wave::Spray g_spray;
wave::Cards g_cards;                 // white water and air under it (Lua's Clouds)
wave::Runoff g_runoff;               // water that runs off bodies (Lua's Runoff)
wave::Breaths g_breaths;             // air let go under water (Lua's Clouds, kBreath)
wave::Swirls g_swirls;               // for the renderer's foam: kept only while there is any
wave::Plunges g_plunges;             // what falls in: a cloud and a ring of foam each
bool g_foams = false;                // foam is on, and the renderer takes it (the worker's)
std::atomic<uint32_t> g_foamPatches { 0 }, g_foamTiles { 0 };  // told to the renderer so far
float g_repeatInv = 1.0f / 256.0f;

remixapi_MaterialHandle g_material = nullptr;
uint64_t g_materialHash = 0;
// Water in the air has materials of its own: clear (the surface's colour, always the refraction
// of real water, or it could not be seen in a surface that hardly bends light) and white.
struct AirMaterial {
	remixapi_MaterialHandle handle = nullptr;
	uint64_t hash = 0;
};
AirMaterial g_clearMaterial, g_whiteMaterial, g_cutMaterial, g_bubbleMaterial, g_silverMaterial;
std::atomic<bool> g_pictures { false };  // the cards' pictures are there, and their materials are made
bool g_airWanted = false;            // Lua has asked for water in the air: it gets materials
remixapi_MaterialHandle g_cameraMedium = nullptr;  // what the camera was last put in (main thread)
remixapi_InstanceCategoryFlags g_categories = 0;
struct Shown {
	remixapi_MeshHandle mesh = nullptr;
	remixapi_PersistentInstanceHandle inst = 0;
};
Shown g_ripples, g_clearSpray, g_whiteSpray, g_cardSpray, g_cardAir, g_bubbles;
uint64_t g_drawnRevision = 0;        // the simulation's when the waves were last meshed

// Meshes waiting to be destroyed (filled under g_state, emptied by Flush).
struct Grave { uint64_t due; remixapi_MeshHandle mesh; };
std::mutex g_graveMutex;
std::vector<Grave> g_graves;
constexpr size_t kMostGraves = 20000;  // ... and no new surface before they are gone
std::atomic<uint64_t> g_frames { 0 };  // frames seen by Flush
std::atomic<int> g_unseen { 0 };       // updates that have made meshes since the last one
constexpr int kMostUnseen = 12;
int g_lastFrame = -1;

struct Stats {
	int verts = 0, tiles = 0, simTiles = 0, simSteps = 0, bodies = 0, staticMeshes = 0, tilesTotal = 0;
	int resting = 0, moving = 0, fine = 0, drops = 0, sheets = 0, sprayVerts = 0, meshes = 0;
	double ms = 0, simMs = 0, sprayMs = 0;
	bool flying = false, rest = true;
};
Stats g_stats;  // under g_state
std::mutex g_statsMutex;
Stats g_published;  // copy for the main thread, under g_statsMutex
std::vector<wave::BodyWater> g_bodyWater;  // under g_statsMutex
std::atomic<uint64_t> g_updates { 0 };     // finished ones
uint32_t g_landed[3] = {};                 // under g_statsMutex

void publishStats() {
	std::lock_guard lock(g_statsMutex);
	g_published = g_stats;
}
// What was said of the bodies in the water that was here before.
void forgetBodies() {
	std::lock_guard lock(g_statsMutex);
	g_bodyWater.clear();
	for (uint32_t& n : g_landed) n = 0;
}

int64_t key(int gx, int gy) { return static_cast<int64_t>((static_cast<uint64_t>(static_cast<uint32_t>(gx)) << 32) | static_cast<uint32_t>(gy)); }

int log2i(int n) { int k = 0; while ((1 << k) < n && k < 5) ++k; return k; }

const CellLayout& layout(Tile& t, int n) {
	if (!t.cells) t.cells = std::make_unique<CellLayouts>();
	auto& slot = t.cells->byLog2[log2i(n)];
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

using wave::MeshVertex;
static_assert(sizeof(MeshVertex) == sizeof(remixapi_HardcodedVertex) && offsetof(MeshVertex, normal) == offsetof(remixapi_HardcodedVertex, normal) &&
              offsetof(MeshVertex, texcoord) == offsetof(remixapi_HardcodedVertex, texcoord) && offsetof(MeshVertex, color) == offsetof(remixapi_HardcodedVertex, color) &&
              offsetof(MeshVertex, previous) == offsetof(remixapi_HardcodedVertex, _pad3), "laid out like the renderer's vertex");

WaterFeed g_feed;  // the renderer's exports for water, if it has them

// What the simulation tells while it steps goes to the water in the air and to the eddies.
struct Listeners : wave::StepHook {
	Listeners() { crestSpeed = g_spray.crestSpeed; }
	void body(const wave::BodyStep& step) override {
		g_spray.body(step);
		if (g_foams) g_swirls.body(step);
	}
	void crest(int plane, float x, float y, float z, float height, float speed, double time, float dt) override { g_spray.crest(plane, x, y, z, height, speed, time, dt); }
};
void findFeed(HMODULE renderer) { g_feed.find(renderer); }

// Memory that is kept from one mesh to the next, and not cleared for it.
template<class T>
struct Buffer {
	T* data = nullptr;
	size_t room = 0;
	Buffer() = default;
	Buffer(const Buffer&) = delete;
	Buffer& operator=(const Buffer&) = delete;
	~Buffer() { _aligned_free(data); }
	T* ensure(size_t count) {
		if (count > room) {
			_aligned_free(data);
			data = nullptr;
			room = 0;
			const size_t want = count + count / 4 + 1024;
			data = static_cast<T*>(_aligned_malloc(want * sizeof(T), 64));
			if (!data) throw std::bad_alloc();
			room = want;
		}
		return data;
	}
};

remixapi_MeshHandle createMesh(const MeshVertex* v, size_t vertices, const uint32_t* idx, size_t indices, remixapi_MaterialHandle material, bool moving = false) {
	if (!g_apiOk || !material || !vertices || !indices) return nullptr;
	remixapi_MeshInfoSurfaceTriangles surf {};
	surf.vertices_values = reinterpret_cast<const remixapi_HardcodedVertex*>(v);
	surf.vertices_count = vertices;
	surf.indices_values = idx;
	surf.indices_count = indices;
	surf.skinning_hasvalue = 0;
	surf.material = material;
	remixapi_MeshInfo info {};
	info.sType = REMIXAPI_STRUCT_TYPE_MESH_INFO;
	info.hash = nextHash();
	info.surfaces_values = &surf;
	info.surfaces_count = 1;
	remixapi_MeshHandle h = nullptr;
	++g_stats.meshes;
	if (moving && g_feed.createMovingMesh) {
		void* made = nullptr;
		if (g_feed.createMovingMesh(&info, &made) == RTXWATER_OK) return static_cast<remixapi_MeshHandle>(made);
	}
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

// Whether a new number given to Flush may count as a frame: a script can count faster than pictures
// are made, and a mesh must not go while it is shown or before it is made. The render thread is one
// picture behind at most, so with more than one hand-over under way nothing new has been drawn. While
// meshes wait to go, every counted frame hands something over. What was handed over and has not run
// for a second is no longer waited for. Without a queue half a millisecond must have passed, unless
// the water is shut down and nothing of it is shown.
bool pictureMade(LONGLONG now, LONGLONG second) {
	static LONGLONG counted = 0;
	static int lost = 0;
	const int waiting = g_jobsQueued - g_jobsRun;
	lost = std::min(lost, waiting);
	if (now - counted > second) lost = std::max(waiting - 1, 0);
	else if (g_ranHere ? g_material && now - counted < second / 2000 : waiting - lost > 1) return false;
	counted = now;
	std::lock_guard lock(g_graveMutex);
	if (g_jobs.empty() && !g_graves.empty()) onRenderThread([] {});
	return true;
}

remixapi_InstanceInfo instanceInfo(remixapi_MeshHandle mesh, remixapi_InstanceCategoryFlags categories) {
	remixapi_InstanceInfo info {};
	info.sType = REMIXAPI_STRUCT_TYPE_INSTANCE_INFO;
	info.categoryFlags = categories;
	info.mesh = mesh;
	info.transform.matrix[0][0] = info.transform.matrix[1][1] = info.transform.matrix[2][2] = 1.0f;
	info.doubleSided = 1;
	return info;
}

// Point a persistent instance at a mesh, creating or destroying it as needed.
void showMesh(remixapi_PersistentInstanceHandle& inst, remixapi_MeshHandle mesh, remixapi_InstanceCategoryFlags categories) {
	if (!mesh) {
		if (inst) { g_destroyInst(inst); inst = 0; }
		return;
	}
	remixapi_InstanceInfo info = instanceInfo(mesh, categories);
	if (inst) g_updateInst(inst, &info);
	else g_createInst(&info, &inst);
}
void showMesh(remixapi_PersistentInstanceHandle& inst, remixapi_MeshHandle mesh) { showMesh(inst, mesh, g_categories); }

void hide(Shown& s) {
	if (s.inst && g_apiOk) g_destroyInst(s.inst);
	s.inst = 0;
	bury(s.mesh);
	s.mesh = nullptr;
}

// What changes on the screen in one go: every mesh is made first, then all of them are shown one
// after another, so that no picture falls between a block that has lost a tile and the waves
// that have got it.
struct Change {
	remixapi_PersistentInstanceHandle* inst;
	remixapi_MeshHandle mesh;
	remixapi_InstanceCategoryFlags categories;
	remixapi_MeshHandle old;
};
std::vector<Change> g_changes;

void change(Shown& s, remixapi_MeshHandle mesh, remixapi_InstanceCategoryFlags categories) {
	if (!mesh && !s.inst && !s.mesh) return;
	g_changes.push_back({ &s.inst, mesh, categories, s.mesh });
	s.mesh = mesh;
}

void showChanges() {
	for (const Change& c : g_changes) showMesh(*c.inst, c.mesh, c.categories);
	for (const Change& c : g_changes) bury(c.old);
	g_changes.clear();
}

struct FlatGeometry {
	std::vector<MeshVertex> vertices;
	std::vector<uint32_t> indices;
};

int originOf(int g, int side) { return static_cast<int>(std::floor(g / static_cast<float>(side))) * side; }

// The flat surface of some blocks within a square of `side` tiles: their full tiles merged into
// rectangles (open water is one quad), the rest as their pieces; with skipActive, without the
// tiles drawn with waves.
FlatGeometry flatGeometry(const std::vector<const Block*>& blocks, int side, const std::vector<Tile>& tiles, float repeatInv, bool skipActive) {
	FlatGeometry geometry;
	if (blocks.empty() || blocks.front()->tiles.empty()) return geometry;
	auto& v = geometry.vertices;
	auto& idx = geometry.indices;
	const float z = blocks.front()->z;
	auto polygon = [&](const float* p, uint32_t m) {
		uint32_t base = static_cast<uint32_t>(v.size());
		for (uint32_t k = 0; k < m; ++k)
			v.push_back(MeshVertex { { p[2 * k], p[2 * k + 1], z }, { 0, 0, 1 }, { p[2 * k] * repeatInv, p[2 * k + 1] * repeatInv }, 0xFFFFFFFFu, {}, {}, 0 });
		for (uint32_t k = 1; k + 1 < m; ++k) {  // fan, reversed: clockwise from above
			idx.push_back(base);
			idx.push_back(base + k + 1);
			idx.push_back(base + k);
		}
	};
	const Tile& first = tiles[blocks.front()->tiles.front()];
	const int bx = originOf(first.gx, side), by = originOf(first.gy, side);
	std::vector<uint8_t> open(static_cast<size_t>(side) * side, 0);  // full tiles that are in no rectangle yet
	const auto at = [&](int i, int j) -> uint8_t& { return open[static_cast<size_t>(j) * side + i]; };
	for (const Block* b : blocks)
		for (int ti : b->tiles) {
			const Tile& t = tiles[ti];
			if (skipActive && t.detail) continue;
			const int i = t.gx - bx, j = t.gy - by;
			if (t.full && i >= 0 && j >= 0 && i < side && j < side) {
				at(i, j) = 1;
				continue;
			}
			for (const Poly& p : t.pieces) polygon(p.data(), static_cast<uint32_t>(p.size() / 2));
		}
	for (int j = 0; j < side; ++j)
		for (int i = 0; i < side; ++i) {
			if (!at(i, j)) continue;
			int w = 1, h = 1;
			while (i + w < side && at(i + w, j)) ++w;
			for (bool grow = true; grow && j + h < side;) {
				for (int k = 0; k < w && grow; ++k) grow = at(i + k, j + h) != 0;
				if (grow) ++h;
			}
			for (int y = 0; y < h; ++y)
				for (int x = 0; x < w; ++x) at(i + x, j + y) = 0;
			const float x0 = (bx + i) * kTile, y0 = (by + j) * kTile, x1 = x0 + w * kTile, y1 = y0 + h * kTile;
			const float quad[8] = { x0, y0, x1, y0, x1, y1, x0, y1 };  // counter-clockwise from above
			polygon(quad, 4);
		}
	return geometry;
}

remixapi_MeshHandle flatMesh(const FlatGeometry& geometry) {
	return createMesh(geometry.vertices.data(), geometry.vertices.size(), geometry.indices.data(), geometry.indices.size(), g_material);
}
remixapi_MeshHandle flatBlockMesh(const Block& b, bool skipActive) { return flatMesh(flatGeometry({ &b }, kBlock, g_tiles, g_repeatInv, skipActive)); }
FlatGeometry regionGeometry(const Region& r, const std::vector<Block>& blocks, const std::vector<Tile>& tiles, float repeatInv) {
	std::vector<const Block*> all;
	all.reserve(r.blocks.size());
	for (int b : r.blocks) all.push_back(&blocks[b]);
	return flatGeometry(all, kRegion * kBlock, tiles, repeatInv, false);
}

void destroyStatic(std::vector<Block>& blocks = g_blocks, std::vector<Region>& regions = g_regions) {
	for (Block& b : blocks) {
		if (b.inst && g_apiOk) g_destroyInst(b.inst);
		b.inst = 0;
		bury(b.full);
		bury(b.part);
		b.full = b.part = b.shown = nullptr;
	}
	for (Region& r : regions) {
		if (r.inst && g_apiOk) g_destroyInst(r.inst);
		r.inst = 0;
		bury(r.whole);
		r.whole = nullptr;
		r.split = false;
	}
}

// The mesh a block is drawn with while its region is split.
void refreshBlock(Block& b) {
	const remixapi_MeshHandle old = b.part;
	b.part = b.active > 0 ? flatBlockMesh(b, true) : nullptr;
	if (!b.active && !b.full) b.full = flatBlockMesh(b, false);
	b.shown = b.active > 0 ? b.part : b.full;
	b.dirty = false;
	g_changes.push_back({ &b.inst, b.shown, g_categories, old });
}

// Blocks with waves, or without them again, are drawn anew; a region that a wave enters comes
// apart into its blocks, and one that has been calm for a while is one piece again. Returns
// whether anything changes.
bool refreshRegions() {
	bool any = false;
	const uint64_t now = GetTickCount64();
	for (Region& r : g_regions) {
		if (r.active > 0) r.calmSince = now;
		if (!r.split && !r.active) continue;
		any = true;
		if (!r.split) {
			r.split = true;
			for (int b : r.blocks) refreshBlock(g_blocks[b]);
			g_changes.push_back({ &r.inst, nullptr, g_categories, nullptr });
		} else if (!r.active && now - r.calmSince > kCalmFor) {
			r.split = false;
			g_changes.push_back({ &r.inst, r.whole, g_categories, nullptr });
			for (int i : r.blocks) {
				Block& b = g_blocks[i];
				g_changes.push_back({ &b.inst, nullptr, g_categories, b.part });
				b.part = b.shown = nullptr;
				b.dirty = false;
			}
		} else {
			for (int b : r.blocks)
				if (g_blocks[b].dirty) refreshBlock(g_blocks[b]);
		}
	}
	int shown = 0;
	for (const Region& r : g_regions) shown += r.split ? static_cast<int>(r.blocks.size()) : 1;
	g_stats.staticMeshes = shown;
	return any;
}

void buildStatic() {
	destroyStatic();
	for (Region& r : g_regions) {
		r.whole = flatMesh(regionGeometry(r, g_blocks, g_tiles, g_repeatInv));
		if (!r.active && r.whole) showMesh(r.inst, r.whole);
	}
	refreshRegions();
	showChanges();
	g_drawnRevision = 0;
}

void refreshInstances() {
	for (Region& r : g_regions)
		if (r.inst && !r.split) showMesh(r.inst, r.whole);
	for (Block& b : g_blocks)
		if (b.inst && b.shown) showMesh(b.inst, b.shown);
	for (Shown* s : { &g_ripples, &g_clearSpray })
		if (s->inst && s->mesh) showMesh(s->inst, s->mesh);
}

// Puts the camera inside a translucent material from the next frame on, or outside any
// (nullptr). Remix copies the material's values when it is called. The call goes out with
// the material's jobs, so destroyAll drops it with a material that never reached the render
// thread; clearing it goes out on its own.
void setCameraMedium(remixapi_MaterialHandle m) {
	g_cameraMedium = m;
	if (!g_apiOk || !g_api.SetCameraMediumMaterial) return;
	onRenderThread([m] {
		remixapi_CameraMediumInfo info {};
		info.sType = REMIXAPI_STRUCT_TYPE_CAMERA_MEDIUM_INFO;
		info.medium = m;
		g_api.SetCameraMediumMaterial(&info);
	}, m ? g_materialHash : 0);
}

// ---------------------------------------------------------------- waves

struct View { float ex, ey, ez, fx, fy, fz, cosView; int n; int budget; float nearD, farD; };

std::vector<int> g_simTiles;

// The simulated tiles with waves to see, near the camera and roughly in view, each with the
// detail it gets. None is left out for the budget: detail goes down instead. A tile at rest (a
// boat's dry inside) stays while the player turns, so that nothing has to be made anew.
void chooseTiles(const View& v, std::vector<wave::Wanted>& out) {
	out.clear();
	g_sim->simulatedTiles(g_simTiles);
	for (int ti : g_simTiles) {
		const Tile& t = g_tiles[ti];
		const float amp = std::max(g_sim->amplitude(ti), g_sim->fineAmplitude(ti));
		if (amp < (t.detail ? kAmpMin * 0.6f : kAmpMin)) continue;  // hysteresis
		const float dx = t.x0 + kTile * 0.5f - v.ex, dy = t.y0 + kTile * 0.5f - v.ey, dz = g_planeZ[t.plane] - v.ez;
		const float d = std::sqrt(dx * dx + dy * dy + dz * dz);
		if (d >= v.farD) continue;
		if (!g_sim->resting(ti) && d > kTile * 2 && dx * v.fx + dy * v.fy + dz * v.fz <= v.cosView * d) continue;
		wave::Wanted w;
		w.tile = ti;
		w.distance = d;
		w.weight = (amp + 0.02f) / (d + 150);
		w.had = t.detail;
		w.high = amp;
		w.fine = g_sim->fineAmplitude(ti) > 0.02f;
		out.push_back(w);
	}
	wave::shareDetail(out, v.n, static_cast<size_t>(std::max(v.budget, 0)), v.nearD, [](int ti, int n) {
		// (a tile on the shore has some more; its cells are not worked out just to count them)
		const Tile& t = g_tiles[ti];
		const size_t whole = static_cast<size_t>(n + 1) * (n + 1);
		if (t.full) return whole;
		const CellLayout* c = t.cells ? t.cells->byLog2[log2i(n)].get() : nullptr;
		return whole + (c ? static_cast<size_t>(c->partVerts) : whole / 3);
	});
}

// The tiles in `list` are drawn with waves from now on, with the detail they got; blocks whose
// set of such tiles changed get a flat mesh without them. False when nothing is different.
bool setActive(const std::vector<wave::Wanted>& list) {
	bool different = list.size() != g_active.size();
	std::vector<uint8_t> had;
	had.reserve(g_active.size());
	for (int ti : g_active) {
		had.push_back(g_tiles[ti].detail);
		g_tiles[ti].detail = 0;
	}
	for (const wave::Wanted& w : list) g_tiles[w.tile].detail = static_cast<uint8_t>(w.n);
	for (size_t i = 0; i < g_active.size(); ++i) {
		const Tile& t = g_tiles[g_active[i]];
		different |= t.detail != had[i];
		if (t.detail) continue;
		Block& b = g_blocks[t.block];
		--b.active;
		--g_regions[b.region].active;
		b.dirty = true;
	}
	std::unordered_map<int, size_t> place;
	place.reserve(g_active.size() * 2);
	for (size_t i = 0; i < g_active.size(); ++i) place.emplace(g_active[i], i);
	g_active.clear();
	for (const wave::Wanted& w : list) {
		if (!w.n) continue;
		g_active.push_back(w.tile);
		if (place.count(w.tile)) continue;
		Block& b = g_blocks[g_tiles[w.tile].block];
		++b.active;
		++g_regions[b.region].active;
		b.dirty = true;
		different = true;
	}
	refreshRegions();
	return different;
}

Buffer<MeshVertex> g_rv;
Buffer<uint32_t> g_ri;

// What the renderer is told of a wave tile: 16 x 16 heights as they are drawn, and white water.
struct Fed {
	int tile;
	float h[RTXWATER_TILE_NODE_COUNT];
	uint8_t foam[RTXWATER_TILE_NODE_COUNT];
	bool foams;
	int fine;                 // which of g_fedFine, or -1
};
std::vector<Fed> g_fed;
std::vector<std::array<float, RTXWATER_FINE_NODE_COUNT>> g_fedFine;
bool g_fedWaves = false;      // the renderer has some
float g_fedX = 0, g_fedY = 0; // the eye when it was told last
constexpr float kFedReach = 1024.0f;

bool nearEye(const Tile& t, const View& v) {
	const float dx = std::max({ t.x0 - v.ex, 0.0f, v.ex - t.x0 - kTile }), dy = std::max({ t.y0 - v.ey, 0.0f, v.ey - t.y0 - kTile });
	return dx < kFedReach && dy < kFedReach;
}

// One mesh of every tile drawn with waves, and what else is said of them.
remixapi_MeshHandle buildRipples(const View& view, bool feed, DrawnHeights* heights) {
	size_t vertices = 0, indices = 0;
	for (int ti : g_active) {
		Tile& t = g_tiles[ti];
		const size_t n = t.detail;
		vertices += (n + 1) * (n + 1);
		indices += n * n * 6;
		if (t.full) continue;
		const CellLayout& c = layout(t, t.detail);
		vertices += static_cast<size_t>(c.partVerts);
		indices += static_cast<size_t>(c.partTris) * 3;
	}
	g_stats.verts = static_cast<int>(vertices);
	if (!vertices) return nullptr;
	MeshVertex* rv = g_rv.ensure(vertices);
	uint32_t* ri = g_ri.ensure(indices);
	static wave::Nodes q;
	alignas(64) static float cells[wave::Sim::kPadRows * wave::Sim::kPadStride + 64];
	alignas(64) static float fine[wave::Sim::kFineRows * wave::Sim::kFineStride];
	size_t at = 0, ia = 0;
	const auto& planes = g_map->planes;
	for (int ti : g_active) {
		Tile& t = g_tiles[ti];
		const int n = t.detail;
		const float z = g_planeZ[t.plane];
		uint8_t around[9];
		const bool isFine = n == wave::kFinest && g_sim->fine(ti);
		bool shown[9];  // tiles whose fine waves are drawn, or that have no water
		for (int k = 0; k < 9; ++k) {
			const auto& tileAt = planes[t.plane].tileAt;
			const auto it = k == 4 ? tileAt.end() : tileAt.find(key(t.gx + k % 3 - 1, t.gy + k / 3 - 1));
			around[k] = k == 4 ? t.detail : (it == tileAt.end() ? wave::kNoWater : g_tiles[it->second].detail);
			shown[k] = k == 4 || it == tileAt.end() || (around[k] == wave::kFinest && isFine && g_sim->fine(it->second));
		}
		g_sim->drawnCells(ti, cells);
		wave::runOut(cells, around);
		if (isFine) {
			g_sim->fineCells(ti, fine);
			wave::runOutFine(fine, shown);
		}
		// (all that goes by the drawn surface, the renderer's light and Lua's Heights, sees the same)
		wave::passEye(cells, isFine ? fine : nullptr, wave::EyeAt { view.ex - t.x0, view.ey - t.y0, view.ez - z });
		wave::meshNodes(cells, isFine ? fine : nullptr, around, n, q);
		const uint32_t base = static_cast<uint32_t>(at);
		wave::meshVertices(q, t.x0, t.y0, z, g_repeatInv, rv + at);
		at += static_cast<size_t>(n + 1) * (n + 1);
		const float* cell = cells + wave::Sim::kMargin * wave::Sim::kPadStride + wave::Sim::kMargin;
		if (feed && nearEye(t, view)) {
			Fed& f = g_fed.emplace_back();
			f.tile = ti;
			f.foams = false;
			f.fine = -1;
			if (isFine && g_fedFine.size() < RTXWATER_MAX_FINE_TILES) {
				f.fine = static_cast<int>(g_fedFine.size());
				auto& a = g_fedFine.emplace_back();
				static_assert(RTXWATER_FINE_NODES == wave::kFinest);
				for (uint32_t j = 0; j < RTXWATER_FINE_NODES; ++j) std::memcpy(a.data() + j * RTXWATER_FINE_NODES, q.h + j * wave::Nodes::kRow, sizeof(float) * RTXWATER_FINE_NODES);
			}
			for (int j = 0; j < wave::kN; ++j) std::memcpy(f.h + j * wave::kN, cell + j * wave::Sim::kPadStride, sizeof(float) * wave::kN);
		}
		if (heights) {
			heights->place.emplace(ti, static_cast<int>(heights->h.size()));
			for (int j = 0; j <= wave::kN; ++j) heights->h.insert(heights->h.end(), cell + j * wave::Sim::kPadStride, cell + j * wave::Sim::kPadStride + wave::kN + 1);
		}
		if (t.full) {
			wave::meshIndices(n, base, ri + ia);
			ia += static_cast<size_t>(n) * n * 6;
			continue;
		}
		const CellLayout& c = layout(t, n);
		const int row = n + 1;
		for (int j = 0; j < n; ++j)
			for (int i = 0; i < n; ++i) {
				if (!c.full[static_cast<size_t>(j) * n + i]) continue;
				const uint32_t a = base + j * row + i, b = a + 1, cc = a + row, d = cc + 1;
				// clockwise from above: (a, c, d) and (a, d, b)
				ri[ia++] = a; ri[ia++] = cc; ri[ia++] = d;
				ri[ia++] = a; ri[ia++] = d; ri[ia++] = b;
			}
		// edge cells: clipped polygons, heights and normals interpolated from the nodes
		const float cs = kTile / n;
		for (const auto& part : c.parts)
			for (const Poly& p : part.polys) {
				const uint32_t pb = static_cast<uint32_t>(at), m = static_cast<uint32_t>(p.size() / 2);
				for (uint32_t k = 0; k < m; ++k) {
					const float x = p[2 * k], y = p[2 * k + 1];
					const float fx = std::clamp((x - t.x0) / cs - part.i, 0.0f, 1.0f), fy = std::clamp((y - t.y0) / cs - part.j, 0.0f, 1.0f);
					const size_t a = static_cast<size_t>(part.j) * wave::Nodes::kRow + part.i, b = a + 1, cc = a + wave::Nodes::kRow, d = cc + 1;
					const float w00 = (1 - fx) * (1 - fy), w10 = fx * (1 - fy), w01 = (1 - fx) * fy, w11 = fx * fy;
					const auto mixed = [&](const float* f) { return f[a] * w00 + f[b] * w10 + f[cc] * w01 + f[d] * w11; };
					const float nx = mixed(q.nx), ny = mixed(q.ny), nz = mixed(q.nz), l = 1.0f / std::sqrt(nx * nx + ny * ny + nz * nz);
					rv[at++] = MeshVertex { { x, y, z + mixed(q.h) }, { nx * l, ny * l, nz * l }, { x * g_repeatInv, y * g_repeatInv }, 0xFFFFFFFFu, {}, {}, 0 };
				}
				for (uint32_t k = 1; k + 1 < m; ++k) {
					ri[ia++] = pb;
					ri[ia++] = pb + k + 1;
					ri[ia++] = pb + k;
				}
			}
	}
	return createMesh(rv, at, ri, ia, g_material);
}

// Where the water lies, for the renderer.
void feedSurface() {
	if (!g_feed.knowsWater()) return;
	rtxwater_Surface s {};
	s.structSize = sizeof(s);
	std::vector<rtxwater_SurfaceTile> tiles;
	if (g_map && g_material && !g_tiles.empty()) {
		tiles.reserve(g_tiles.size());
		for (size_t i = 0; i < g_tiles.size(); ++i)
			tiles.push_back({ g_tiles[i].gx, g_tiles[i].gy, static_cast<uint32_t>(g_tiles[i].plane), g_map->mask[i] < 0 ? RTXWATER_FULL_TILE : static_cast<uint32_t>(g_map->mask[i]) });
		s.planeCount = static_cast<uint32_t>(g_planeZ.size());
		s.planes = g_planeZ.data();
		s.tileCount = static_cast<uint32_t>(tiles.size());
		s.tiles = tiles.data();
		s.maskCount = static_cast<uint32_t>(g_map->masks.size());
		s.masks = g_map->masks.empty() ? nullptr : g_map->masks.front().data();
	}
	g_feed.setSurface(&s);
	g_fedWaves = false;
}

// The waves near the eye and the white water made since the last call.
void feedWaves(const View& view) {
	std::vector<int> foaming;
	g_sim->foamTiles(foaming);
	for (int ti : foaming) {
		const float* foam = g_sim->foam(ti);
		if (nearEye(g_tiles[ti], view)) {
			auto it = std::find_if(g_fed.begin(), g_fed.end(), [ti](const Fed& f) { return f.tile == ti; });
			if (it == g_fed.end()) {
				g_fed.emplace_back();
				it = g_fed.end() - 1;
				it->tile = ti;
				it->fine = -1;
				std::memset(it->h, 0, sizeof it->h);
			}
			it->foams = true;
			++g_foamTiles;
			for (int k = 0; k < static_cast<int>(RTXWATER_TILE_NODE_COUNT); ++k) it->foam[k] = static_cast<uint8_t>(std::min(foam[k] * 255.0f + 0.5f, 255.0f));
		}
		g_sim->takeFoam(ti);
	}
	if (g_fed.empty() && !g_fedWaves) return;
	std::vector<rtxwater_WaveTile> tiles;
	tiles.reserve(g_fed.size());
	std::vector<std::array<float, 2 * RTXWATER_TILE_NODE_COUNT>> flows;
	flows.reserve(g_swirls.any() ? g_fed.size() : 0);
	for (const Fed& f : g_fed) {
		const Tile& t = g_tiles[f.tile];
		rtxwater_WaveTile w {};
		w.gx = t.gx;
		w.gy = t.gy;
		w.z = g_planeZ[t.plane];
		w.heights = f.h;
		w.foam = f.foams ? f.foam : nullptr;
		w.fine = f.fine >= 0 ? g_fedFine[f.fine].data() : nullptr;
		if (g_swirls.any() && g_swirls.reaches(t.plane, t.x0, t.y0)) {
			g_swirls.sample(t.plane, t.x0, t.y0, flows.emplace_back().data());
			w.flow = flows.back().data();
		}
		tiles.push_back(w);
	}
	rtxwater_Waves waves {};
	waves.structSize = sizeof(waves);
	waves.tileSize = sizeof(rtxwater_WaveTile);
	waves.tileCount = static_cast<uint32_t>(std::min<size_t>(tiles.size(), RTXWATER_MAX_WAVE_TILES));
	waves.tiles = tiles.data();
	g_feed.setWaves(&waves);
	g_fedWaves = !tiles.empty();
	g_fedX = view.ex;
	g_fedY = view.ey;
}

void clearRipples() {
	g_sim->clear();
	g_spray.clear();
	g_swirls.clear();
	g_plunges.clear();
	setActive({});
	change(g_ripples, nullptr, 0);
	change(g_clearSpray, nullptr, 0);
	change(g_whiteSpray, nullptr, 0);
	g_cards.clear();
	g_runoff.clear();
	change(g_cardSpray, nullptr, 0);
	change(g_cardAir, nullptr, 0);
	g_breaths.clear();
	change(g_bubbles, nullptr, 0);
	if (g_apiOk) showChanges();
	g_changes.clear();
	g_fed.clear();
	g_fedFine.clear();
	if (g_fedWaves && g_feed.knowsWater()) feedWaves(View {});
	std::lock_guard lock(g_readMutex);
	g_heights.reset();
}

// A material goes with the render thread's jobs; one that never got there needs no destroying.
void dropMaterial(remixapi_MaterialHandle handle, uint64_t hash) {
	if (!handle || !g_apiOk) return;
	const bool unsubmitted = std::any_of(g_jobs.begin(), g_jobs.end(), [hash](const PendingJob& j) { return j.material == hash && j.firstMaterial; });
	g_jobs.erase(std::remove_if(g_jobs.begin(), g_jobs.end(), [hash](const PendingJob& j) { return j.material == hash; }), g_jobs.end());
	if (!unsubmitted) onRenderThread([handle] { g_api.DestroyMaterial(handle); });
}

void destroyAll() {
	hide(g_ripples);
	hide(g_clearSpray);
	hide(g_whiteSpray);
	hide(g_cardSpray);
	hide(g_cardAir);
	hide(g_bubbles);
	g_breaths.clear();
	g_cards.clear();
	g_runoff.clear();
	destroyStatic();
	if (g_cameraMedium) setCameraMedium(nullptr);  // out of the water before it goes
	dropMaterial(g_material, g_materialHash);
	dropMaterial(g_clearMaterial.handle, g_clearMaterial.hash);
	dropMaterial(g_whiteMaterial.handle, g_whiteMaterial.hash);
	dropMaterial(g_cutMaterial.handle, g_cutMaterial.hash);
	dropMaterial(g_bubbleMaterial.handle, g_bubbleMaterial.hash);
	dropMaterial(g_silverMaterial.handle, g_silverMaterial.hash);
	g_material = nullptr;
	g_materialHash = 0;
	g_clearMaterial = g_whiteMaterial = g_cutMaterial = g_bubbleMaterial = g_silverMaterial = {};
	g_pictures = false;
	g_planeZ.clear();
	g_tiles.clear();
	g_blocks.clear();
	g_regions.clear();
	g_active.clear();
	g_changes.clear();
	g_fed.clear();
	g_fedFine.clear();
	g_sim->setSurface({}, {});
	g_spray.setPlanes({});
	g_plunges.clear();
	{
		std::lock_guard lock(g_readMutex);
		g_map.reset();
		g_heights.reset();
	}
	if (g_apiOk) feedSurface();
	g_stats = Stats {};
	publishStats();
	forgetBodies();
}

// ---------------------------------------------------------------- worker

uint64_t g_generation = 0;  // changed under both request and state locks
struct Request {
	uint64_t generation;
	double now;
	View view;
};

// What Lua sent since the last update: shapes, body samples (each a snapshot of all bodies),
// impulses, and water for the air.
struct Input {
	struct ShapeInput { int key; std::vector<std::vector<float>> parts; };
	std::vector<ShapeInput> shapes;
	std::vector<std::pair<double, std::vector<wave::BodyInput>>> bodies;
	struct Impulse { int plane; float x, y, depth, radius; };
	std::vector<Impulse> impulses;
	double dented = 0;                // the sum of their radii squared: what they cost
	struct Drops { int plane; int count; std::vector<float> flat; };
	std::vector<Drops> drops;
	size_t dropCount = 0;
	std::vector<std::pair<int, wave::Burst>> bursts;
	std::vector<std::pair<int, wave::Cloud>> clouds;
	struct Feet { int plane; double at; std::vector<wave::Foot> list; };
	std::vector<Feet> feet;
	bool empty() const { return shapes.empty() && bodies.empty() && impulses.empty() && drops.empty() && bursts.empty() && clouds.empty() && feet.empty(); }
	// A shape is sent once for as long as Lua lives: it stays when the rest is forgotten.
	void forget() {
		bodies.clear();
		impulses.clear();
		dented = 0;
		drops.clear();
		dropCount = 0;
		bursts.clear();
		clouds.clear();
		feet.clear();
	}
};

std::mutex g_requestMutex;  // the request and the input gathered since the last update
std::condition_variable g_requestCv;
std::optional<Request> g_request;  // the latest view: an update still running skips the ones in between
Input g_input;
// Bodies throw no water until Lua has said so (SetSpray): an add-on that does not know of it
// draws its own.
wave::SpraySettings quietSpray() {
	wave::SpraySettings s;
	s.bodies = false;
	return s;
}
wave::SpraySettings g_spraySettings = quietSpray();  // under g_requestMutex
std::atomic<int> g_dropRoom { 0 };    // how many more drops the air takes, about
bool g_quit = false;
// never destroyed: a joinable std::thread left at process exit would call std::terminate
std::thread* g_worker = nullptr;

// What fell into the water: rings the renderer draws, finer than the grid; without them, and for
// the largest drops, dents in the grid. It leaves no foam: hundreds of small flecks are no foam but dirt.
void landWater(const View& view) {
	if (g_spray.landings.empty()) return;
	const bool rings = g_feed.addDrops != nullptr;
	std::vector<rtxwater_Drop> told;
	int dents = 0;
	for (const wave::Landing& l : g_spray.landings) {
		const float dx = l.x - view.ex, dy = l.y - view.ey;
		if (dx * dx + dy * dy > 1500.0f * 1500.0f) continue;
		if (rings && told.size() < RTXWATER_MAX_DROPS) told.push_back({ l.x, l.y, l.z, l.r, l.speed });
		if ((!rings && l.r > 0.14f) || l.r > 0.7f)
			if (dents < 48) {
				++dents;
				g_sim->addImpulse(l.plane, l.x, l.y, 0.25f * l.r * std::min(l.speed / 250.0f, 2.0f) * g_sim->settings.strength, std::max(1.5f, 2.0f * l.r));
			}
	}
	if (!told.empty()) g_feed.addDrops(told.data(), static_cast<uint32_t>(told.size()));
	g_spray.landings.clear();
}

void runUpdate(const Request& req, Input& in, const wave::SpraySettings& spray) {
	LARGE_INTEGER f, t0, t1, s0, s1;
	QueryPerformanceFrequency(&f);
	QueryPerformanceCounter(&t0);
	for (auto& s : in.shapes) g_sim->setShape(s.key, s.parts);
	for (auto& b : in.bodies) g_sim->setBodies(b.first, std::move(b.second));
	for (const Input::Impulse& im : in.impulses) g_sim->addImpulse(im.plane, im.x, im.y, im.depth, im.radius);
	g_stats.meshes = 0;
	if (g_apiOk && g_material) {
		const bool foams = spray.foam && g_feed.addFoam && g_feed.knowsWater();
		if (!foams && g_foams) {
			g_swirls.clear();
			g_plunges.clear();
		}
		g_foams = foams;
		g_sim->settings.foam = foams;
		g_spray.settings = spray;
		g_spray.settings.hits = foams && spray.bodies;
		// (splashes and foam off: nobody wants to hear what the bodies do)
		static Listeners listeners;
		g_sim->hook = foams || (spray.bodies && spray.strength > 0) ? &listeners : nullptr;
		for (const auto& d : in.drops) g_spray.add(d.plane, d.flat.data(), d.count);
		for (const auto& b : in.bursts) g_spray.burst(b.first, b.second, req.now);
		// waves finer than the cells, where the detail asked for can show them
		wave::Settings& w = g_sim->settings;
		w.fineTiles = req.view.n >= wave::kFinest ? std::clamp(req.view.budget / 1400, 16, 96) : 0;
		w.fineRange = std::min(req.view.nearD, 900.0f);
		w.eye[0] = req.view.ex;
		w.eye[1] = req.view.ey;
		w.eye[2] = req.view.ez;
		g_sim->advance(req.now);
		QueryPerformanceCounter(&s0);
		g_spray.advance(req.now, *g_sim, wave::Eye { req.view.ex, req.view.ey, req.view.ez });
		{
			const wave::Eye eye { req.view.ex, req.view.ey, req.view.ez };
			g_cards.shows = g_pictures;
			g_cards.strength = spray.strength;
			g_cards.gravity = spray.gravity;
			g_cards.most = std::min(3 * spray.drops, wave::kMostCards);
			for (const auto& c : in.clouds)
				if (c.first < static_cast<int>(g_planeZ.size())) {
					if (static_cast<int>(c.second.kind) == wave::kBreath) g_breaths.add(c.first, g_planeZ[c.first], c.second, req.now);
					else g_cards.add(c.first, g_planeZ[c.first], &c.second, 1, req.now, eye);
				}
			g_runoff.gravity = spray.gravity;
			for (const auto& f : in.feet)
				if (f.plane < static_cast<int>(g_planeZ.size())) g_runoff.feed(f.plane, g_planeZ[f.plane], f.list.data(), static_cast<int>(f.list.size()), f.at);
			if (g_runoff.flying()) {
				static std::vector<wave::Hop> hops;
				hops.clear();
				g_runoff.advance(req.now, eye, [](int plane, float x, float y) { return g_sim->heightAt(plane, x, y); }, g_spray.landings, hops);
				if (spray.strength > 0)
					for (const wave::Hop& h : hops) g_spray.add(h.plane, h.drop, 1);
			}
			if (g_cards.flying()) g_cards.advance(req.now, eye, [](int plane, float x, float y) { return g_sim->heightAt(plane, x, y); }, g_spray.landings);
			if (g_breaths.flying()) g_breaths.advance(req.now, eye, [](int plane, float x, float y) { return g_sim->heightAt(plane, x, y); }, g_spray.landings);
		}
		landWater(req.view);
		// foam where something fell in: one cloud and one ring for each body, and a push that carries them outwards
		for (const wave::Spray::Thrown& t : g_spray.thrown) g_plunges.hit(t);
		g_spray.thrown.clear();
		if (g_plunges.any()) {
			static std::vector<wave::White> whites;
			whites.clear();
			g_plunges.advance(g_sim->time(), whites);
			for (const wave::White& q : whites) {
				if (q.plane < 0 || q.plane >= static_cast<int>(g_planeZ.size())) continue;
				if (q.push > 0) {
					g_swirls.burst(q.plane, q.x, q.y, q.size, q.push);
					if (q.id) g_sim->calm(q.id, g_sim->time() + wave::Plunges::kCalm);
				}
				const rtxwater_Foam foam { q.x, q.y, g_planeZ[q.plane], q.radius, q.inner, q.amount };
				if (g_feed.addFoam(&foam, 1) == RTXWATER_OK) ++g_foamPatches;
			}
		}
		g_swirls.advance(g_sim->time());
		QueryPerformanceCounter(&s1);
		double sprayTime = static_cast<double>(s1.QuadPart - s0.QuadPart);

		// What is drawn. Meshes go when Flush counts frames: with a script that asks for updates and never
		// calls it, the picture stands still instead of filling the video memory.
		if (g_unseen < kMostUnseen) {
			// the waves, when the simulation moved them or the view asks for other tiles
			static std::vector<wave::Wanted> list;
			chooseTiles(req.view, list);
			const bool feed = g_feed.knowsWater();
			bool moved = g_sim->revision() != g_drawnRevision;
			moved = setActive(list) || moved;
			// (the renderer knows the waves round the eye only)
			moved = moved || (feed && !g_active.empty() && std::fabs(req.view.ex - g_fedX) + std::fabs(req.view.ey - g_fedY) > 192.0f);
			g_fed.clear();
			g_fedFine.clear();
			if (moved) {
				std::shared_ptr<DrawnHeights> heights;
				if (GetTickCount64() - g_heightsAsked.load() < kHeightsKept) heights = std::make_shared<DrawnHeights>();
				change(g_ripples, buildRipples(req.view, feed, heights.get()), g_categories);
				{
					std::lock_guard lock(g_readMutex);
					g_heights = std::move(heights);
				}
				g_drawnRevision = g_sim->revision();
			}
			// what is in the air
			QueryPerformanceCounter(&s0);
			if (g_spray.flying() || g_runoff.flying() || g_clearSpray.mesh || g_whiteSpray.mesh) {
				static wave::SprayMesh clear, white;
				g_spray.build(clear, white);
				g_runoff.build(clear, white);
				change(g_clearSpray, createMesh(clear.vertices.data(), clear.vertices.size(), clear.indices.data(), clear.indices.size(), g_clearMaterial.handle, true), g_categories);
				change(g_whiteSpray, createMesh(white.vertices.data(), white.vertices.size(), white.indices.data(), white.indices.size(), g_whiteMaterial.handle, true), 0);
				g_stats.sprayVerts = static_cast<int>(clear.vertices.size() + white.vertices.size());
			} else {
				g_stats.sprayVerts = 0;
			}
			if (g_cards.flying() || g_cardSpray.mesh || g_cardAir.mesh) {
				static wave::SprayMesh spray, air;
				g_cards.build(spray, air);
				change(g_cardSpray, createMesh(spray.vertices.data(), spray.vertices.size(), spray.indices.data(), spray.indices.size(), g_cutMaterial.handle, true), 0);
				change(g_cardAir, createMesh(air.vertices.data(), air.vertices.size(), air.indices.data(), air.indices.size(), g_bubbleMaterial.handle, true), 0);
				g_stats.sprayVerts += static_cast<int>(spray.vertices.size() + air.vertices.size());
			}
			if (g_breaths.flying() || g_bubbles.mesh) {
				static wave::SprayMesh balls;
				balls.clear();
				g_breaths.build(balls);
				change(g_bubbles, createMesh(balls.vertices.data(), balls.vertices.size(), balls.indices.data(), balls.indices.size(), g_silverMaterial.handle, true), 0);
				g_stats.sprayVerts += static_cast<int>(balls.vertices.size());
			}
			QueryPerformanceCounter(&s1);
			g_stats.sprayMs = (sprayTime + static_cast<double>(s1.QuadPart - s0.QuadPart)) * 1000.0 / f.QuadPart;
			showChanges();
			if (feed && moved) feedWaves(req.view);
			if (g_stats.meshes) ++g_unseen;
		}
	}
	QueryPerformanceCounter(&t1);
	wave::Stats ss = g_sim->stats();
	g_stats.ms = (t1.QuadPart - t0.QuadPart) * 1000.0 / f.QuadPart;
	g_stats.simMs = ss.ms;
	g_stats.simTiles = ss.tiles;
	g_stats.resting = ss.resting;
	g_stats.fine = ss.fine;
	g_stats.moving = ss.moving;
	g_stats.simSteps = ss.steps;
	g_stats.bodies = ss.bodies;
	if (g_active.empty()) g_stats.verts = 0;
	g_stats.tiles = static_cast<int>(g_active.size());
	g_stats.drops = g_spray.count();
	g_stats.sheets = g_spray.crowns() + g_spray.jets();
	g_stats.flying = g_spray.flying() || g_cards.flying() || g_runoff.flying() || g_breaths.flying();
	const bool whole = std::none_of(g_regions.begin(), g_regions.end(), [](const Region& r) { return r.split; });
	g_stats.rest = whole && g_sim->still() && !g_spray.flying() && !g_plunges.any() && g_active.empty() && !g_ripples.mesh && !g_clearSpray.mesh && !g_whiteSpray.mesh && !g_cards.flying() && !g_runoff.flying() && !g_cardSpray.mesh && !g_cardAir.mesh && !g_breaths.flying() && !g_bubbles.mesh;
	g_dropRoom = std::clamp(spray.drops, 0, wave::kMostDrops) + 256 - g_spray.count();
	{
		std::lock_guard lock(g_statsMutex);
		g_published = g_stats;
		g_sim->bodyWater(g_bodyWater);
		for (int i = 0; i < 3; ++i) {
			g_landed[i] = std::min<uint32_t>(g_landed[i] + g_spray.landed[i], 1000000u);
			g_spray.landed[i] = 0;
		}
	}
}

void workerMain() {
	for (;;) {
		Request req;
		Input in;
		wave::SpraySettings spray;
		{
			std::unique_lock lock(g_requestMutex);
			g_requestCv.wait(lock, [] { return g_quit || g_request.has_value(); });
			if (g_quit) return;
			req = *g_request;
			g_request.reset();
			std::swap(in, g_input);
			spray = g_spraySettings;
		}
		std::lock_guard state(g_state);
		if (req.generation == g_generation) {
			runUpdate(req, in, spray);
		} else {
			for (auto& s : in.shapes) g_sim->setShape(s.key, s.parts);
		}
		++g_updates;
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
	g_input.forget();
}

// ---------------------------------------------------------------- heights for others

struct Waters {
	std::shared_ptr<const WaterMap> map;
	std::shared_ptr<const DrawnHeights> heights;
};
Waters readWaters() {
	g_heightsAsked = GetTickCount64();
	std::lock_guard lock(g_readMutex);
	return { g_map, g_heights };
}

// The drawn surface at a point of a plane: false where there is no water.
bool heightOn(const Waters& w, int plane, float x, float y, float& out) {
	const float tx = std::floor(x / kTile), ty = std::floor(y / kTile);
	const auto& at = w.map->planes[plane].tileAt;
	const auto it = at.find(key(static_cast<int>(tx), static_cast<int>(ty)));
	if (it == at.end()) return false;
	const float u = (x - tx * kTile) / wave::kCell, v = (y - ty * kTile) / wave::kCell;
	if (!w.map->wet(it->second, std::min(static_cast<int>(u + 0.5f), wave::kN - 1), std::min(static_cast<int>(v + 0.5f), wave::kN - 1))) return false;
	out = 0;
	if (!w.heights) return true;
	const auto place = w.heights->place.find(it->second);
	if (place == w.heights->place.end()) return true;
	const int i = std::min(static_cast<int>(u), wave::kN - 1), j = std::min(static_cast<int>(v), wave::kN - 1);
	const float fx = u - i, fy = v - j;
	const float* h = w.heights->h.data() + place->second + j * DrawnHeights::kSide + i;
	out = (h[0] * (1 - fx) + h[1] * fx) * (1 - fy) + (h[DrawnHeights::kSide] * (1 - fx) + h[DrawnHeights::kSide + 1] * fx) * fy;
	return true;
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

// How the water looks. The textures are whole paths, empty for none.
struct Look {
	float color[3] = { 0.62f, 0.89f, 0.97f };
	float distance = 150, index = 1.333f;
	std::wstring normal, diffuse;
	bool animated = false;
};

// A translucent material in the colours of the water, on the render thread.
void createTranslucent(uint64_t hash, const Look& m, float index, const std::wstring& normalPath, const std::wstring& diffusePath) {
	remixapi_MaterialInfoTranslucentEXT tr {};
	tr.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_TRANSLUCENT_EXT;
	tr.transmittanceTexture = diffusePath.empty() ? nullptr : diffusePath.c_str();
	tr.refractiveIndex = index;
	tr.transmittanceColor = { m.color[0], m.color[1], m.color[2] };
	tr.transmittanceMeasurementDistance = m.distance;
	tr.thinWallThickness_hasvalue = 0;
	tr.useDiffuseLayer = diffusePath.empty() ? 0 : 1;
	remixapi_MaterialInfo info {};
	info.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO;
	info.pNext = &tr;
	info.hash = hash;
	info.normalTexture = normalPath.empty() ? nullptr : normalPath.c_str();
	info.emissiveIntensity = 0;
	info.spriteSheetRow = info.spriteSheetCol = 1;  // animated water samples through the sprite-sheet maths
	info.filterMode = 1;
	info.wrapModeU = info.wrapModeV = 1;  // repeat
	remixapi_MaterialHandle created = nullptr;
	g_api.CreateMaterial(&info, &created);
}

// White water lets light through, most of it straight on, as through drops: the sun behind a splash
// makes it glow. (The renderer's direct light squares the measure; at 0.04 units, where only sky light
// passes, nothing of the sun came through and spray stood against it like mud.)
remixapi_MaterialInfoOpaqueSubsurfaceEXT glows() {
	remixapi_MaterialInfoOpaqueSubsurfaceEXT sub {};
	sub.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_OPAQUE_SUBSURFACE_EXT;
	sub.subsurfaceTransmittanceColor = { 0.489f, 0.497f, 0.499f };
	sub.subsurfaceMeasurementDistance = 1.0f;
	sub.subsurfaceSingleScatteringAlbedo = { 0.97f, 0.98f, 0.985f };
	sub.subsurfaceVolumetricAnisotropy = 0.75f;
	return sub;
}

// Fine spray is white: it scatters light in every direction, and lets a little of it through
// from behind.
void createWhite(uint64_t hash) {
	remixapi_MaterialInfoOpaqueSubsurfaceEXT through = glows();
	remixapi_MaterialInfoOpaqueEXT op {};
	op.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_OPAQUE_EXT;
	op.pNext = &through;
	op.albedoConstant = { 0.90f, 0.93f, 0.95f };
	op.opacityConstant = 1.0f;
	op.roughnessConstant = 0.32f;
	op.alphaTestType = 7;  // always
	remixapi_MaterialInfo info {};
	info.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO;
	info.pNext = &op;
	info.hash = hash;
	info.spriteSheetRow = info.spriteSheetCol = 1;
	info.filterMode = 1;
	info.wrapModeU = info.wrapModeV = 1;
	remixapi_MaterialHandle created = nullptr;
	g_api.CreateMaterial(&info, &created);
}

// Air under water: what total reflection makes of a bubble, a ball of silver.
void createSilver(uint64_t hash) {
	remixapi_MaterialInfoOpaqueEXT op {};
	op.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_OPAQUE_EXT;
	op.albedoConstant = { 0.93f, 0.95f, 0.96f };
	op.opacityConstant = 1.0f;
	op.roughnessConstant = 0.08f;
	op.metallicConstant = 0.70f;
	op.alphaTestType = 7;  // always
	remixapi_MaterialInfo info {};
	info.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO;
	info.pNext = &op;
	info.hash = hash;
	info.spriteSheetRow = info.spriteSheetCol = 1;
	info.filterMode = 1;
	info.wrapModeU = info.wrapModeV = 1;
	remixapi_MaterialHandle created = nullptr;
	g_api.CreateMaterial(&info, &created);
}

// Pictures cut out of cards (cards.h), solid: the alpha test stands at 110 of 255 as in the mod's
// materials.usda.
void createCut(uint64_t hash, const std::wstring& colour, const std::wstring& normal, float roughness, float metal, bool through) {
	remixapi_MaterialInfoOpaqueSubsurfaceEXT sub = glows();
	remixapi_MaterialInfoOpaqueEXT op {};
	op.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_OPAQUE_EXT;
	op.pNext = through ? &sub : nullptr;
	op.albedoConstant = { 1.0f, 1.0f, 1.0f };
	op.opacityConstant = 1.0f;
	op.roughnessConstant = roughness;
	op.metallicConstant = metal;
	op.alphaTestType = 4;  // greater
	op.alphaReferenceValue = 110;
	remixapi_MaterialInfo info {};
	info.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO;
	info.pNext = &op;
	info.hash = hash;
	info.albedoTexture = colour.c_str();
	info.normalTexture = normal.c_str();
	info.spriteSheetRow = info.spriteSheetCol = 1;
	info.filterMode = 1;
	info.wrapModeU = info.wrapModeV = 0;  // clamp
	remixapi_MaterialHandle created = nullptr;
	g_api.CreateMaterial(&info, &created);
}

Look g_look;               // the surface's, as it was set last (under g_state)

// Water in the air: the surface's colour, and the refraction of real water whatever the surface
// has. Only for an add-on that asks for it.
void setAirMaterials(bool look) {
	if (!g_airWanted || !g_material) return;
	const bool newClear = !g_clearMaterial.hash;
	if (newClear) {
		g_clearMaterial.hash = nextHash();
		g_clearMaterial.handle = reinterpret_cast<remixapi_MaterialHandle>(g_clearMaterial.hash);
	}
	if (newClear || look)
		onRenderThread([newClear, m = g_look, hash = g_clearMaterial.hash, handle = g_clearMaterial.handle] {
			if (!newClear) g_api.DestroyMaterial(handle);
			createTranslucent(hash, m, 1.333f, L"", L"");
		}, g_clearMaterial.hash, newClear);
	if (g_whiteMaterial.hash) return;
	g_whiteMaterial.hash = nextHash();
	g_whiteMaterial.handle = reinterpret_cast<remixapi_MaterialHandle>(g_whiteMaterial.hash);
	onRenderThread([hash = g_whiteMaterial.hash] { createWhite(hash); }, g_whiteMaterial.hash, true);
	g_silverMaterial.hash = nextHash();
	g_silverMaterial.handle = reinterpret_cast<remixapi_MaterialHandle>(g_silverMaterial.hash);
	onRenderThread([hash = g_silverMaterial.hash] { createSilver(hash); }, g_silverMaterial.hash, true);
	if (const auto& game = GameRoot::Get()) {
		const std::wstring folder = game->wstring() + L"\\rtx-remix\\mods\\rtx_water\\textures\\";
		// (without its pictures a card is a white square: then there are none)
		for (const wchar_t* name : { L"spray_a.dds", L"spray_n.dds", L"air_a.dds", L"air_n.dds" })
			if (GetFileAttributesW((folder + name).c_str()) == INVALID_FILE_ATTRIBUTES) return;
		g_cutMaterial.hash = nextHash();
		g_cutMaterial.handle = reinterpret_cast<remixapi_MaterialHandle>(g_cutMaterial.hash);
		onRenderThread([hash = g_cutMaterial.hash, folder] { createCut(hash, folder + L"spray_a.dds", folder + L"spray_n.dds", 0.12f, 0.0f, true); }, g_cutMaterial.hash, true);
		g_bubbleMaterial.hash = nextHash();
		g_bubbleMaterial.handle = reinterpret_cast<remixapi_MaterialHandle>(g_bubbleMaterial.hash);
		onRenderThread([hash = g_bubbleMaterial.hash, folder] { createCut(hash, folder + L"air_a.dds", folder + L"air_n.dds", 0.12f, 0.35f, false); }, g_bubbleMaterial.hash, true);
		g_pictures = true;
	}
}
// (from Lua: SetSpray, Drops, Burst)
void wantAir() {
	if (g_airWanted) return;
	std::lock_guard state(g_state);
	g_airWanted = true;
	setAirMaterials(false);
}

// Meshes refer to the material by handle, so re-creating it under the same handle restyles all
// water in place.
void setMaterial(const Look& m) {
	std::lock_guard state(g_state);
	// The handle is the hash, so meshes can be made against it before the render thread
	// has created the material.
	if (!g_materialHash) g_materialHash = nextHash();
	remixapi_MaterialHandle h = reinterpret_cast<remixapi_MaterialHandle>(g_materialHash);
	bool replace = g_material != nullptr;
	onRenderThread([=, hash = g_materialHash] {
		if (replace) g_api.DestroyMaterial(h);
		createTranslucent(hash, m, m.index, m.normal, m.diffuse);
	}, g_materialHash, !replace);
	bool first = g_material == nullptr;
	g_material = h;
	g_look = m;
	setAirMaterials(true);
	// (a renderer that is told of the water knows it by its category, the calm surface too: it
	// moves nothing by itself)
	remixapi_InstanceCategoryFlags cats = m.animated || g_feed.knowsWater() ? REMIXAPI_INSTANCE_CATEGORY_BIT_ANIMATED_WATER : 0;
	if (cats != g_categories) {
		g_categories = cats;
		refreshInstances();
	}
	if (first && !g_blocks.empty()) {
		buildStatic();
		feedSurface();
	}
	publishStats();
}

// SetMaterial{ color = {r, g, b}, distance, ior, normal = "rel/path.dds", diffuse = "rel/path.dds", animated }
// Texture paths are relative to the game folder.
LUA_FUNCTION(Native_SetMaterial) {
	if (!g_apiOk) { LUA->PushBool(false); return 1; }
	LUA->CheckType(1, Type::Table);
	Look m;
	LUA->GetField(1, "color");
	if (LUA->IsType(-1, Type::Table))
		for (int c = 0; c < 3; ++c) {
			LUA->PushNumber(c + 1);
			LUA->GetTable(-2);
			m.color[c] = static_cast<float>(LUA->GetNumber(-1));
			LUA->Pop();
		}
	LUA->Pop();
	m.distance = static_cast<float>(field(LUA, 1, "distance", 150));
	m.index = static_cast<float>(field(LUA, 1, "ior", 1.333));
	for (const float v : { m.color[0], m.color[1], m.color[2], m.distance, m.index })
		if (!SurfaceLimits::InRange(v, -1e6, 1e6)) { LUA->PushBool(false); return 1; }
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
	if (!normalRel.empty()) m.normal = root + widen(normalRel);
	if (!diffuseRel.empty()) m.diffuse = root + widen(diffuseRel);
	m.animated = fieldBool(LUA, 1, "animated", false);
	setMaterial(m);
	LUA->PushBool(true);
	return 1;
}

// Read raw arrays and named fields without invoking Lua metamethods. Every Lua access
// finishes before the worker-state mutex is acquired.
struct FaceInput { Poly points; SurfaceLimits::Bounds bounds{}; };
struct PlaneInput { float z = 0; std::vector<FaceInput> faces; };
struct SurfaceInput { std::vector<PlaneInput> planes; float repeatInv = 0; };
struct PreparedSurface {
	std::shared_ptr<WaterMap> map = std::make_shared<WaterMap>();
	std::vector<float> planeZ;
	std::vector<Tile> tiles;
	std::vector<Block> blocks;
	std::vector<Region> regions;
	std::unique_ptr<wave::Sim> simulation;
	std::vector<FlatGeometry> geometry;  // of each region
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
		const int planeIndex = static_cast<int>(result.map->planes.size());
		result.map->planes.emplace_back().z = plane.z;
		result.planeZ.push_back(plane.z);
		std::unordered_map<int64_t, int> blockAt;
		for (const auto& face : plane.faces) {
			const Poly& poly = face.points;
			for (int gx = face.bounds.x0; gx <= face.bounds.x1; ++gx) {
				for (int gy = face.bounds.y0; gy <= face.bounds.y1; ++gy) {
					float tx = gx * kTile, ty = gy * kTile;
					// A tile wholly inside the (convex) face needs no clipping and keeps no piece: open
					// water is mostly such tiles.
					const bool whole = inside(poly, tx, ty) && inside(poly, tx + kTile, ty) &&
					                   inside(poly, tx + kTile, ty + kTile) && inside(poly, tx, ty + kTile);
					Poly piece;
					if (!whole) {
						piece = clip(Poly { tx, ty, tx + kTile, ty, tx + kTile, ty + kTile, tx, ty + kTile }, poly, &clipSteps);
						if (piece.size() < 6 || area(piece) <= 0.05f) continue;
					}
					WaterMap::Plane& pl = result.map->planes[planeIndex];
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
					Tile& tile = result.tiles[ti];
					if (whole) {
						if (++tile.squares > SurfaceLimits::PiecesPerTile) throw SurfaceRefusal{"native water clipped vertex or overlap limit"};
						continue;
					}
					auto& pieces = tile.pieces;
					if (pieces.size() >= SurfaceLimits::PiecesPerTile || !SurfaceLimits::Spend(outputVertices, piece.size() / 2))
						throw SurfaceRefusal{"native water clipped vertex or overlap limit"};
					pieces.push_back(std::move(piece));
				}
			}
		}
	}
	for (Tile& t : result.tiles) {
		// One face over the whole tile: full, its square implied. Faces that overlap there keep
		// their squares as pieces, as any other overlap.
		if (t.squares == 1 && t.pieces.empty()) {
			t.full = true;
			continue;
		}
		for (; t.squares > 0; --t.squares) {
			if (t.pieces.size() >= SurfaceLimits::PiecesPerTile || !SurfaceLimits::Spend(outputVertices, 4))
				throw SurfaceRefusal{"native water clipped vertex or overlap limit"};
			t.pieces.push_back(Poly { t.x0, t.y0, t.x0 + kTile, t.y0, t.x0 + kTile, t.y0 + kTile, t.x0, t.y0 + kTile });
		}
		t.full = t.pieces.size() == 1 && area(t.pieces[0]) >= kTile * kTile - 0.5f;
		if (t.full) t.pieces.clear();
	}
	// the simulation's nodes are on the water where any piece of their tile covers them
	std::vector<wave::TileDesc> descs(result.tiles.size());
	result.map->mask.assign(result.tiles.size(), -1);
	for (size_t i = 0; i < result.tiles.size(); ++i) {
		const Tile& t = result.tiles[i];
		wave::TileDesc& d = descs[i];
		d.plane = t.plane;
		d.gx = t.gx;
		d.gy = t.gy;
		d.full = t.full;
		if (t.full) continue;  // the simulation's shared mask of all water
		d.water.assign(wave::kN * wave::kN, 0);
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
		result.map->mask[i] = static_cast<int>(result.map->masks.size());
		auto& bits = result.map->masks.emplace_back();
		bits.fill(0);
		for (int k = 0; k < wave::kN * wave::kN; ++k) bits[k >> 5] |= static_cast<uint32_t>(d.water[k]) << (k & 31);
	}
	result.simulation = std::make_unique<wave::Sim>();
	if (!result.simulation->setSurface(result.planeZ, descs, SurfaceLimits::GhostSteps))
		throw SurfaceRefusal{"native water simulation preparation limit"};
	std::unordered_map<int64_t, int> regionAt;
	for (size_t i = 0; i < result.blocks.size(); ++i) {
		Block& b = result.blocks[i];
		const Tile& t = result.tiles[b.tiles.front()];
		// (a plane has its own regions: its number goes into the spare high bits)
		const int64_t at = key(originOf(t.gx, kRegion * kBlock) / kBlock + (b.plane << 20), originOf(t.gy, kRegion * kBlock) / kBlock);
		const auto found = regionAt.emplace(at, static_cast<int>(result.regions.size()));
		if (found.second) result.regions.emplace_back();
		b.region = found.first->second;
		result.regions[b.region].blocks.push_back(static_cast<int>(i));
	}
	result.geometry.reserve(result.regions.size());
	for (const Region& r : result.regions) result.geometry.push_back(regionGeometry(r, result.blocks, result.tiles, input.repeatInv));
	return result;
}

void commitSurface(PreparedSurface& ready, float repeatInv) {
	std::lock_guard state(g_state);
	// Reserve the retirement ledger before touching either set of handles, including rollback.
	{
		std::lock_guard graves(g_graveMutex);
		if (g_graves.size() > kMostGraves) throw SurfaceRefusal{"too many meshes wait for Flush"};
		g_graves.reserve(g_graves.size() + 2 * g_blocks.size() + g_regions.size() + ready.regions.size() + 1);
	}
	if (g_material) {
		for (size_t i = 0; i < ready.regions.size(); ++i) {
			Region& r = ready.regions[i];
			r.whole = flatMesh(ready.geometry[i]);
			if (r.whole) showMesh(r.inst, r.whole);
			if (!r.whole || !r.inst) {
				destroyStatic(ready.blocks, ready.regions);
				throw SurfaceRefusal{"the renderer could not create the water surface"};
			}
		}
	}
	{
		std::lock_guard lock(g_requestMutex);
		++g_generation;
		g_request.reset();
		g_input.forget();
	}
	destroyStatic();
	hide(g_ripples);
	hide(g_clearSpray);
	hide(g_whiteSpray);
	hide(g_cardSpray);
	hide(g_cardAir);
	hide(g_bubbles);
	g_breaths.clear();
	g_cards.clear();
	g_runoff.clear();
	g_active.clear();
	ready.simulation->inheritShapes(*g_sim);
	g_sim.swap(ready.simulation);
	g_spray.setPlanes(ready.planeZ);
	g_swirls.clear();
	g_planeZ.swap(ready.planeZ);
	{
		std::lock_guard lock(g_readMutex);
		g_map = ready.map;
		g_heights.reset();
	}
	g_drawnRevision = 0;
	g_tiles.swap(ready.tiles);
	g_blocks.swap(ready.blocks);
	g_regions.swap(ready.regions);
	g_repeatInv = repeatInv;
	g_stats = {};
	g_stats.tilesTotal = static_cast<int>(g_tiles.size());
	g_stats.staticMeshes = g_material ? static_cast<int>(g_regions.size()) : 0;
	if (g_apiOk) feedSurface();
	g_plunges.clear();
	publishStats();
	forgetBodies();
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
	// The worker takes it with the next update: nothing here waits for one that is under way.
	std::lock_guard lock(g_requestMutex);
	for (auto& waiting : g_input.shapes)
		if (waiting.key == key) {
			waiting.parts = std::move(parts);
			return 0;
		}
	if (g_input.shapes.size() < 65536) g_input.shapes.push_back({ key, std::move(parts) });
	return 0;
}

static_assert(Type::Matrix == 29, "unexpected Matrix userdata type");

// SetBodies(time, bodies): bodies = { { entityIndex, shapeKey, matrix [, matrix ...] }, ... },
// one matrix placing every part of the shape or one per part; an entry without matrices is a
// body that is where it was. Every body in or near the water: those left out are gone.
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
			if (n < 2 || !SurfaceLimits::Spend(matrices, n - 2)) return 0;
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
			// (without matrices: where it was)
			if (!b.parts.empty() || n == 2) bodies.push_back(std::move(b));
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
	const double cost = static_cast<double>(im.radius) * im.radius;
	if (g_input.impulses.size() < kMaxImpulses && g_input.dented + cost <= kMaxDented) {
		g_input.impulses.push_back(im);
		g_input.dented += cost;
	}
	return 0;
}

// SetWaves{ damping, strength, headMax, tau, maxTiles, step }: simulation settings (missing
// ones stay as they are). step: the simulation's time step in seconds, kept within
// [1/240, 1/30] (wave::kStepMin, kStepMax).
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
		auto step = rawNumber(LUA, 1, "step", 0, 1);
		std::lock_guard lock(g_state);
		auto& settings = g_sim->settings;
		if (damping) settings.damping = static_cast<float>(*damping);
		if (strength) settings.strength = static_cast<float>(*strength);
		if (head) settings.headMax = static_cast<float>(*head);
		if (tau) settings.tau = static_cast<float>(*tau);
		if (tiles) settings.maxTiles = static_cast<int>(*tiles);
		if (step) settings.step = std::clamp(*step, wave::kStepMin, wave::kStepMax);
	} catch (const SurfaceRefusal& e) { failure = e.reason; }
	if (failure) { LUA->Pop(LUA->Top() - top); LUA->PushNil(); LUA->PushString(failure); return 2; }
	return 0;
}

// Update(now, ex, ey, ez, fx, fy, fz, cosView, cellsPerTile, vertexBudget, near, far)
// cellsPerTile: 2, 4, 8, 16 or 32 (MaxDetail); far tiles are drawn with half as many.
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
	LUA->PushBool(s.flying);
	return 4;
}

// ---- Version 6. Every table belongs to the caller; one that is filled is filled again, so a
// call makes no garbage. A wrong value refuses the whole call: nil and the reason.

int refuse(ILuaBase* L, const char* why) {
	L->PushNil();
	L->PushString(why);
	return 2;
}

// count numbers of an array within [lo, hi] into out; false when one is not.
bool readNumbers(ILuaBase* L, int table, int count, double lo, double hi, float* out) {
	for (int i = 0; i < count; ++i) {
		rawItem(L, table, i + 1);
		const bool numeric = L->IsType(-1, Type::Number);
		const double v = numeric ? L->GetNumber(-1) : 0;
		L->Pop();
		if (!numeric || !SurfaceLimits::InRange(v, lo, hi)) return false;
		out[i] = static_cast<float>(v);
	}
	return true;
}

void putNumber(ILuaBase* L, int table, int i, double v) {
	L->PushNumber(i);
	L->PushNumber(v);
	L->RawSet(table);
}

// The plane an argument names, or -1.
int planeArgument(ILuaBase* L, int at) {
	if (!L->IsType(at, Type::Number)) return -1;
	const double v = L->GetNumber(at);
	if (!SurfaceLimits::InRange(v, 1, SurfaceLimits::Planes)) return -1;
	std::lock_guard lock(g_readMutex);
	return g_map && static_cast<size_t>(v) <= g_map->planes.size() ? static_cast<int>(v) - 1 : -1;
}

// BodyWater(out) -> out, n: what the water does under each body of SetBodies, nine numbers a
// body: id, plane, level, its speed, slope x, slope y, how fast they change, share under water.
LUA_FUNCTION(Native_BodyWater) {
	if (!LUA->IsType(1, Type::Table)) return refuse(LUA, "expected a table");
	static std::vector<wave::BodyWater> water;  // (Lua's thread only)
	{
		std::lock_guard lock(g_statsMutex);
		water = g_bodyWater;
	}
	int k = 0;
	for (const wave::BodyWater& w : water) {
		const double v[9] = { static_cast<double>(w.id), w.plane + 1.0, w.level, w.vz, w.slopeX, w.slopeY, w.tiltX, w.tiltY, w.share };
		for (double x : v) putNumber(LUA, 1, ++k, x);
	}
	LUA->Push(1);
	LUA->PushNumber(static_cast<double>(water.size()));
	return 2;
}

// Heights(plane, xy, out) -> count: the surface over its rest height as it was drawn last at the
// points x1, y1, x2, y2, ...; 0 where it lies flat or there is no water.
LUA_FUNCTION(Native_Heights) {
	const int plane = planeArgument(LUA, 1);
	if (plane < 0) return refuse(LUA, "no such plane");
	if (!LUA->IsType(2, Type::Table) || !LUA->IsType(3, Type::Table)) return refuse(LUA, "expected tables");
	const int n = LUA->ObjLen(2) / 2;
	if (n < 0 || n > 1024) return refuse(LUA, "at most 1024 points");
	static float xy[2048];
	if (!readNumbers(LUA, 2, 2 * n, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate, xy)) return refuse(LUA, "invalid point");
	static float high[1024];
	bool known = false;
	{
		// (let go before anything is written: a Lua error passes over what this function holds)
		const Waters w = readWaters();
		known = w.map && plane < static_cast<int>(w.map->planes.size());
		for (int i = 0; known && i < n; ++i)
			if (!heightOn(w, plane, xy[2 * i], xy[2 * i + 1], high[i])) high[i] = 0;
	}
	if (!known) return refuse(LUA, "no such plane");
	for (int i = 0; i < n; ++i) putNumber(LUA, 3, i + 1, high[i]);
	LUA->PushNumber(n);
	return 1;
}

// Drops(plane, flat, count) -> how many the air takes: eight numbers a drop, x, y, z, vx, vy, vz,
// radius, kind (0 clear, 1 white, 2 a drip).
LUA_FUNCTION(Native_Drops) {
	const int plane = planeArgument(LUA, 1);
	if (plane < 0) return refuse(LUA, "no such plane");
	if (!LUA->IsType(2, Type::Table)) return refuse(LUA, "expected a table");
	const int have = LUA->ObjLen(2) / 8;
	int count = have;
	if (LUA->IsType(3, Type::Number)) {
		const double c = LUA->GetNumber(3);
		if (!SurfaceLimits::InRange(c, 0, have)) return refuse(LUA, "count without drops");
		count = static_cast<int>(c);
	}
	if (count < 0 || count > 512) return refuse(LUA, "at most 512 drops");
	Input::Drops d { plane, count, std::vector<float>(static_cast<size_t>(count) * 8) };
	if (!readNumbers(LUA, 2, count * 8, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate, d.flat.data())) return refuse(LUA, "invalid drop");
	const int room = std::max(0, std::min(count, g_dropRoom.load()));
	wantAir();
	bool taken = false;
	{
		std::lock_guard lock(g_requestMutex);
		if (count && g_input.dropCount + static_cast<size_t>(count) <= kMaxDropsIn) {
			g_input.dropCount += static_cast<size_t>(count);
			g_input.drops.push_back(std::move(d));
			taken = true;
		}
	}
	LUA->PushNumber(taken ? room : 0);
	return 1;
}

// Clouds(plane, flat, count): white water and air under it, sixteen numbers a cloud in the order of
// wave::Cloud (cards.h), at most 64 a call. Returns how many it took.
constexpr size_t kMaxCloudsIn = 256;
LUA_FUNCTION(Native_Clouds) {
	const int plane = planeArgument(LUA, 1);
	if (plane < 0) return refuse(LUA, "no such plane");
	if (!LUA->IsType(2, Type::Table)) return refuse(LUA, "expected a table");
	const int have = LUA->ObjLen(2) / wave::kCloudNumbers;
	int count = have;
	if (LUA->IsType(3, Type::Number)) {
		const double c = LUA->GetNumber(3);
		if (!SurfaceLimits::InRange(c, 0, have)) return refuse(LUA, "count without clouds");
		count = static_cast<int>(c);
	}
	if (count < 0 || count > 64) return refuse(LUA, "at most 64 clouds");
	std::vector<wave::Cloud> list(static_cast<size_t>(count));
	if (count && !readNumbers(LUA, 2, count * wave::kCloudNumbers, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate, &list[0].kind)) return refuse(LUA, "invalid cloud");
	wantAir();
	int taken = 0;
	{
		std::lock_guard lock(g_requestMutex);
		for (const wave::Cloud& c : list) {
			if (g_input.clouds.size() >= kMaxCloudsIn) break;
			g_input.clouds.emplace_back(plane, c);
			++taken;
		}
	}
	LUA->PushNumber(taken);
	return 1;
}

// Runoff(plane, now, flat, count): where strings of water hang on bodies at the time `now`, nine numbers a
// string in the order of wave::Foot (runoff.h), at most 64 a call. Returns how many it took.
constexpr size_t kMaxFeetIn = 512;
LUA_FUNCTION(Native_Runoff) {
	const int plane = planeArgument(LUA, 1);
	if (plane < 0) return refuse(LUA, "no such plane");
	if (!LUA->IsType(2, Type::Number) || !SurfaceLimits::InRange(LUA->GetNumber(2), 0, 1e9)) return refuse(LUA, "expected the time");
	if (!LUA->IsType(3, Type::Table)) return refuse(LUA, "expected a table");
	const int have = LUA->ObjLen(3) / wave::kFootNumbers;
	const double c = LUA->IsType(4, Type::Number) ? LUA->GetNumber(4) : have;
	if (!SurfaceLimits::InRange(c, 0, std::min(have, 64))) return refuse(LUA, "at most 64 strings");
	Input::Feet feet { plane, LUA->GetNumber(2), std::vector<wave::Foot>(static_cast<size_t>(c)) };
	if (!feet.list.empty() && !readNumbers(LUA, 3, static_cast<int>(feet.list.size()) * wave::kFootNumbers, -16777216.0, 16777216.0, &feet.list[0].id)) return refuse(LUA, "invalid string");
	wantAir();
	double taken = 0;
	{
		std::lock_guard lock(g_requestMutex);
		if (!feet.list.empty() && g_input.feet.size() < kMaxFeetIn) {
			taken = static_cast<double>(feet.list.size());
			g_input.feet.push_back(std::move(feet));
		}
	}
	LUA->PushNumber(taken);
	return 1;
}

// Burst(plane, t): the splash of something the core has no shape of. t = { x, y, ux, uy, length,
// width, speed, vx, vy, flat, amount, seed }, read by name.
LUA_FUNCTION(Native_Burst) {
	const int plane = planeArgument(LUA, 1);
	if (plane < 0) return refuse(LUA, "no such plane");
	if (!LUA->IsType(2, Type::Table)) return refuse(LUA, "expected a table");
	const int top = LUA->Top();
	wave::Burst b;
	try {
		const auto number = [&](const char* name, double lo, double hi, double otherwise) { return static_cast<float>(rawNumber(LUA, 2, name, lo, hi).value_or(otherwise)); };
		b.x = number("x", -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate, 0);
		b.y = number("y", -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate, 0);
		b.ux = number("ux", -1e4, 1e4, 1);
		b.uy = number("uy", -1e4, 1e4, 0);
		b.length = number("length", 0, 512, 4);
		b.width = number("width", 0, 512, b.length);
		b.speed = number("speed", 0, 5000, 0);
		b.vx = number("vx", -5000, 5000, 0);
		b.vy = number("vy", -5000, 5000, 0);
		b.flat = number("flat", 0, 1, 0);
		b.amount = number("amount", 0, 4, 1);
		b.seed = static_cast<uint32_t>(rawNumber(LUA, 2, "seed", 0, 4294967295.0).value_or(0));
	} catch (const SurfaceRefusal& e) {
		LUA->Pop(LUA->Top() - top);
		return refuse(LUA, e.reason);
	}
	wantAir();
	bool room = false;
	{
		std::lock_guard lock(g_requestMutex);
		room = g_input.bursts.size() < static_cast<size_t>(kMaxBursts);
		if (room) g_input.bursts.push_back({ plane, b });
	}
	LUA->PushBool(room);
	return 1;
}

// SetSpray{ strength, drops, randomness, gravity, bodies }: water in the air (missing ones stay).
LUA_FUNCTION(Native_SetSpray) {
	if (!LUA->IsType(1, Type::Table)) return refuse(LUA, "expected a table");
	const int top = LUA->Top();
	try {
		const auto strength = rawNumber(LUA, 1, "strength", 0, 4), drops = rawNumber(LUA, 1, "drops", 0, wave::kMostDrops), randomness = rawNumber(LUA, 1, "randomness", 0, 1),
		           gravity = rawNumber(LUA, 1, "gravity", 1, 10000);
		const auto foam = rawNumber(LUA, 1, "foam", 0, 2);  // (0: none; how much of it shows is the renderer's)
		LUA->PushString("bodies");
		LUA->RawGet(1);
		std::optional<bool> bodies;
		if (LUA->IsType(-1, Type::Bool)) bodies = LUA->GetBool(-1);
		LUA->Pop();
		wantAir();
		std::lock_guard lock(g_requestMutex);
		if (strength) g_spraySettings.strength = static_cast<float>(*strength);
		if (drops) g_spraySettings.drops = static_cast<int>(*drops);
		if (randomness) g_spraySettings.randomness = static_cast<float>(*randomness);
		if (gravity) g_spraySettings.gravity = static_cast<float>(*gravity);
		if (bodies) g_spraySettings.bodies = *bodies;
		if (foam) g_spraySettings.foam = *foam > 0;
	} catch (const SurfaceRefusal& e) {
		LUA->Pop(LUA->Top() - top);
		return refuse(LUA, e.reason);
	}
	LUA->PushBool(true);
	return 1;
}

// Foam(plane, x, y, radius, amount [, inner]): white water at once, a disc or a ring. False when
// the renderer knows no foam.
LUA_FUNCTION(Native_Foam) {
	const int plane = planeArgument(LUA, 1);
	if (plane < 0) return refuse(LUA, "no such plane");
	double v[5] = {};
	const double lo[5] = { -SurfaceLimits::Coordinate, -SurfaceLimits::Coordinate, 0, 0, 0 }, hi[5] = { SurfaceLimits::Coordinate, SurfaceLimits::Coordinate, 2048, 1, 2048 };
	for (int i = 0; i < 5; ++i) {
		if (i == 4 && !LUA->IsType(6, Type::Number)) break;
		if (!LUA->IsType(2 + i, Type::Number) || !SurfaceLimits::InRange(LUA->GetNumber(2 + i), lo[i], hi[i])) return refuse(LUA, "invalid foam");
		v[i] = LUA->GetNumber(2 + i);
	}
	float z = 0;
	{
		std::lock_guard lock(g_readMutex);
		if (g_map && plane < static_cast<int>(g_map->planes.size())) z = g_map->planes[plane].z;
	}
	bool on;
	{
		std::lock_guard lock(g_requestMutex);
		on = g_spraySettings.foam;
	}
	const rtxwater_Foam foam { static_cast<float>(v[0]), static_cast<float>(v[1]), z, static_cast<float>(v[2]), static_cast<float>(v[4]), static_cast<float>(v[3]) };
	const bool told = on && g_feed.addFoam && g_feed.addFoam(&foam, 1) == RTXWATER_OK;
	if (told) ++g_foamPatches;
	LUA->PushBool(told);
	return 1;
}

// Wet(flat, count, zones, zoneCount): how wet the things are that the game draws itself (crates, its own ragdolls), for
// a renderer that shows it (rtx_wet_api.h). Everything that is wet, in every call; what is no longer
// in it is dry. Eighteen numbers a thing:
//   place (1 to 32, the thing's own for as long as it is wet), seed (its own for good),
//   x, y, z, radius of the smallest ball that holds it,
//   its heading (3), the direction that was up when it left the water, turned with it since (3),
//   line, edge, below, above, flow, porous (rtxwet_State).
// With a third argument nineteen: then its material (0 to 5), and `zones` says where on the things it is
// wet, for all of them in one list, in any order, seventeen numbers a zone (rtxwet_Zone):
//   place of the thing, kind (0 to 2), from (3), to (3), radius, amount, flow, begin, end, soft, side (3).
// 16 zones a thing and 256 in all count, what is more is left out. A renderer that knows no zones wets the
// thing by its line and by the wettest of its zones.
// Returns how many things the renderer took, 0 from one that knows no wet things.
constexpr int kWetNumbers = 18, kMostWet = 32, kZoneNumbers = 17, kMostZones = 256;
uint32_t g_wetPlaces = 0;  // Lua's thread only: a bit for each place the renderer has...
uint32_t g_wetZoned = 0;   // ...and for each that has zones there
void dryAll(uint32_t places) {
	const float nowhere[3] = {};
	for (int i = 0; i < kMostWet; ++i) {
		if (!(places >> i & 1) || !g_feed.showsWet()) continue;
		g_feed.setWetBody(RTXWET_SLOTS - 1 - i, nowhere, 0);
		g_feed.setWet(RTXWET_SLOTS - 1 - i, nullptr);
	}
	g_wetPlaces &= ~places;
	g_wetZoned &= ~places;
}
LUA_FUNCTION(Native_Wet) {
	if (!LUA->IsType(1, Type::Table)) return refuse(LUA, "expected a table");
	const bool zoned = LUA->IsType(3, Type::Table);
	const int each = zoned ? kWetNumbers + 1 : kWetNumbers, have = LUA->ObjLen(1) / each;
	const double c = LUA->IsType(2, Type::Number) ? LUA->GetNumber(2) : have;
	if (!SurfaceLimits::InRange(c, 0, std::min(have, kMostWet))) return refuse(LUA, "at most 32 things");
	const int count = static_cast<int>(c);
	float n[(kWetNumbers + 1) * kMostWet];
	if (count && !readNumbers(LUA, 1, count * each, -16777216.0, 16777216.0, n)) return refuse(LUA, "invalid thing");
	uint32_t places = 0;
	for (int i = 0; i < count; ++i) {
		const float place = n[i * each], radius = n[i * each + 5];
		if (!(place >= 1 && place <= kMostWet && radius > 0 && radius <= 4096)) return refuse(LUA, "invalid place or radius");
		if (zoned && !(n[i * each + 18] >= 0 && n[i * each + 18] <= RTXWET_RAW)) return refuse(LUA, "invalid material");
		const uint32_t bit = 1u << (static_cast<int>(place) - 1);
		if (places & bit) return refuse(LUA, "a place twice");
		places |= bit;
	}
	static float zones[kMostZones * kZoneNumbers];
	int zoneCount = 0;
	if (zoned) {
		const int there = std::min(LUA->ObjLen(3) / kZoneNumbers, kMostZones);
		const double m = LUA->IsType(4, Type::Number) ? LUA->GetNumber(4) : there;
		if (!SurfaceLimits::InRange(m, 0, 16777216.0)) return refuse(LUA, "invalid number of zones");
		zoneCount = std::min(static_cast<int>(m), there);
		if (zoneCount && !readNumbers(LUA, 3, zoneCount * kZoneNumbers, -16777216.0, 16777216.0, zones)) return refuse(LUA, "invalid zone");
		for (int i = 0; i < zoneCount; ++i) {
			const float* z = zones + i * kZoneNumbers;
			if (!(z[0] >= 1 && z[0] <= kMostWet && z[1] >= 0 && z[1] <= RTXWET_ZONE_FREE && z[8] >= 0 && z[8] <= 4096)) return refuse(LUA, "invalid zone");
		}
	}
	int taken = 0;
	if (g_feed.showsWet()) {
		dryAll(g_wetPlaces & ~places);
		for (int i = 0; i < count; ++i) {
			const float* v = n + i * each;
			const int place = static_cast<int>(v[0]);
			const uint32_t slot = RTXWET_SLOTS - static_cast<uint32_t>(place), bit = 1u << (place - 1);
			rtxwet_Zone list[RTXWET_ZONES];
			uint32_t in = 0;
			float wettest = 0;
			for (int k = 0; k < zoneCount && in < RTXWET_ZONES; ++k) {
				const float* z = zones + k * kZoneNumbers;
				if (static_cast<int>(z[0]) != place) continue;
				rtxwet_Zone& q = list[in++];
				q = {};
				q.kind = static_cast<uint32_t>(z[1]);
				std::copy_n(z + 2, 3, q.from);
				std::copy_n(z + 5, 3, q.to);
				q.radius = z[8];
				q.amount = std::clamp(z[9], 0.0f, 1.0f);
				q.flow = std::clamp(z[10], 0.0f, 1.0f);
				q.begin = std::clamp(z[11], 0.0f, 1.0f);
				q.end = std::clamp(z[12], 0.0f, 1.0f);
				q.soft = std::clamp(z[13], 0.0f, 4096.0f);
				std::copy_n(z + 14, 3, q.side);
				if (q.kind != RTXWET_ZONE_FREE) wettest = std::max(wettest, q.amount);
			}
			rtxwet_State state {};
			state.structSize = sizeof(state);
			std::copy_n(v + 2, 3, state.origin);
			std::copy_n(v + 6, 3, state.forward);
			std::copy_n(v + 9, 3, state.up);
			state.line = v[12];
			state.edge = v[13];
			state.below = v[14];
			state.above = g_feed.setWetZones ? v[15] : std::max(v[15], wettest);
			state.flow = v[16];
			state.porous = v[17];
			state.seed = v[1];
			state.material = zoned ? static_cast<uint32_t>(v[18]) : RTXWET_BY_POROUS;
			if (g_feed.setWet(slot, &state) != RTXWET_OK || g_feed.setWetBody(slot, state.origin, v[5]) != RTXWET_OK) continue;
			++taken;
			if (!g_feed.setWetZones || !(in || g_wetZoned & bit)) continue;
			const bool shown = g_feed.setWetZones(slot, in ? list : nullptr, in, sizeof(rtxwet_Zone)) == RTXWET_OK;
			g_wetZoned = in && shown ? g_wetZoned | bit : g_wetZoned & ~bit;
		}
		g_wetPlaces = places;
	}
	LUA->PushNumber(taken);
	return 1;
}

// Landed() -> small, middle, large: drops that fell into water since the last call.
LUA_FUNCTION(Native_Landed) {
	uint32_t n[3];
	{
		std::lock_guard lock(g_statsMutex);
		for (int i = 0; i < 3; ++i) {
			n[i] = g_landed[i];
			g_landed[i] = 0;
		}
	}
	for (uint32_t v : n) LUA->PushNumber(v);
	return 3;
}

// Rest() -> true while nothing moves, flies or waits and no wave is drawn: Update may stop.
LUA_FUNCTION(Native_Rest) {
	bool waiting;
	{
		std::lock_guard lock(g_requestMutex);
		waiting = g_request.has_value() || !g_input.empty();
	}
	bool rest;
	{
		std::lock_guard lock(g_statsMutex);
		rest = g_published.rest;
	}
	LUA->PushBool(rest && !waiting);
	return 1;
}

// SetCameraInWater(inWater): once per drawn frame, before Flush: whether the view is in
// the water. Under water the camera starts inside the water material, so Remix refracts
// out through the surface instead of into it, and dims the view with the water's colour.
// The medium is sent again every frame: Remix forgets it whenever it clears its scene
// (camera cuts, mod reloads), and a restyled material takes over at once.
LUA_FUNCTION(Native_SetCameraInWater) {
	remixapi_MaterialHandle m = LUA->GetBool(1) ? g_material : nullptr;
	if (m || g_cameraMedium) setCameraMedium(m);
	return 0;
}

// Flush(frameNumber): once per drawn frame, from the draw hook. Destroys meshes that
// have been out of use long enough and hands waiting work to the render thread.
// Returns false if the render queue cannot be used (the native core must then stop).
// What Flush costs the main thread, in parts (Stats: flush...): milliseconds, summed and at worst.
struct FlushTimes {
	double reap = 0, jobs = 0, worst = 0;
	uint64_t count = 0;
};
FlushTimes g_flushTimes;  // main thread only

LUA_FUNCTION(Native_Flush) {
	const double supplied = LUA->CheckNumber(1);
	if (!SurfaceLimits::InRange(supplied, INT_MIN, INT_MAX)) { LUA->PushBool(false); return 1; }
	int frame = static_cast<int>(supplied);
	LARGE_INTEGER f, t0, t1, t2;
	QueryPerformanceFrequency(&f);
	QueryPerformanceCounter(&t0);
	if (frame != g_lastFrame && pictureMade(t0.QuadPart, f.QuadPart)) {
		g_lastFrame = frame;
		++g_frames;
		g_unseen = 0;
		reap();
	}
	QueryPerformanceCounter(&t1);
	const bool ok = (g_jobs.empty() || g_getContext || initMaterials()) && flushJobs();
	QueryPerformanceCounter(&t2);
	g_flushTimes.reap += (t1.QuadPart - t0.QuadPart) * 1000.0 / f.QuadPart;
	g_flushTimes.jobs += (t2.QuadPart - t1.QuadPart) * 1000.0 / f.QuadPart;
	g_flushTimes.worst = std::max(g_flushTimes.worst, (t2.QuadPart - t0.QuadPart) * 1000.0 / f.QuadPart);
	++g_flushTimes.count;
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
	dryAll(g_wetPlaces);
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
	LUA->PushNumber(s.resting); LUA->SetField(-2, "restingTiles");
	LUA->PushNumber(s.fine); LUA->SetField(-2, "fineTiles");
	// (since the last Stats)
	const double flushes = static_cast<double>(std::max<uint64_t>(g_flushTimes.count, 1));
	LUA->PushNumber(g_flushTimes.reap / flushes); LUA->SetField(-2, "flushReapMs");
	LUA->PushNumber(g_flushTimes.jobs / flushes); LUA->SetField(-2, "flushJobsMs");
	LUA->PushNumber(g_flushTimes.worst); LUA->SetField(-2, "flushWorstMs");
	g_flushTimes = {};
	LUA->PushNumber(s.moving); LUA->SetField(-2, "movingBodies");
	LUA->PushNumber(s.drops); LUA->SetField(-2, "drops");
	LUA->PushNumber(s.sheets); LUA->SetField(-2, "sheets");
	LUA->PushNumber(s.sprayVerts); LUA->SetField(-2, "sprayVerts");
	LUA->PushNumber(s.sprayMs); LUA->SetField(-2, "sprayMs");
	LUA->PushNumber(s.meshes); LUA->SetField(-2, "meshes");
	LUA->PushBool(g_feed.knowsWater()); LUA->SetField(-2, "rendererKnowsWater");
	LUA->PushBool(g_feed.showsWet()); LUA->SetField(-2, "rendererKnowsWet");
	LUA->PushBool(g_feed.showsWet() && g_feed.setWetZones); LUA->SetField(-2, "rendererKnowsZones");
	LUA->PushString(g_refused); LUA->SetField(-2, "refused");
	LUA->PushNumber(g_foamPatches.load()); LUA->SetField(-2, "foamPatches");
	LUA->PushNumber(g_foamTiles.load()); LUA->SetField(-2, "foamTiles");
	LUA->PushNumber(s.staticMeshes); LUA->SetField(-2, "staticMeshes");
	LUA->PushNumber(s.tilesTotal); LUA->SetField(-2, "tilesTotal");
	LUA->PushNumber(static_cast<double>(graves)); LUA->SetField(-2, "pendingDestroys");
	LUA->PushNumber(g_jobsQueued); LUA->SetField(-2, "jobsQueued");
	LUA->PushNumber(g_jobsRun); LUA->SetField(-2, "jobsRun");
	LUA->PushBool(g_jobThread != 0 && g_jobThread != g_luaThread); LUA->SetField(-2, "jobsOnRenderThread");
	LUA->PushBool(g_cameraMedium != nullptr); LUA->SetField(-2, "cameraInWater");
	return 1;
}

}  // namespace

// For the game's other native code (hair, cloth): the world height of the water's drawn surface
// over or under each point (x, y, z), within 256 units; -1e30 where there is none. Any thread;
// waits for nothing but another reader's pointer copy. Returns how many points it answered.
extern "C" __declspec(dllexport) uint32_t RTXWater_Heights(const float* xyz, uint32_t count, float* out) {
	if (!xyz || !out || count > 4096) return 0;
	const Waters w = readWaters();
	for (uint32_t i = 0; i < count; ++i) {
		const float *p = xyz + 3 * i;
		float best = -1e30f, near256 = 256.0f;
		out[i] = -1e30f;
		if (!w.map || !SurfaceLimits::InRange(p[0], -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate) ||
		    !SurfaceLimits::InRange(p[1], -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate) || !SurfaceLimits::InRange(p[2], -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate)) continue;
		for (size_t plane = 0; plane < w.map->planes.size(); ++plane) {
			const float z = w.map->planes[plane].z, away = std::fabs(p[2] - z);
			float h;
			if (away >= near256 || !heightOn(w, static_cast<int>(plane), p[0], p[1], h)) continue;
			near256 = away;
			best = z + h;
		}
		out[i] = best;
	}
	return count;
}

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
	LUA->PushCFunction(Native_SetCameraInWater); LUA->SetField(-2, "SetCameraInWater");
	LUA->PushCFunction(Native_Flush); LUA->SetField(-2, "Flush");
	LUA->PushCFunction(Native_ClearRipples); LUA->SetField(-2, "ClearRipples");
	LUA->PushCFunction(Native_Shutdown); LUA->SetField(-2, "Shutdown");
	LUA->PushCFunction(Native_Stats); LUA->SetField(-2, "Stats");
	LUA->PushCFunction(Native_BodyWater); LUA->SetField(-2, "BodyWater");
	LUA->PushCFunction(Native_Heights); LUA->SetField(-2, "Heights");
	LUA->PushCFunction(Native_Drops); LUA->SetField(-2, "Drops");
	LUA->PushCFunction(Native_Burst); LUA->SetField(-2, "Burst");
	LUA->PushCFunction(Native_SetSpray); LUA->SetField(-2, "SetSpray");
	LUA->PushCFunction(Native_Clouds); LUA->SetField(-2, "Clouds");
	LUA->PushCFunction(Native_Runoff); LUA->SetField(-2, "Runoff");
	LUA->PushCFunction(Native_Wet); LUA->SetField(-2, "Wet");
	LUA->PushCFunction(Native_Foam); LUA->SetField(-2, "Foam");
	LUA->PushCFunction(Native_Landed); LUA->SetField(-2, "Landed");
	LUA->PushCFunction(Native_Rest); LUA->SetField(-2, "Rest");
	// What this build does, by name: 1 as the add-on knows it. BodySpray: bodies throw their clear
	// water by themselves (2: thin strands and small beads; 1, never shipped, made thick
	// ones); AnyDetail: 32 cells a side at every quality, shared out by the core; Foam 2: SetSpray takes
	// foam, and a fall leaves one cloud and one ring; Clouds 2: a breath is single bubbles that come out one
	// after another, and air under water does not hang on the splashes' strength; Wet 2: Wet takes zones.
	LUA->CreateTable();
	for (const char* name : { "BodyWater", "Heights", "HeldBodies", "Drops", "Burst", "SetSpray", "BodySpray", "Clouds", "Runoff", "Wet", "Foam", "Landed", "Rest", "AnyDetail" }) {
		const bool second = !std::strcmp(name, "BodySpray") || !std::strcmp(name, "Foam") || !std::strcmp(name, "Clouds") || !std::strcmp(name, "Wet");
		LUA->PushNumber(second ? 2 : 1);
		LUA->SetField(-2, name);
	}
	LUA->SetField(-2, "Can");
	LUA->PushNumber(6); LUA->SetField(-2, "Version");
	// The largest cells per tile Update draws correctly; it also tells Lua SetWaves takes step.
	LUA->PushNumber(2 * wave::kN); LUA->SetField(-2, "MaxDetail");
	// The most tiles SetSurface takes: since the large-water patch, open water costs a few bytes a
	// tile and a map's whole sea fits; Lua sends a larger surface to an older core no more.
	LUA->PushNumber(static_cast<double>(SurfaceLimits::Tiles)); LUA->SetField(-2, "MaxTiles");
	LUA->SetField(-2, "RTXWaterNative");
	LUA->Pop();
	g_owner = LUA;
	return 0;
}

GMOD_MODULE_CLOSE() {
	if (g_owner != LUA) return 0;
	stopWorker();
	{
		std::lock_guard lock(g_requestMutex);
		g_request.reset();
		g_input = {};  // the shapes too: the next Lua state counts anew
		g_spraySettings = quietSpray();
	}
	std::lock_guard state(g_state);
	destroyAll();
	dryAll(g_wetPlaces);
	g_airWanted = false;
	g_sim.reset();
	g_owner = nullptr;
	g_getContext = nullptr;
	g_materials = nullptr;
	return 0;
}
