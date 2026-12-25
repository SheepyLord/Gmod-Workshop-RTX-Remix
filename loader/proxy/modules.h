#pragma once
// Module hooks. RTX sessions (M5, ADR 0010): a DLL-load watcher that applies patch sets to engine
// DLLs as they are mapped (before their code runs), and import hooks on LoadLibrary* that load a
// package's replacement for an overridden module in bin\win64 (stdshader_dx6.dll). Sessions without a
// runtime (ADR 0013): import hooks on filesystem_stdio.dll's FindFirstFile*/FindNextFile* that leave
// the add-on folders of requires_remix packages out of its searches of garrysmod\addons, so GMod
// does not mount them. Every session (ADR 0024): the same LoadLibrary* hooks load what a package's
// binary module needs (its runtime DLL in garrysmod\lua\bin) by absolute path just before the game
// loads the module, since Windows would look for it next to gmod.exe. Installed for the rest of the
// process; uninstall() is for rollback before commit.

#include "nl/render_recipes.h"

#include <filesystem>
#include <string>
#include <utility>
#include <vector>

namespace nl::proxy::modules {

struct PatchGroup {
  manifest::PatchSet set;
  bool reviewed_owner = false;  // the complete manifest group passed ADR 0052 on the active owner
  std::string signed_source;    // pre-quoted report fields for a signed group, empty for a manifest
};
struct Setup {
  std::filesystem::path root;                     // the game root (absolute)
  std::vector<PatchGroup> patch_sets;     // empty if not allowed this session
  std::vector<std::pair<std::string, std::filesystem::path>> overrides;  // module -> absolute replacement
  std::vector<std::string> hidden_addons;         // folder names under garrysmod\addons to leave out (no runtime)
  std::string accelerator_marker;                // verified grant held by this process, basename only
  // Absolute module path -> absolute paths loaded before it, in order, when a game module loads it.
  std::vector<std::pair<std::filesystem::path, std::vector<std::filesystem::path>>> dependencies;
  // Exact read-only paths presented differently to filesystem_stdio.dll only. Native archives
  // get inert display GMAs; the addon menu gets the native-package styling overlay (ADR 0039).
  std::vector<std::pair<std::filesystem::path, std::filesystem::path>> read_redirects;
  std::string session_json_base;                  // fields written ahead of the results in session.json
  // Absolute path of the verified package layer DLL when requested. For diagnostics only.
  std::filesystem::path reshade_library;
};

// Registers the watcher and hooks the modules already loaded. False (with `error`) if it cannot;
// nothing stays changed then. Refused while an earlier install() is active; after uninstall() it
// installs afresh. No hooks' state is ever freed, so a hook running on another thread, or one an
// import slot still points at, always reaches the original function.
bool install(Setup setup, std::string& error);
// Prepare immutable matchers, result slots and initial mapped-target observations. Only commit publishes them.
std::size_t prepare_signed(const render_recipes::Verified& verified);
void publish_signed() noexcept;
#ifdef NL_TEST_HOOKS
bool inside_notification_for_test() noexcept;
void writer_barrier_for_test(void* ready, void* resume) noexcept;
#endif
// Undoes install() (unregisters the watcher, makes every hook a pass-through, restores hooked
// imports). Only before commit. Safe to call when install() failed or never ran.
void uninstall() noexcept;
// The results so far, as the JSON written to garrysmod/data/native-loader/session.json.
std::string results_json();
// Wake the single report writer. No notification waits for or performs file I/O.
void write_session_json() noexcept;
// Wake the writer and wait, at most `timeout_ms`, until a snapshot taken after this call is on disk (or
// its write failed and was logged). Outside the loader lock only: start-up calls it before it hands control
// back to the game, so a crash at a later DLL's load leaves at least start-up's rows (ADR 0311).
bool flush_session_json(unsigned long timeout_ms) noexcept;

// Points `module`'s imports of `function` (from KERNEL32, KERNELBASE or an api-ms-win-core-libraryloader
// or -file set) at `replacement`. Returns how many entries changed. Exposed for tests.
int hook_imports(void* module, const char* function, void* replacement);

}  // namespace nl::proxy::modules
