// Stand-in: the categoriser's interface as the tracker calls it. The test says what each answers.
#pragma once
#include <cstdint>
#include <string>
#include <vector>
#include <d3d9.h>

class IMaterial;

namespace MaterialPipeline { namespace AutoCategorisation {
namespace CategoryFlags {
constexpr std::uint32_t WORLD_UI = 0x1, SKY = 0x4, IGNORED = 0x8, PARTICLE = 0x400, DECAL_STATIC = 0x1000,
                        DECAL_DYNAMIC = 0x2000, ANIMATED_WATER = 0x40000, EMISSIVE = 0x1000000;
}
std::uint32_t DetectAndApply(const std::string& name, IMaterial* material, IDirect3DTexture9* texture);
bool ApplyKnownCategoryToTexture(const std::string& name, IDirect3DTexture9* texture);
bool IsIntrinsicDecalMaterial(const std::string& name, IMaterial* material);
void ApplyForceAlbedoIfNeeded(std::uint64_t hash, const std::string& name);
void ReconcileHashCategories(std::uint64_t hash);
void SetWorldTextureNames(const std::vector<std::string>& names);
void ClearWorldTextureNames();
void SetHashCategoryFlags(std::uint64_t hash, std::uint32_t flags);
bool GetHashCategoryFlags(std::uint64_t hash, std::uint32_t* flags);
int RetryPendingCategories();
}}
