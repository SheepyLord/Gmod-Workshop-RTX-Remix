// Requests pending at a Lua shutdown no longer hold the main thread (ADR 0402; gmod-turbo's "FastDisconnect", our way).
//
// When a realm's Lua closes (disconnect, a map change, quit), lua_shared's CLuaInterface::Shutdown calls Cancel, slot 3
// of the ILuaThreadedCall sub-object at +0x20, on every request still pending: CLuaCurlHTTPRequest (http.Fetch, HTTP;
// client.dll and server.dll) and CPlaySoundThread (sound.PlayURL; client.dll). The engine's Cancel sets the request's
// cancel flag (HTTP only), joins its worker thread and deletes the request, all on the main thread. The HTTP worker
// reads the flag between selects of at most 1 s, so each pending request costs up to 1 s; a PlayURL worker waits in
// BASS_StreamCreateURL, which nothing cancels, so a stream that answers and then sends nothing holds the main thread
// until its server closes (measured 24.8 s with a server holding 30 s). Leaving a game froze that long.
//
// Here the engine's Cancel runs on a thread of its own: the wrapper sets the cancel flag as the engine's first step
// does, starts the thread, waits for it at most kWaitMs and returns. A request that ends quickly is cancelled exactly as
// before; one that does not finishes in the background. Safe because nothing after Cancel touches the request, the
// worker and the deletion touch only the request, curl and BASS, and the requests' destructors free their Lua
// reference only when its state id equals the realm's current one, which the engine increments before it closes the
// state (read in the public, dev and x86-64 builds of client.dll and server.dll): a late destructor leaves Lua alone.
// The DLL whose code such a thread runs is pinned at the first hand-over, so the engine's unload at quit leaves it.
//
// Found only where sure: each class's vtable by RTTI (exactly one with the complete object locator at offset 0x20),
// slot 3's exact code (call offsets apart), both classes of a DLL calling the same join. Anything else leaves that
// slot as it is and says why. One aligned store per slot; the module pins itself first.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

namespace nl::engine_guard::threaded_cancel {

inline constexpr std::uint32_t kSubObject = 0x20;  // the ILuaThreadedCall sub-object's offset in both classes
inline constexpr std::size_t kCancelSlot = 3;
inline constexpr unsigned kWaitMs = 50;  // how long the main thread waits for a cancel before handing it over

enum class Kind { none, http, playurl };

// What slot 3's code is, from its bytes: the kind, the join call's target (an address, from `address`, where `code`
// is or would be loaded) and, for HTTP, the cancel flag's offset from the ILuaThreadedCall pointer.
struct Shape {
  Kind kind = Kind::none;
  std::uintptr_t join = 0;
  int flag = -1;
};
Shape classify(const std::uint8_t* code, std::size_t size, std::uintptr_t address) noexcept;

// The vtable of RTTI class `rtti_name` whose complete object locator has `offset`, in an image mapped with its sections
// at their virtual addresses; `loaded_base` is what its pointers are relative to. Exactly one, else nullptr.
const std::uintptr_t* find_vtable(const std::uint8_t* image, std::uintptr_t loaded_base, const char* rtti_name,
                                  std::uint32_t offset) noexcept;

// A DLL's slots as they would be wrapped: for client.dll HTTP and PlayURL, for server.dll HTTP. Each address is the
// slot's own (in the image as mapped), 0 when not found. A slot whose pointer `already` accepts (a wrapper of this
// module's) is found with its flag set and no shape.
using Already = bool (*)(std::uintptr_t pointer);
struct Plan {
  std::uintptr_t http_slot = 0;
  std::uintptr_t playurl_slot = 0;
  Shape http;
  Shape playurl;
  bool http_wrapped = false;
  bool playurl_wrapped = false;
  std::string reason;  // empty when every slot asked for was found
};
Plan plan(const std::uint8_t* image, std::uintptr_t loaded_base, bool with_playurl, Already already = nullptr) noexcept;

struct Status {
  bool installed = false;    // at least one slot wrapped, by this copy or the other
  std::string reason;        // "installed", "installed by the other copy of this module", or why not
  unsigned slots = 0;        // slots wrapped: client HTTP, client PlayURL, server HTTP
  std::uint64_t quick = 0;   // cancels that ended within kWaitMs (as before)
  std::uint64_t handed = 0;  // cancels left to their own thread
  std::uint64_t finished = 0;  // of those, the ones whose thread has finished
};

// Wraps the slots of the loaded client.dll and server.dll. Idempotent, also across the client and the server copy of
// this module and across realms (a slot not found at the first realm's load is looked for at the next). Off with the
// launch option -nl_threaded_cancel_off. Never throws.
Status install() noexcept;
Status status() noexcept;

// The wrapper's logic for one call, for tests: `engine` is the engine's Cancel, `flag` the offset to set first (or -1),
// `owner` the DLL to pin at a hand-over (or null). Returns true when the cancel ended within `wait_ms`.
using CancelFn = void (*)(void* self);
bool cancel_for_test(CancelFn engine, void* self, int flag, void* owner, unsigned wait_ms) noexcept;

}  // namespace nl::engine_guard::threaded_cancel
