// A stand-in renderer for blood's view: d3d9.dll's Remix API before and after the device is there. Until nl_remix_ready(1) it takes no material, as the real one.
#define REMIX_LIBRARY_EXPORTS
#include <remix_c.h>

#include <cstdint>

#define EXPORT extern "C" __declspec(dllexport)

namespace {
bool ready = false;
std::uintptr_t next = 1;
remixapi_ErrorCode REMIXAPI_CALL mesh(const remixapi_MeshInfo* info, remixapi_MeshHandle* out) {
  if (!info || !out) return REMIXAPI_ERROR_CODE_INVALID_ARGUMENTS;
  *out = reinterpret_cast<remixapi_MeshHandle>(next++);
  return REMIXAPI_ERROR_CODE_SUCCESS;
}
}  // namespace

EXPORT void nl_remix_ready(int is) { ready = is != 0; }
REMIXAPI remixapi_ErrorCode REMIXAPI_CALL remixapi_InitializeLibrary(const remixapi_InitializeLibraryInfo* info, remixapi_Interface* out) {
  if (!info || !out) return REMIXAPI_ERROR_CODE_INVALID_ARGUMENTS;
  *out = {};
  out->CreateMeshBatched = mesh;
  return REMIXAPI_ERROR_CODE_SUCCESS;
}
REMIXAPI remixapi_ErrorCode REMIXAPI_CALL remixapi_CreatePersistentInstance(const remixapi_InstanceInfo*, std::uint64_t* out) { return *out = next++, REMIXAPI_ERROR_CODE_SUCCESS; }
REMIXAPI remixapi_ErrorCode REMIXAPI_CALL remixapi_UpdatePersistentInstance(std::uint64_t, const remixapi_InstanceInfo*) { return REMIXAPI_ERROR_CODE_SUCCESS; }
REMIXAPI remixapi_ErrorCode REMIXAPI_CALL remixapi_DestroyPersistentInstance(std::uint64_t) { return REMIXAPI_ERROR_CODE_SUCCESS; }
EXPORT int REMIXAPI_CALL rtxwater_CreateMovingMesh(const void*, void** out) { return *out = reinterpret_cast<void*>(next++), 0; }
EXPORT int REMIXAPI_CALL rtxwater_DestroyMeshLater(void*) { return 0; }
EXPORT int REMIXAPI_CALL rtxwater_CreateMaterialLater(const void*, void** out) {
  if (!ready) return REMIXAPI_ERROR_CODE_REMIX_DEVICE_WAS_NOT_REGISTERED;
  return *out = reinterpret_cast<void*>(next++), 0;
}
