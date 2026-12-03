// Write a matched render recipe with the other threads stopped (ADR 0309).
#include "render_recipe_write.h"
#include <windows.h>
#include <winternl.h>
#include <atomic>
#include <bit>
#include <cstring>
#include <limits>
#include <thread>
#include <vector>

namespace nl::engine_guard::render_recipes {
namespace {
constexpr unsigned kAttempts = 8;
constexpr auto kShortBuffer = static_cast<NTSTATUS>(0xC0000004u);  // STATUS_INFO_LENGTH_MISMATCH
using QuerySystem = decltype(&NtQuerySystemInformation);
std::atomic_flag g_writing = ATOMIC_FLAG_INIT;

// Toolhelp can build its snapshot on the process heap. A second thread can start between the initial list
// and the last suspension, so check the kernel's list again in the *same preallocated buffer* once stopped.
struct Inventory {
  QuerySystem query;
  const DWORD pid;
  std::vector<std::uint8_t> buffer;

  bool prepare() {
    ULONG needed = 0;
    if (query(SystemProcessInformation, nullptr, 0, &needed) != kShortBuffer || !needed) return false;
    constexpr ULONG slack = 65536;  // other processes can start threads between the two reads
    if (needed > std::numeric_limits<ULONG>::max() - slack) return false;
    buffer.resize(needed + slack);
    return true;
  }

  std::span<const SYSTEM_THREAD_INFORMATION> read(WriteOutcome& refusal) noexcept {
    ULONG used = 0;
    const NTSTATUS status = query(SystemProcessInformation, buffer.data(), static_cast<ULONG>(buffer.size()), &used);
    refusal = status == kShortBuffer ? WriteOutcome::busy : WriteOutcome::failed;
    if (status < 0 || used > buffer.size()) return {};
    std::size_t remaining = used;
    const std::uint8_t* at = buffer.data();
    while (remaining >= sizeof(SYSTEM_PROCESS_INFORMATION)) {
      const auto* process = reinterpret_cast<const SYSTEM_PROCESS_INFORMATION*>(at);
      const std::size_t record = process->NextEntryOffset ? process->NextEntryOffset : remaining;
      if (record < sizeof(*process) || record > remaining) return {};
      if (reinterpret_cast<std::uintptr_t>(process->UniqueProcessId) == pid) {
        if (process->NumberOfThreads > (record - sizeof(*process)) / sizeof(SYSTEM_THREAD_INFORMATION)) return {};
        return {reinterpret_cast<const SYSTEM_THREAD_INFORMATION*>(process + 1), process->NumberOfThreads};
      }
      at += record;
      remaining -= record;
    }
    return {};
  }
};

DWORD thread_id(const SYSTEM_THREAD_INFORMATION& thread) noexcept {
  return static_cast<DWORD>(reinterpret_cast<std::uintptr_t>(thread.ClientId.UniqueThread));
}

struct Peer {
  DWORD id;
  HANDLE handle;
};

struct Peers {
  std::vector<Peer> open;
  ~Peers() {
    for (const auto& peer : open) CloseHandle(peer.handle);  // all resumed before here
  }

  bool collect(std::span<const SYSTEM_THREAD_INFORMATION> threads, DWORD pid, DWORD self, WriteOutcome& refusal) {
    open.reserve(threads.size());
    for (const auto& entry : threads) {
      const DWORD id = thread_id(entry);
      if (id == self) continue;
      const HANDLE thread = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_QUERY_LIMITED_INFORMATION |
                                           SYNCHRONIZE, FALSE, id);
      if (!thread) {
        refusal = GetLastError() == ERROR_INVALID_PARAMETER ? WriteOutcome::busy : WriteOutcome::failed;
        return false;
      }
      open.push_back({id, thread});
      const DWORD owner = GetProcessIdOfThread(thread);
      if (owner != pid) {  // never stop a thread whose ID was reused by another process
        refusal = owner || WaitForSingleObject(thread, 0) == WAIT_OBJECT_0 ? WriteOutcome::busy : WriteOutcome::failed;
        return false;
      }
    }
    return open.size() + 1 == threads.size();  // the writer itself must occur in the kernel's list
  }

  bool all_present(std::span<const SYSTEM_THREAD_INFORMATION> threads, DWORD self) const noexcept {
    if (threads.size() != open.size() + 1) return false;
    for (std::size_t i = 0; i < threads.size(); ++i) {
      const DWORD id = thread_id(threads[i]);
      if (id == self) continue;
      std::size_t j = 0;
      while (j < open.size() && open[j].id != id) ++j;
      if (j == open.size()) return false;
    }
    return true;
  }
};

struct Site {
  std::uint8_t* match;
  std::span<const std::uint8_t> observed;
  std::size_t offset;
  std::span<const std::uint8_t> replacement;
};

bool copy_code(std::uint8_t* to, const std::uint8_t* from, std::size_t size) noexcept {
  __try {
    std::memcpy(to, from, size);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

bool readable_site(const Site& site) noexcept {
  const auto start = reinterpret_cast<std::uintptr_t>(site.match);
  const auto where = start + site.offset;
  for (auto at = start; at < start + site.observed.size();) {
    MEMORY_BASIC_INFORMATION mem{};
    if (!VirtualQuery(reinterpret_cast<const void*>(at), &mem, sizeof(mem)) ||
        mem.State != MEM_COMMIT || (mem.Protect & PAGE_GUARD)) return false;
    const DWORD access = mem.Protect & 0xff;
    const bool executable = access == PAGE_EXECUTE_READ || access == PAGE_EXECUTE_WRITECOPY || access == PAGE_EXECUTE_READWRITE;
    if (!executable && access != PAGE_READONLY && access != PAGE_READWRITE && access != PAGE_WRITECOPY) return false;
    const auto end = reinterpret_cast<std::uintptr_t>(mem.BaseAddress) + mem.RegionSize;
    if (end <= at) return false;
    // The surrounding pattern can span readable regions. Only the bytes we write need one executable
    // protection: restoring a single old value across unlike pages would change a neighbour.
    if (at <= where && where < end && (!executable || site.replacement.size() > end - where)) return false;
    at = end;
  }
  return true;
}

WriteOutcome replace_stopped(const Site& site) noexcept {
  if (!readable_site(site)) return WriteOutcome::failed;
  auto* where = site.match + site.offset;
  const auto size = site.replacement.size();
  const auto end = site.offset + size;
  __try {
    if (std::memcmp(site.match, site.observed.data(), site.offset) ||
        std::memcmp(site.match + end, site.observed.data() + end, site.observed.size() - end))
      return WriteOutcome::failed;
    if (std::memcmp(where, site.replacement.data(), size) == 0) return WriteOutcome::already;
    if (std::memcmp(where, site.observed.data() + site.offset, size)) return WriteOutcome::failed;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return WriteOutcome::failed;
  }
  DWORD old = 0, ignored = 0;
  if (!VirtualProtect(where, size, PAGE_EXECUTE_READWRITE, &old)) return WriteOutcome::failed;
  if (copy_code(where, site.replacement.data(), size) && FlushInstructionCache(GetCurrentProcess(), where, size) &&
      VirtualProtect(where, size, old, &ignored)) return WriteOutcome::applied;
  // No thread has resumed. If writing, flushing or restoring protection failed, put the saved code back.
  copy_code(where, site.observed.data() + site.offset, size);
  FlushInstructionCache(GetCurrentProcess(), where, size);
  VirtualProtect(where, size, old, &ignored);
  return WriteOutcome::failed;
}

WriteOutcome attempt(Inventory& inventory, const Site& site) {
  WriteOutcome outcome = WriteOutcome::failed;
  if (!inventory.prepare()) return outcome;
  const auto first = inventory.read(outcome);
  const DWORD self = GetCurrentThreadId();
  Peers peers;
  if (first.empty() || !peers.collect(first, inventory.pid, self, outcome)) return outcome;

  // From the first SuspendThread to the last ResumeThread: only the open handles, kernel calls, stack and
  // preallocated storage. GetThreadContext waits for the suspension to take effect. Keep exactly one
  // suspension per handle, even for a thread which already had a suspend count.
  std::size_t stopped = 0;
  const auto begin = reinterpret_cast<std::uintptr_t>(site.match) + site.offset;
  bool clear = true;
  while (stopped < peers.open.size()) {
    const HANDLE thread = peers.open[stopped].handle;
    CONTEXT context{};
    context.ContextFlags = CONTEXT_CONTROL;
    if (SuspendThread(thread) != static_cast<DWORD>(-1)) {
      ++stopped;
      if (GetThreadContext(thread, &context)) {
        if (context.Rip < begin || context.Rip - begin >= site.replacement.size()) continue;
        outcome = WriteOutcome::busy;
        clear = false;
        break;
      }
    }
    outcome = WaitForSingleObject(thread, 0) == WAIT_OBJECT_0 ? WriteOutcome::busy : WriteOutcome::failed;
    clear = false;
    break;
  }
  if (clear) {
    const auto second = inventory.read(outcome);
    if (!second.empty()) outcome = peers.all_present(second, self) ? replace_stopped(site) : WriteOutcome::busy;
  }
  while (stopped) {
    const HANDLE thread = peers.open[--stopped].handle;
    if (ResumeThread(thread) == static_cast<DWORD>(-1) && WaitForSingleObject(thread, 0) != WAIT_OBJECT_0)
      outcome = WriteOutcome::failed;
  }
  return outcome;
}

WriteResult write_on_worker(const Site& site) noexcept {
  WriteResult result{WriteOutcome::failed, 0};
  try {
    const auto entry = GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQuerySystemInformation");
    if (!entry) return result;
    Inventory inventory{std::bit_cast<QuerySystem>(entry), GetCurrentProcessId(), {}};
    for (unsigned n = 1; n <= kAttempts; ++n) {
      if (n > 1) Sleep(1);  // let the renderer leave the instruction and refresh the thread list
      result = {attempt(inventory, site), n};
      if (result.outcome != WriteOutcome::busy) break;
    }
  } catch (...) {
    result.outcome = WriteOutcome::failed;  // allocation happens only while all peers can run
  }
  return result;
}
}  // namespace

WriteResult write_verified(std::uint8_t* match, std::span<const std::uint8_t> observed, std::size_t write_offset,
                           std::span<const std::uint8_t> replacement) noexcept {
  if (!match || replacement.empty() || write_offset > observed.size() ||
      replacement.size() > observed.size() - write_offset ||
      observed.size() > std::numeric_limits<std::uintptr_t>::max() - reinterpret_cast<std::uintptr_t>(match))
    return {WriteOutcome::failed, 0};
  // install serializes the two realms. Also keep two direct callers in this image from suspending each other.
  if (g_writing.test_and_set(std::memory_order_acquire)) return {WriteOutcome::busy, 0};
  WriteResult result{WriteOutcome::failed, 0};
  try {
    // The load overlay and watchdog can suspend the opening thread to sample its stack. Doing the write on
    // that thread could leave it and a sampler suspended by one another. Neither sampler targets this worker.
    const Site site{match, observed, write_offset, replacement};
    std::thread worker([&] { result = write_on_worker(site); });
    worker.join();
  } catch (...) {
    result.outcome = WriteOutcome::failed;
  }
  g_writing.clear(std::memory_order_release);
  return result;
}
}  // namespace nl::engine_guard::render_recipes
