// A render matrix pop that would empty its stack is refused (ADR 0292).
//
// GMod's material system keeps eleven matrix stacks in each render context (view, projection, eight unused, model),
// each with a base entry. CMatRenderContextBase::PopMatrix pops while the current stack holds one entry or more: one
// pop too many leaves the stack empty, and the engine warns ("CMatRenderContextBase::PopMatrix: Underflow!") only on
// the pop after that. With threaded rendering the next frame's BeginQueue copies the hardware context's stacks into
// the queued context, and copying an empty one fails: Error("CUtlStack::EnsureCapacity ran out of memory!"), the
// "Engine Error" window, and the game ends. A field game of 2026-12-01 ended so when the player model selector opened:
// the hardware context's view stack was empty at BeginQueue. One pop too many comes from code that ends a camera it
// did not start (cam.End3D or cam.End2D after an error, an add-on's unmatched closer) or from any native caller.
//
// The guard wraps PopMatrix in the vtables of CMatRenderContext (the hardware context: the render thread's, or the
// main thread's when rendering is not threaded) and CMatQueuedRenderContext (where the main thread records) and
// refuses a pop when the current stack holds one entry or fewer: the stack keeps its base entry, as the engine itself
// does below one, and nothing is queued for the render thread. Every other pop runs the engine's own code unchanged.
//
// The two slots are found by machine code, never by address, and only where sure (find_slots): the hardware slot's
// code reads the mode and the stack's count as below and warns with the engine's underflow text; the queued slot calls
// a function with the same code (the base class's pop) for its own stacks before it queues the call; both slots have
// the same index, and both codes read the same layout. Anything else leaves the game as it was and says why. Remix
// starts only, like the colour cap. With the launch option -nl_matrix_guard_off it is not installed (tests).
//
// Tests in the game: GMod refuses an unmatched Lua closer itself ("cam.End3D underflow"), so only native code pops one
// too many. With -nl_matrix_guard_test, nlengineguard.MatrixGuardTest(n) makes the main thread's next n pops of the view
// stack happen twice, as a native caller with one pop too many would; with -nl_matrix_guard_passive as well the guard
// refuses nothing (it counts what it would have refused), so the game ends as the field's did.
//
// A refused pop is counted (Lua: nlengineguard.MatrixGuard()) and, for the process's first eight, written to
// garrysmod/data/native-loader/matrix-stack-guard.log with its stack, its context, its caller (module+offset) and,
// on the main thread, the running Lua (the client's and the menu's states, read with lua_shared's lua_getstack and
// lua_getinfo). The refused pop is often not the extra one: an extra pop deeper in the stack goes through, and the
// stack's own owner's last pop is refused. So after the first refusal the guard also notes the main thread's pops made
// while Lua runs (their stack, count, caller and Lua line, the last 32) until eight refusals are written, and each
// later record lists them: the unmatched closer is among them. The game's console says the first refusal of each
// caller once. Nothing is read or written for a pop that is not refused, before the first refusal.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

namespace nl::engine_guard::matrix_guard {

inline constexpr std::int32_t kModes = 11;      // InitializeFrom copies eleven stacks: MATERIAL_VIEW .. MATERIAL_MODEL
inline constexpr std::size_t kMaxSlots = 512;   // a render context's vtable is read this far at most
inline constexpr std::size_t kCoreReach = 0x10;  // PopMatrix's core starts this close to its function's start
inline constexpr std::size_t kRecords = 8;      // refusals written to the log with their details
inline constexpr std::size_t kTrace = 32;       // pops from Lua kept after the first refusal

// Where a render context keeps its matrix mode and its stacks' counts, as PopMatrix's code reads them.
struct Layout {
  std::uint32_t mode = 0;   // the current matrix mode: an int at [context + mode]
  std::uint32_t count = 0;  // the current stack's count: an int at [context + count + (mode << shift)]
  std::uint8_t shift = 0;   // a stack is 1 << shift bytes
  bool found() const noexcept { return shift != 0; }
  bool operator==(const Layout& other) const noexcept {
    return mode == other.mode && count == other.count && shift == other.shift;
  }
};

// PopMatrix's core at code[0], `size` readable bytes, `rva` its address in the image:
//   mov r8,rcx; movsxd rcx,dword [rcx+mode]; shl rcx,shift; mov eax,[rcx+r8+count]; cmp eax,1; jge; lea rcx,[rip+text]
// The layout it reads, when `text` (an RVA) is the engine's underflow text: `underflow` answers that (the image's
// read-only data holds "PopMatrix: Underflow" there). An empty layout otherwise.
using IsUnderflow = bool (*)(const void* context, std::uintptr_t text_rva);
Layout parse_core(const std::uint8_t* code, std::size_t size, std::uintptr_t rva, IsUnderflow underflow,
                  const void* context) noexcept;

// The two slots in a mapped image (sections at their virtual addresses; vtables' pointers relative to loaded_base, as
// queue_check::find_vtable gives them; `hardware_slots` and `queued_slots` may be read).
struct Slots {
  std::size_t slot = SIZE_MAX;   // PopMatrix's index, the same in both vtables
  std::uintptr_t hardware_rva = 0;  // CMatRenderContext's PopMatrix
  std::uintptr_t queued_rva = 0;    // CMatQueuedRenderContext's PopMatrix
  std::uintptr_t base_rva = 0;      // the base class's pop it calls for its own stacks
  Layout layout;
  std::string reason;  // empty when each was found exactly once and they agree
  bool found() const noexcept { return reason.empty(); }
};
Slots find_slots(const std::uint8_t* image, std::uintptr_t loaded_base, const std::uintptr_t* hardware,
                 std::size_t hardware_slots, const std::uintptr_t* queued, std::size_t queued_slots) noexcept;

// Whether a pop is refused: the current mode is a stack's (0 <= mode < kModes) and that stack holds one entry or
// fewer. A mode outside the stacks is left to the engine.
bool refuse(std::int32_t mode, std::int32_t count) noexcept;

struct Status {
  bool installed = false;
  std::string reason;            // "installed", "installed by the other copy of this module", or why not
  std::uint64_t refused = 0;     // pops refused, both contexts (passive: pops it would have refused)
  std::uint64_t queued = 0;      // of them, in the main thread's queued context
  std::size_t slot = SIZE_MAX;   // PopMatrix's vtable index
};

// Tests (-nl_matrix_guard_test): whether this start may call test(); test(n) makes the main thread's next n pops of
// the view stack happen twice (n at most 16). False when the option is absent or the guard is not installed here.
bool test_enabled() noexcept;
bool test(int pops) noexcept;

// The Lua states whose running code a refusal names: the module gives the client's and the menu's as lua_shared has
// them now (it has its interface). Asked on the main thread only, while a pop is refused or traced. The copy that owns
// the slots uses its own; set before install().
using LuaStates = std::size_t (*)(void* states[], std::size_t room);
void set_lua_states(LuaStates source) noexcept;

// Wraps the two slots of the loaded materialsystem.dll. Idempotent, also across the client and the server copy of
// this module; pins this module first (the slots point into it for the process's lifetime). Does nothing without the
// Remix runtime as d3d9.dll, or with -nl_matrix_guard_off. Call on the main thread (its id is kept). Never throws.
Status install() noexcept;
Status status() noexcept;

}  // namespace nl::engine_guard::matrix_guard
