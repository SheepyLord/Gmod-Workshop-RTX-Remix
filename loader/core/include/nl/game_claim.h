#pragma once
#include <array>
#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>
#include <vector>

namespace nl::game_claim {
struct Identity {
  std::uint32_t pid;
  std::uint64_t created;
  bool operator==(const Identity&) const = default;
};
// What a folder is, whatever it is called: the volume's serial number and the folder's 128-bit file id, read
// through a handle (a junction, a subst drive, a short name or a second mount point of the same folder give the same).
struct FolderId {
  std::uint64_t volume = 0;
  std::array<std::uint8_t, 16> file{};
  bool operator==(const FolderId&) const = default;
};
struct Claim {
  Identity process;
  std::filesystem::path root;
  std::optional<FolderId> folder;  // empty: the publisher could not read its root's identity
};
enum class Image { unreadable, here, elsewhere };
enum class Decision { clear, same_root, unknown };

// Only a claim authenticated to the owning process belongs in this decision. Another root is concluded from a claim
// only when both folder identities were read and differ; a claim with another spelling and no comparable identity
// proves nothing.
Decision decide(const std::filesystem::path& root, const std::optional<FolderId>& root_id, Identity process, bool exited,
                Image image, const std::optional<Claim>& claim);
// A local folder's identity, or empty: a network folder, a folder that cannot be opened or a file system that gives no id.
// Never reads a network path, so it never waits on one.
std::optional<FolderId> folder_identity(const std::filesystem::path& folder);
// Called once, on the game's startup thread. The kernel closes both objects when the game exits.
void publish(const std::filesystem::path& root);
// No process handle required. An unverifiable or abandoned claim, or one backed by a file, gives no evidence.
std::optional<Claim> read(Identity process);
// Empty when deployment may proceed. Otherwise the refusal identifies the process and the reason.
std::string blocker(const std::filesystem::path& root, std::uint32_t excluded_process);

// The claim's wire form, shared by publish, read and the tests: the locator's name, its bytes, and the name of the
// mutex that seals exactly those bytes.
std::wstring locator(Identity process);
struct Encoded {
  std::vector<unsigned char> bytes;  // a fixed header, then the root in UTF-16 with its terminating zero
  std::wstring mutex;
};
Encoded encode(Identity process, const std::wstring& root, const std::optional<FolderId>& folder);
inline constexpr std::size_t kLocatorBytes = 40 + 32768 * sizeof(wchar_t);
}
