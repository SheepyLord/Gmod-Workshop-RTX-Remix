#include "signature_cng.h"
#include "base64.h"
#include <array>
#include <cstdio>
#include <istream>

namespace nl::signatures {
namespace {
constexpr std::string_view name(Purpose use) {
  switch (use) {
    case Purpose::render_recipes: return "render-recipes";
    case Purpose::loader_update: return "loader-update";
  }
  throw std::runtime_error("unsupported signature purpose");
}
#ifdef NL_TEST_HOOKS
std::string forced_key;
NTSTATUS forced_import{}, forced_check{};
#endif
// The provider as a whole: the system library and the two entry points. Their failure ends a verification;
// a refusal of one candidate key does not (ADR 0310).
struct Cng {
  decltype(&BCryptImportKeyPair) import_key;
  decltype(&BCryptVerifySignature) check;
};
const Cng& cng() {
  static const Cng functions{detail::bind<decltype(&BCryptImportKeyPair)>(detail::bcrypt(), "BCryptImportKeyPair"),
                             detail::bind<decltype(&BCryptVerifySignature)>(detail::bcrypt(), "BCryptVerifySignature")};
  return functions;
}
std::string cng_status(NTSTATUS status) {
  char text[16]{};
  std::snprintf(text, sizeof(text), "0x%08lx", static_cast<unsigned long>(status));
  return text;
}
// Windows's answer to importing the compiled point; 0 when the key was imported. Throws (not a provider
// error) only for a point that is not 64 bytes of base64.
NTSTATUS import_public(detail::Key& key, const PublicKey& trusted) {
  const auto point = unbase64(trusted.point);
  if (point.size() != 64) throw std::runtime_error("invalid compiled P-256 point");
  BCRYPT_ECCKEY_BLOB header{BCRYPT_ECDSA_PUBLIC_P256_MAGIC, 32};
  std::string blob(reinterpret_cast<const char*>(&header), sizeof(header));
  blob += point;
  NTSTATUS status = cng().import_key(BCRYPT_ECDSA_P256_ALG_HANDLE, nullptr, BCRYPT_ECCPUBLIC_BLOB, &key.handle,
                                     reinterpret_cast<PUCHAR>(blob.data()), static_cast<ULONG>(blob.size()), 0);
#ifdef NL_TEST_HOOKS
  if (forced_import && trusted.id == forced_key) status = forced_import;
#endif
  return status;
}
enum class Check { valid, invalid, refused };
// `invalid`: this signature is not the key's. `refused`: Windows declined to check it with this key at all.
Check check_signature(detail::Key& key, std::string_view id, const sha256::Digest& hash, std::string_view raw, NTSTATUS& status) {
  status = cng().check(key.handle, nullptr, const_cast<PUCHAR>(hash.data()), static_cast<ULONG>(hash.size()),
                       reinterpret_cast<PUCHAR>(const_cast<char*>(raw.data())), static_cast<ULONG>(raw.size()), 0);
#ifdef NL_TEST_HOOKS
  if (forced_check && id == forced_key) status = forced_check;
#else
  (void)id;
#endif
  if (BCRYPT_SUCCESS(status)) return Check::valid;
  if (static_cast<ULONG>(status) == 0xc000a000u || static_cast<ULONG>(status) == 0xc000000du) return Check::invalid;
  return Check::refused;
}
}  // namespace
#ifdef NL_TEST_HOOKS
void force_cng_status_for_test(std::string_view key, long import_status, long check_status) {
  forced_key = key;
  forced_import = import_status;
  forced_check = check_status;
}
#endif

Purpose purpose(std::string_view text) {
  for (auto use : {Purpose::render_recipes, Purpose::loader_update}) if (name(use) == text) return use;
  throw std::runtime_error("unknown signature purpose (expected render-recipes or loader-update)");
}
namespace {
template<typename Read>
sha256::Digest hash_file(Purpose use, Read read) {
  sha256::Hasher hash;
  constexpr std::string_view domain = "gmod-native-loader signed file v1\n";
  hash.update(domain.data(), domain.size());
  const auto tag = name(use);
  hash.update(tag.data(), tag.size());
  hash.update("\n", 1);
  read(hash);
  return hash.finish();
}
}  // namespace

FileDigest::FileDigest(Purpose use, std::string_view bytes)
    : purpose(use), hash(hash_file(use, [&](sha256::Hasher& h) { h.update(bytes.data(), bytes.size()); })) {}
FileDigest::FileDigest(Purpose use, std::istream& file)
    : purpose(use), hash(hash_file(use, [&](sha256::Hasher& h) {
        std::array<char, 65536> buffer;
        do {
          file.read(buffer.data(), buffer.size());
          h.update(buffer.data(), static_cast<std::size_t>(file.gcount()));
        } while (file);
        if (file.bad() || !file.eof()) throw std::runtime_error("could not read file to hash");
      })) {}

FileDigest FileDigest::from_handle(Purpose use, void* file) {
  return {use, hash_file(use, [&](sha256::Hasher& h) {
    std::array<char, 65536> buffer;
    DWORD got{};
    do {
      if (!ReadFile(file, buffer.data(), static_cast<DWORD>(buffer.size()), &got, nullptr))
        throw std::runtime_error("could not read held signing input");
      h.update(buffer.data(), got);
    } while (got);
  })};
}

std::string base64(std::string_view bytes) { return detail::encode<std::string>(bytes); }
std::string unbase64(std::string_view text) { return detail::decode<std::string>(text); }
Secret decode_secret(std::string_view text) { return detail::decode<Secret>(text); }

std::vector<Signature> parse_sidecar(std::string_view text) {
  const auto root = json::parse(text, {.max_bytes = kMaxSidecar});
  project_json::fields(root, {"schema", "signatures"});
  if (project_json::need(root, "schema").as_int() != 1) throw std::runtime_error("unsupported signature schema");
  const auto& entries = project_json::need(root, "signatures").as_array();
  if (entries.empty() || entries.size() > 8) throw std::runtime_error("expected one to eight signatures");
  std::vector<Signature> result;
  for (const auto& entry : entries) {
    project_json::fields(entry, {"key", "algorithm", "signature"});
    if (project_json::need(entry, "algorithm").as_string() != kAlgorithm) throw std::runtime_error("unsupported signature algorithm");
    const auto& id = project_json::need(entry, "key").as_string();
    if (!detail::valid_id(id)) throw std::runtime_error("invalid signature key id");
    const auto& encoded = project_json::need(entry, "signature").as_string();
    if (unbase64(encoded).size() != 64) throw std::runtime_error("expected a 64-byte P-256 signature");
    result.push_back({id, encoded});
  }
  return result;
}
std::string sidecar_with(std::vector<Signature> entries, Signature signed_by) {
  std::erase_if(entries, [&](const Signature& entry) { return entry.key == signed_by.key; });
  if (entries.size() >= 8) throw std::runtime_error("a file can carry at most eight signatures");
  entries.push_back(std::move(signed_by));
  std::string out = "{\"schema\":1,\"signatures\":[";
  for (const auto& entry : entries) {
    if (out.back() != '[') out += ',';
    out += "{\"key\":" + json::quote(entry.key) + ",\"algorithm\":" + json::quote(kAlgorithm) +
           ",\"signature\":" + json::quote(entry.signature) + "}";
  }
  return out + "]}\n";
}
bool trusts(Purpose use) noexcept {
  const auto keys = trusted_keys();
  return std::any_of(keys.begin(), keys.end(), [&](const PublicKey& k) { return k.purposes & static_cast<unsigned>(use); });
}
void validate_trusted_keys() {
  for (const auto& k : trusted_keys()) {
    detail::Key key;
    if (const auto status = import_public(key, k); !BCRYPT_SUCCESS(status))
      throw std::runtime_error("unusable enrolled public key " + std::string(k.id) + " (CNG " + cng_status(status) + ")");
  }
}
std::string verify(const FileDigest& file, std::string_view sidecar, std::vector<std::string>* notes) {
  const auto entries = parse_sidecar(sidecar);  // validate the entire envelope before accepting any entry
  bool known = false;
  std::string unusable;
  cng();  // a provider that cannot be reached ends the verification here, before any candidate
  for (const auto& entry : entries) {
    for (const auto& trusted : trusted_keys()) {
      if (trusted.id != entry.key || !(trusted.purposes & static_cast<unsigned>(file.purpose))) continue;
      known = true;
      // Any refusal of this candidate by Windows makes it unusable; the next signature is still tried.
      std::string why;
      try {
        detail::Key key;
        if (const auto imported = import_public(key, trusted); !BCRYPT_SUCCESS(imported)) {
          why = "Windows refused the public key (CNG " + cng_status(imported) + ")";
        } else {
          NTSTATUS status{};
          switch (check_signature(key, trusted.id, file.hash, unbase64(entry.signature), status)) {
            case Check::valid: return entry.key;
            case Check::invalid: break;
            case Check::refused: why = "Windows refused the signature check (CNG " + cng_status(status) + ")"; break;
          }
        }
      } catch (const detail::ProviderError&) {
        throw;
      } catch (const std::exception& error) {
        why = error.what();
      }
      if (why.empty()) continue;
      unusable = "unusable enrolled signing key " + entry.key + ": " + why;
      if (notes) notes->push_back(unusable);
    }
  }
  if (!unusable.empty()) throw std::runtime_error(unusable + " (no valid co-signature)");
  throw std::runtime_error(known ? "signature did not verify" : "no signature by a key trusted for this purpose");
}
}  // namespace nl::signatures
