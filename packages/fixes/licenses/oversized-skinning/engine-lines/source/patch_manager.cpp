#ifdef _WIN64

#include "patch_manager.h"
#include "engine_line.h"
#include "e_utils.h"
#include <tier0/dbg.h>
#include <algorithm>
#include <cstring>
#include <iterator>

namespace {

constexpr size_t kMaxPatchBytes = 64;
constexpr size_t kMaxExpectedBytes = 128;
constexpr int kMaxOffsetSearchRadius = 64;
constexpr int kMaxPatchOffsetMagnitude = 4096;

using PatchGroup::SignatureByte;
using PatchGroup::ParseSignature;

struct MemoryRange {
	uint8_t* begin;
	size_t length;
};

bool IsRangeInModule(const DynLibInfo& module, const void* address, size_t length) {
	const uintptr_t moduleBegin = reinterpret_cast<uintptr_t>(module.baseAddress);
	const uintptr_t rangeBegin = reinterpret_cast<uintptr_t>(address);

	if (!module.baseAddress
		|| module.memorySize == 0
		|| moduleBegin > UINTPTR_MAX - module.memorySize)
	{
		return false;
	}

	const uintptr_t moduleEnd = moduleBegin + module.memorySize;
	return rangeBegin >= moduleBegin
		&& rangeBegin < moduleEnd
		&& length <= moduleEnd - rangeBegin;
}

template<class Bytes>
bool BytesMatch(const void* address, const Bytes& expectedBytes) {
	return address && expectedBytes.size() &&
		memcmp(address, std::data(expectedBytes), expectedBytes.size()) == 0;
}

bool GetExecutableRanges(
	const DynLibInfo& module,
	std::vector<MemoryRange>& ranges)
{
	ranges.clear();
	if (!IsRangeInModule(module, module.baseAddress, sizeof(IMAGE_DOS_HEADER))) {
		return false;
	}

	auto* const moduleBase = static_cast<uint8_t*>(module.baseAddress);
	auto* const dosHeader = reinterpret_cast<IMAGE_DOS_HEADER*>(moduleBase);
	if (dosHeader->e_magic != IMAGE_DOS_SIGNATURE || dosHeader->e_lfanew < 0) {
		return false;
	}

	const uintptr_t ntAddress =
		reinterpret_cast<uintptr_t>(moduleBase)
		+ static_cast<uintptr_t>(dosHeader->e_lfanew);
	auto* const ntHeaders = reinterpret_cast<IMAGE_NT_HEADERS64*>(ntAddress);
	if (!IsRangeInModule(module, ntHeaders, sizeof(*ntHeaders))
		|| ntHeaders->Signature != IMAGE_NT_SIGNATURE
		|| ntHeaders->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC
		|| ntHeaders->FileHeader.NumberOfSections == 0
		|| ntHeaders->FileHeader.NumberOfSections > 96)
	{
		return false;
	}

	auto* const firstSection = IMAGE_FIRST_SECTION(ntHeaders);
	const size_t sectionTableSize =
		static_cast<size_t>(ntHeaders->FileHeader.NumberOfSections)
		* sizeof(IMAGE_SECTION_HEADER);
	if (!IsRangeInModule(module, firstSection, sectionTableSize)) {
		return false;
	}

	for (WORD index = 0;
		index < ntHeaders->FileHeader.NumberOfSections;
		++index)
	{
		const IMAGE_SECTION_HEADER& section = firstSection[index];
		if ((section.Characteristics & IMAGE_SCN_MEM_EXECUTE) == 0) {
			continue;
		}

		size_t sectionSize = (std::max)(
			static_cast<size_t>(section.Misc.VirtualSize),
			static_cast<size_t>(section.SizeOfRawData));
		if (section.VirtualAddress >= module.memorySize) {
			continue;
		}

		sectionSize = (std::min)(
			sectionSize,
			module.memorySize - static_cast<size_t>(section.VirtualAddress));
		if (sectionSize == 0) {
			continue;
		}

		ranges.push_back({
			moduleBase + section.VirtualAddress,
			sectionSize
		});
	}

	return !ranges.empty();
}

bool IsRangeInExecutableSection(
	const std::vector<MemoryRange>& executableRanges,
	const void* address,
	size_t length)
{
	const uintptr_t rangeBegin = reinterpret_cast<uintptr_t>(address);
	for (const MemoryRange& range : executableRanges) {
		const uintptr_t sectionBegin =
			reinterpret_cast<uintptr_t>(range.begin);
		if (sectionBegin > UINTPTR_MAX - range.length) {
			continue;
		}
		const uintptr_t sectionEnd = sectionBegin + range.length;
		if (rangeBegin >= sectionBegin
			&& rangeBegin < sectionEnd
			&& length <= sectionEnd - rangeBegin)
		{
			return true;
		}
	}
	return false;
}

std::vector<void*> FindSignatureMatches(
	const std::vector<MemoryRange>& executableRanges,
	const std::vector<SignatureByte>& signature)
{
	std::vector<void*> matches;

	for (const MemoryRange& range : executableRanges) {
		PatchGroup::ScanRange(range.begin, range.length, signature,
			[&](size_t offset) { matches.push_back(range.begin + offset); });
	}

	return matches;
}

bool AddSignedOffset(
	uintptr_t address,
	int offset,
	uintptr_t& result)
{
	if (offset < 0) {
		const uintptr_t magnitude =
			static_cast<uintptr_t>(-static_cast<int64_t>(offset));
		if (address < magnitude) {
			return false;
		}
		result = address - magnitude;
		return true;
	}

	const uintptr_t magnitude = static_cast<uintptr_t>(offset);
	if (address > UINTPTR_MAX - magnitude) {
		return false;
	}
	result = address + magnitude;
	return true;
}

std::vector<void*> FindValidatedPatchAddresses(
	const DynLibInfo& module,
	const std::vector<MemoryRange>& executableRanges,
	const std::vector<void*>& signatureAddresses,
	const PatchGroup::Locator& locator,
	size_t patchLength)
{
	std::vector<void*> validAddresses;
	const int radius = locator.offsetSearchRadius;
	const size_t validationLength =
		(std::max)(patchLength, locator.expectedBytes.size());

	for (void* signatureAddress : signatureAddresses) {
		for (int candidateOffset = locator.offset - radius;
			candidateOffset <= locator.offset + radius;
			++candidateOffset)
		{
			uintptr_t candidateValue = 0;
			if (!AddSignedOffset(
				reinterpret_cast<uintptr_t>(signatureAddress),
				candidateOffset,
				candidateValue))
			{
				continue;
			}

			void* const candidateAddress =
				reinterpret_cast<void*>(candidateValue);

			if (!IsRangeInModule(module, candidateAddress, validationLength)
				|| !IsRangeInExecutableSection(
					executableRanges,
					candidateAddress,
					validationLength)
				|| !BytesMatch(candidateAddress, locator.expectedBytes))
			{
				continue;
			}

			if (std::find(
				validAddresses.begin(),
				validAddresses.end(),
				candidateAddress) == validAddresses.end())
			{
				validAddresses.push_back(candidateAddress);
			}
		}
	}

	return validAddresses;
}

bool RangesOverlap(
	const void* firstAddress,
	size_t firstLength,
	const void* secondAddress,
	size_t secondLength)
{
	const uintptr_t firstBegin =
		reinterpret_cast<uintptr_t>(firstAddress);
	const uintptr_t secondBegin =
		reinterpret_cast<uintptr_t>(secondAddress);

	if (firstBegin > UINTPTR_MAX - firstLength
		|| secondBegin > UINTPTR_MAX - secondLength)
	{
		return true;
	}

	return firstBegin < secondBegin + secondLength
		&& secondBegin < firstBegin + firstLength;
}

} // namespace

// Entry and data-site scans use the same executable-section bounds and byte
// grammar as PatchManager, but have no nearby-target or fallback rule.
void* ScanUniqueSignature(const void* handle, const char* signature, const char* name) {
	DynLibInfo module{};
	std::vector<SignatureByte> parsed;
	std::vector<MemoryRange> ranges;
	if (!GetLibraryInfo(handle, module) || !ParseSignature(signature, parsed)
		|| !GetExecutableRanges(module, ranges))
		return nullptr;

	const auto matches = FindSignatureMatches(ranges, parsed);
	if (matches.size() > 1)
		Warning("[gmRTX] %s signature is ambiguous (%zu matches)\n", name, matches.size());
	return matches.size() == 1 ? matches.front() : nullptr;
}

bool CodeSignatureAt(const void* handle, const void* address, const char* signature) {
	DynLibInfo module{};
	std::vector<SignatureByte> parsed;
	std::vector<MemoryRange> ranges;
	if (!GetLibraryInfo(handle, module) || !ParseSignature(signature, parsed)
		|| !GetExecutableRanges(module, ranges) || !IsRangeInExecutableSection(ranges, address, parsed.size()))
		return false;

	return PatchGroup::MatchesAt(static_cast<const uint8_t*>(address), parsed);
}

PatchManager& PatchManager::Instance() {
	static PatchManager instance;
	return instance;
}

static bool ValidLocator(const PatchGroup::Locator& row, const PatchEntry& patch) {
	std::vector<SignatureByte> parsed;
	return *row.part && *row.description && patch.moduleName == row.module &&
		std::equal(row.patchBytes.begin(), row.patchBytes.end(), patch.patchBytes.begin(), patch.patchBytes.end()) &&
		ParseSignature(row.signature, parsed) &&
		row.expectedBytes.size() >= patch.patchBytes.size() &&
		row.expectedBytes.size() <= kMaxExpectedBytes &&
		row.offsetSearchRadius >= 0 && row.offsetSearchRadius <= kMaxOffsetSearchRadius &&
		row.offset >= -kMaxPatchOffsetMagnitude && row.offset <= kMaxPatchOffsetMagnitude &&
		!std::equal(patch.patchBytes.begin(), patch.patchBytes.end(), row.expectedBytes.begin());
}

void PatchManager::RegisterTable(const PatchGroup::Locator* rows, size_t count) {
	for (size_t begin = 0; begin < count; ) {
		const auto& first = rows[begin];
		size_t end = begin + 1;
		while (end < count && std::strcmp(rows[end].patch, first.patch) == 0) ++end;
		PatchEntry patch;
		patch.name = first.patch;
		patch.moduleName = first.module;
		patch.patchBytes.assign(first.patchBytes.begin(), first.patchBytes.end());
		if (patch.name.empty() || patch.moduleName.empty() || patch.patchBytes.empty() ||
			patch.patchBytes.size() > kMaxPatchBytes || FindPatch(patch.name)) {
			Warning("[PatchManager] Rejected invalid or duplicate patch '%s'\n", first.patch);
			begin = end;
			continue;
		}
		for (size_t i = begin; i < end; ++i) {
			const auto& row = rows[i];
			if (!ValidLocator(row, patch)) {
				Warning("[PatchManager] Invalid locator '%s' for '%s', part '%s'\n",
					row.description, row.patch, row.part);
				patch.parts.clear();
				break;
			}
			if (patch.parts.empty() || patch.parts.back().name != row.part)
				patch.parts.push_back({row.part, {}});
			patch.parts.back().locators.push_back(&row);
		}
		if (!patch.parts.empty()) m_patches.push_back(std::move(patch));
		begin = end;
	}
}

static bool OverlapsGroup(const std::vector<ResolvedPatchPart>& group, size_t groupWidth,
	const void* address, size_t width)
{
	return std::any_of(group.begin(), group.end(), [=](const ResolvedPatchPart& target) {
		return RangesOverlap(address, width, target.address, groupWidth);
	});
}

void PatchManager::ResolveAll() {
	for (auto& patch : m_patches) {
		if (patch.applied) {
			Warning("[PatchManager] Refusing to re-resolve applied patch: %s\n", patch.name.c_str());
			continue;
		}
		patch.targets.clear();
		patch.resolvedModuleBase = nullptr;
		HMODULE hModule = GetModuleHandleA(patch.moduleName.c_str());
		DynLibInfo module{};
		std::vector<MemoryRange> executableRanges;
		if (!hModule || !GetLibraryInfo(hModule, module) || !GetExecutableRanges(module, executableRanges)) {
			Warning("[PatchManager] Cannot inspect executable sections of %s for '%s'\n",
				patch.moduleName.c_str(), patch.name.c_str());
			continue;
		}

		const size_t width = patch.patchBytes.size();
		auto resolve = [&](size_t index, const std::vector<ResolvedPatchPart>& pending,
				ResolvedPatchPart& target) {
			for (const auto* locator : patch.parts[index].locators) {
				std::vector<SignatureByte> parsed;
				if (!ParseSignature(locator->signature, parsed)) continue;
				const auto matches = FindSignatureMatches(executableRanges, parsed);
				if (matches.empty()) continue;
				// The X brush-body fallback intentionally disambiguates several
				// raw matches with nearby expected bytes. Each classic locator is unique.
				if constexpr (EngineLine::IsClassic) {
					if (matches.size() != 1) {
						Warning("[PatchManager] '%s' part '%s' locator '%s': %zu signatures\n",
							locator->patch, locator->part, locator->description, matches.size());
						continue;
					}
				}
				const auto addresses = FindValidatedPatchAddresses(module, executableRanges, matches, *locator, width);
				if (addresses.size() != 1) {
					Warning("[PatchManager] '%s' part '%s' locator '%s': %zu validated targets\n",
						locator->patch, locator->part, locator->description, addresses.size());
					continue;
				}
				void* address = addresses.front();
				bool overlaps = OverlapsGroup(pending, width, address, width);
				for (const auto& other : m_patches) {
					if (other.resolvedModuleBase == module.baseAddress &&
							OverlapsGroup(other.targets, other.patchBytes.size(), address, width)) {
						overlaps = true;
						break;
					}
				}
				if (overlaps) {
					Warning("[PatchManager] '%s' part '%s' overlaps another target\n", locator->patch, locator->part);
					continue;
				}
				target.locator = locator;
				target.address = address;
				const auto* bytes = static_cast<const uint8_t*>(address);
				target.originalBytes.assign(bytes, bytes + width);
				return true;
			}
			return false;
		};
		const size_t result = PatchGroup::ResolveParts(patch.parts.size(), patch.targets, resolve);
		if (result != patch.parts.size()) {
			Warning("[PatchManager] Unresolved patch '%s' in %s: part '%s' has no compatible target\n",
				patch.name.c_str(), patch.moduleName.c_str(), patch.parts[result].name.c_str());
			continue;
		}
		patch.resolvedModuleBase = module.baseAddress;
		for (const auto& target : patch.targets)
			Msg("[PatchManager] Resolved patch '%s' at %p in %s using locator '%s' (part '%s')\n",
				patch.name.c_str(), target.address, patch.moduleName.c_str(),
				target.locator->description, target.locator->part);
	}
}

static bool CommittedRange(const void* address, size_t length) {
	MEMORY_BASIC_INFORMATION info{};
	if (!VirtualQuery(address, &info, sizeof(info)) || info.State != MEM_COMMIT ||
		(info.Protect & (PAGE_NOACCESS | PAGE_GUARD))) return false;
	const uintptr_t start = reinterpret_cast<uintptr_t>(info.BaseAddress);
	const uintptr_t at = reinterpret_cast<uintptr_t>(address);
	return at >= start && at - start < info.RegionSize && length <= info.RegionSize - (at - start);
}

bool PatchManager::ChangePatch(const std::string& name, bool enable) {
	const char* action = enable ? "apply" : "restore";
	PatchEntry* patch = FindPatch(name);
	if (!patch || !patch->resolvedModuleBase || patch->targets.empty()) {
		Warning("[PatchManager] Failed to %s patch '%s': unresolved\n", action, name.c_str());
		return false;
	}
	if (patch->applied == enable) {
		Warning("[PatchManager] Failed to %s patch '%s': already in requested state\n", action, name.c_str());
		return false;
	}
	HMODULE hModule = GetModuleHandleA(patch->moduleName.c_str());
	DynLibInfo module{};
	std::vector<MemoryRange> executableRanges;
	if (!hModule || !GetLibraryInfo(hModule, module) || module.baseAddress != patch->resolvedModuleBase ||
		!GetExecutableRanges(module, executableRanges)) {
		Warning("[PatchManager] Failed to %s patch '%s': module changed\n", action, name.c_str());
		return false;
	}

	const size_t width = patch->patchBytes.size();
	const size_t count = patch->targets.size();
	std::vector<DWORD> protections(count);
	auto release = [&](size_t i) {
		DWORD unused;
		if (!VirtualProtect(patch->targets[i].address, width, protections[i], &unused))
			Warning("[PatchManager] '%s' part '%s': failed to restore page protection (%lu)\n",
				name.c_str(), patch->parts[i].name.c_str(), GetLastError());
	};
	auto acquire = [&](size_t i) {
		const auto& target = patch->targets[i];
		const size_t required = enable ? target.locator->expectedBytes.size() : width;
		if (target.originalBytes.size() != width ||
			!IsRangeInModule(module, target.address, required) ||
			!IsRangeInExecutableSection(executableRanges, target.address, required) ||
			!CommittedRange(target.address, required) ||
			!VirtualProtect(target.address, width, PAGE_EXECUTE_READWRITE, &protections[i])) return false;
		// A previous owner may have changed a byte since ResolveAll.
		if (enable ? BytesMatch(target.address, target.locator->expectedBytes) && BytesMatch(target.address, target.originalBytes)
		           : BytesMatch(target.address, patch->patchBytes)) return true;
		release(i);
		return false;
	};
	auto write = [&](size_t i, bool original) {
		const auto& target = patch->targets[i];
		const auto& bytes = original ? target.originalBytes : patch->patchBytes;
		memcpy(target.address, bytes.data(), width);
		return FlushInstructionCache(GetCurrentProcess(), target.address, width) && BytesMatch(target.address, bytes);
	};
	const size_t result = PatchGroup::ChangeParts(count, acquire, [&](size_t i) { return write(i, !enable); },
		[&](size_t i) {
			if (!write(i, enable))
				Warning("[PatchManager] Failed to verify rollback for '%s' part '%s'\n",
					name.c_str(), patch->parts[i].name.c_str());
		}, release);
	if (result != count) {
		Warning("[PatchManager] Failed to %s patch '%s': part '%s' changed or could not be written\n",
			action, name.c_str(), patch->parts[result].name.c_str());
		return false;
	}
	patch->applied = enable;
	Msg("[PatchManager] %s patch: %s\n", enable ? "Applied" : "Restored", name.c_str());
	return true;
}

bool PatchManager::ApplyPatch(const std::string& name) {
	return ChangePatch(name, true);
}

bool PatchManager::RestorePatch(const std::string& name) {
	return ChangePatch(name, false);
}

void PatchManager::ApplyAll() {
	for (auto& patch : m_patches) {
		if (patch.resolvedModuleBase && !patch.applied) {
			ApplyPatch(patch.name);
		}
	}
}

void PatchManager::RestoreAll() {
	for (auto& patch : m_patches) {
		if (patch.resolvedModuleBase && patch.applied) {
			RestorePatch(patch.name);
		}
	}
}

bool PatchManager::IsApplied(const std::string& name) const {
	const PatchEntry* patch = FindPatch(name);
	return patch && patch->applied;
}

void PatchManager::SetPatchEnabled(const std::string& name, bool enabled) {
	if (enabled)
		ApplyPatch(name);
	else
		RestorePatch(name);
}

PatchEntry* PatchManager::FindPatch(const std::string& name) {
	for (auto& patch : m_patches) {
		if (patch.name == name)
			return &patch;
	}
	return nullptr;
}

const PatchEntry* PatchManager::FindPatch(const std::string& name) const {
	for (const auto& patch : m_patches) {
		if (patch.name == name)
			return &patch;
	}
	return nullptr;
}

#endif // _WIN64
