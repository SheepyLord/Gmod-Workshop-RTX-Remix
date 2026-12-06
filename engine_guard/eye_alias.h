// Source eyes' irises on the default, prerelease and dev branches (GitHub issue 1 again, ADR 0341).
//
// Under RTX the RTX fixes' fixed-function stdshader_dx6.dll draws every Source eye and, for the iris, asks the fixes'
// client module to write stage 1's camera-space TexGen: it finds that module with
// GetModuleHandleA("gmcl_RTXFixesBinary_win64.dll") and its helper with GetProcAddress("RTX_SetEyeTexGenState")
// (ADR 0220). The runtime recognizes an eye only by that TexGen. On the default, prerelease and dev branches the
// fixes' client module is gmcl_RTXFixesBinaryMain_win64.dll (ADR 0309), so the lookup finds nothing, no eye gets its
// TexGen and the runtime draws every eye as a plain sclera, irises gone.
//
// The shader DLL ships prebuilt. Its import of GetModuleHandleA is pointed at `lookup`, which answers that one name
// with gmcl_RTXFixesBinaryMain_win64.dll when no module of the asked name is loaded, and passes every call through
// otherwise: on the x86-64 branch, where the asked module is loaded, nothing changes. Only a stdshader_dx6.dll that
// holds the helper's name (the fixes' build) is changed; the game's own is left alone. This module is pinned when it
// installs the alias, so the function the import points at stays loaded with the shader DLL.
#pragma once

#include <cstdint>
#include <string>

#include <windows.h>

namespace nl::engine_guard::eye_alias {

inline constexpr const char* kShaderModule = "stdshader_dx6.dll";
inline constexpr const char* kFixesX86 = "gmcl_RTXFixesBinary_win64.dll";
inline constexpr const char* kFixesMain = "gmcl_RTXFixesBinaryMain_win64.dll";
inline constexpr const char* kHelper = "RTX_SetEyeTexGenState";

// True when a lookup asks for the x86-64 branch's fixes module by name (any case; a path is not that name).
bool asks_for_fixes(const char* name) noexcept;

// The import address table slot through which the image at `module` calls `function` of `dll` (names in any case),
// or nullptr. Imports by ordinal are not matched.
void** find_import(HMODULE module, const char* dll, const char* function) noexcept;

// True when one of the image's readable sections holds `text` (its bytes, without the terminating NUL).
bool image_has_text(HMODULE module, const char* text) noexcept;

// What the shader DLL's GetModuleHandleA calls now go to: the original, and the alias for that one name.
HMODULE WINAPI lookup(LPCSTR name);

struct Status {
  bool installed = false;
  std::string reason;  // "installed", "installed by the other copy of this module", or why not
};

// Points the loaded stdshader_dx6.dll's GetModuleHandleA at `lookup` (every realm's load; idempotent).
Status install();
// The same for a given image (the tests' stand-in shader DLL).
Status install_into(HMODULE shader);

// Lookups answered with the default-branch module.
std::uint64_t answered() noexcept;

}  // namespace nl::engine_guard::eye_alias
