// The file system behind the two exports used by the add-on index (ADR 0309). MSVC supplies the RTTI and the
// container headers, as it does in the game. The one mounted add-on has an empty directory map.
#include <cstddef>
#include <cstring>
#include <list>
#include <map>
#include <string>

class IFileSystem {
 public:
  virtual ~IFileSystem() = default;
};
class IBaseFileSystem {
 public:
  virtual ~IBaseFileSystem() = default;
};

namespace Addon {
class FileSystem {
 public:
  FileSystem() { mounts.push_back({"fixture.gma", "Fixture", this}); }
  virtual ~FileSystem() = default;
  struct Mount {
    std::string path, title;
    const void* owner;
  };
  std::map<std::string, int> directories;
  std::list<Mount> mounts;
};
}  // namespace Addon

#ifdef NL_FS_TEST_BETA
constexpr std::size_t kAddonOffset = 0x550;
#else
constexpr std::size_t kAddonOffset = 0x4d0;
#endif

class CFileSystem_Stdio : public IFileSystem, public IBaseFileSystem {
 public:
  std::byte members[kAddonOffset - sizeof(IFileSystem) - sizeof(IBaseFileSystem)]{};
  Addon::FileSystem addons;
};
static CFileSystem_Stdio filesystem;

#ifdef NL_FS_TEST_BETA
// Its decorated export name includes the class IFileSystem.
__declspec(dllexport) IFileSystem* g_pFullFileSystem = &filesystem;
#endif

extern "C" {
__declspec(dllexport) void* nl_test_factory_object = &filesystem;
__declspec(dllexport) int nl_test_factory_result = 0;
__declspec(dllexport) unsigned nl_test_factory_calls = 0;

__declspec(dllexport) void* CreateInterface(const char* name, int* code) {
  ++nl_test_factory_calls;
  const bool known = std::strcmp(name, "VFileSystem022") == 0;
  if (code) *code = known ? nl_test_factory_result : 1;
  return known ? nl_test_factory_object : nullptr;
}
}
