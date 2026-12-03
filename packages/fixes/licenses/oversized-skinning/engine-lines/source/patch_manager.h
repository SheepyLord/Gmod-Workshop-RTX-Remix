#pragma once
#ifdef _WIN64

#include <Windows.h>
#include "patch_group.h"
#include <vector>
#include <string>

struct PatchPart {
	std::string name;
	std::vector<const PatchGroup::Locator*> locators;
};

struct ResolvedPatchPart {
	const PatchGroup::Locator* locator = nullptr;
	void* address = nullptr;
	std::vector<uint8_t> originalBytes;
};

struct PatchEntry {
	std::string name;
	std::string moduleName;
	std::vector<PatchPart> parts;
	std::vector<uint8_t> patchBytes;
	std::vector<ResolvedPatchPart> targets;
	void* resolvedModuleBase = nullptr;
	bool applied = false;
};

class PatchManager {
public:
	static PatchManager& Instance();

	// Rows are grouped by switch, then by part. Each part has ordered fallbacks.
	template<size_t N>
	void RegisterTable(const PatchGroup::Locator (&rows)[N]) {
		RegisterTable(rows, N);
	}

	// Resolve all patch addresses (call after DLLs are loaded)
	void ResolveAll();

	// Apply/restore individual patches by name
	bool ApplyPatch(const std::string& name);
	bool RestorePatch(const std::string& name);

	// Apply/restore all registered patches
	void ApplyAll();
	void RestoreAll();

	// Check if a patch is currently applied
	bool IsApplied(const std::string& name) const;

	// Toggle a patch on/off
	void SetPatchEnabled(const std::string& name, bool enabled);

private:
	PatchManager() = default;
	PatchManager(const PatchManager&) = delete;
	PatchManager& operator=(const PatchManager&) = delete;

	PatchEntry* FindPatch(const std::string& name);
	const PatchEntry* FindPatch(const std::string& name) const;

	void RegisterTable(const PatchGroup::Locator* rows, size_t count);
	bool ChangePatch(const std::string& name, bool enable);

	std::vector<PatchEntry> m_patches;
};

#endif // _WIN64
