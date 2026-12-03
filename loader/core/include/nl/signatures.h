#pragma once
// Detached signatures on project files (ADR 0310). Call only outside the Windows loader lock.
#include "nl/sha256.h"
#include "nl/secret.h"
#include <cstddef>
#include <iosfwd>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace nl::signatures {
inline constexpr std::size_t kMaxSidecar = 8192;
inline constexpr std::string_view kAlgorithm = "ecdsa-p256-sha256";
enum class Purpose : unsigned { render_recipes = 1, loader_update = 2 };
Purpose purpose(std::string_view name);  // throws on an unsupported purpose
// A caller cannot verify a digest for a different purpose or accidentally pass an unframed hash.
class FileDigest {
 public:
  FileDigest(Purpose purpose, std::string_view file);
  FileDigest(Purpose purpose, std::istream& file);
  static FileDigest from_handle(Purpose purpose, void* readable_file);
  const Purpose purpose;
  const sha256::Digest hash;
 private:
  FileDigest(Purpose use, sha256::Digest value) : purpose(use), hash(value) {}
};

enum class Kind { development, release };
struct PublicKey {
  std::string_view id;
  unsigned purposes;
  std::string_view point;  // base64 of the two 32-byte big-endian coordinates x || y
  Kind kind;
};
// Defined by the trust table translation unit. Only keys permitted in this build are returned.
std::span<const PublicKey> trusted_keys() noexcept;
bool trusts(Purpose use) noexcept;
void validate_trusted_keys();
// The id of the first key whose signature verifies. A candidate Windows refuses (its public key or its
// signature check) is noted as unusable and the next signature is tried; only an unreachable provider
// ends the verification at once. Throws when no signature verifies.
std::string verify(const FileDigest& file, std::string_view sidecar, std::vector<std::string>* notes = nullptr);
#ifdef NL_TEST_HOOKS
// Makes Windows's answer for `key` the given NTSTATUS (0: Windows's own) at import and at the check.
void force_cng_status_for_test(std::string_view key, long import_status, long check_status);
#endif

struct Signature {
  std::string key;
  std::string signature;
};
std::vector<Signature> parse_sidecar(std::string_view text);
std::string sidecar_with(std::vector<Signature> entries, Signature signed_by);

// Key management for nlctl. The bootstrap only links the verification path.
struct KeyPair {
  Secret private_json;
  std::string public_point;
};
KeyPair generate(std::string_view id, bool unprotected);
Signature sign(const FileDigest& file, std::string_view private_json, bool require_unprotected = false);
std::string base64(std::string_view bytes);
std::string unbase64(std::string_view text);  // canonical padded RFC 4648, no whitespace
}  // namespace nl::signatures
