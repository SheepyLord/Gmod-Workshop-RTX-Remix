#include "signature_cng.h"
#include <wincrypt.h>
#include <cstring>

namespace nl::signatures {
namespace {
constexpr std::size_t kPrivateBlobSize = sizeof(BCRYPT_ECCKEY_BLOB) + 3 * 32;

struct Secret {
  std::string bytes;
  ~Secret() { SecureZeroMemory(bytes.data(), bytes.size()); }
};
struct LocalData {
  DATA_BLOB blob{};
  ~LocalData() {
    if (blob.pbData) {
      SecureZeroMemory(blob.pbData, blob.cbData);
      LocalFree(blob.pbData);
    }
  }
};
std::string dpapi(std::string& input, bool protect) {
  static const auto dll = detail::system_dll(L"crypt32.dll");
  DATA_BLOB in{static_cast<DWORD>(input.size()), reinterpret_cast<BYTE*>(input.data())};
  LocalData out;
  BOOL ok;
  if (protect) {
    static const auto encrypt = detail::bind<decltype(&CryptProtectData)>(dll, "CryptProtectData");
    ok = encrypt(&in, L"GMod native loader project key", nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out.blob);
  } else {
    static const auto decrypt = detail::bind<decltype(&CryptUnprotectData)>(dll, "CryptUnprotectData");
    ok = decrypt(&in, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out.blob);
  }
  if (!ok) throw std::runtime_error("current-user DPAPI failed (Windows error " + std::to_string(GetLastError()) + ")");
  return {reinterpret_cast<const char*>(out.blob.pbData), out.blob.cbData};
}
}  // namespace

KeyPair generate(std::string_view id, bool unprotected) {
  if (!detail::valid_id(id)) throw std::runtime_error("invalid key id (1-64 ASCII letters, digits, dash, underscore or dot; start with a letter or digit)");
  static const auto generate_key = detail::bind<decltype(&BCryptGenerateKeyPair)>(detail::bcrypt(), "BCryptGenerateKeyPair");
  static const auto finalize = detail::bind<decltype(&BCryptFinalizeKeyPair)>(detail::bcrypt(), "BCryptFinalizeKeyPair");
  static const auto export_key = detail::bind<decltype(&BCryptExportKey)>(detail::bcrypt(), "BCryptExportKey");
  detail::Key key;
  detail::checked(generate_key(BCRYPT_ECDSA_P256_ALG_HANDLE, &key.handle, 256, 0), "P-256 key generation");
  detail::checked(finalize(key.handle, 0), "P-256 key finalization");
  Secret blob{std::string(kPrivateBlobSize, '\0')};
  ULONG size{};
  detail::checked(export_key(key.handle, nullptr, BCRYPT_ECCPRIVATE_BLOB, reinterpret_cast<PUCHAR>(blob.bytes.data()),
                             static_cast<ULONG>(blob.bytes.size()), &size, 0), "P-256 key export");
  if (size != kPrivateBlobSize) throw std::runtime_error("unexpected P-256 private key size");
  KeyPair out;
  out.public_point = base64(std::string_view(blob.bytes).substr(sizeof(BCRYPT_ECCKEY_BLOB), 64));
  const Secret stored{unprotected ? std::move(blob.bytes) : dpapi(blob.bytes, true)};
  out.private_json = "{\"schema\":1,\"id\":" + json::quote(id) + ",\"algorithm\":" + json::quote(kAlgorithm) +
                     ",\"protection\":" + json::quote(unprotected ? "unprotected" : "dpapi-user") +
                     ",\"secret\":\"" + base64(stored.bytes) + "\"}\n";
  return out;
}
Signature sign(const FileDigest& file, std::string_view private_json, bool require_unprotected) {
  std::string id;
  Secret blob;
  bool protected_key;
  try {
    const auto root = json::parse(private_json, {.max_bytes = kMaxSidecar});
    project_json::fields(root, {"schema", "id", "algorithm", "protection", "secret"});
    id = project_json::need(root, "id").as_string();
    const auto& protection = project_json::need(root, "protection").as_string();
    protected_key = protection == "dpapi-user";
    if (project_json::need(root, "schema").as_int() != 1 || !detail::valid_id(id) ||
        project_json::need(root, "algorithm").as_string() != kAlgorithm || (!protected_key && protection != "unprotected"))
      throw std::runtime_error("invalid key");
    blob.bytes = unbase64(project_json::need(root, "secret").as_string());
  } catch (const std::exception&) {
    throw std::runtime_error("invalid project private key file");  // do not echo input in diagnostics
  }
  if (protected_key) {
    if (require_unprotected) throw std::runtime_error("--key-env needs an unprotected key");
    blob.bytes = dpapi(blob.bytes, false);
  }
  BCRYPT_ECCKEY_BLOB header{};
  if (blob.bytes.size() != kPrivateBlobSize) throw std::runtime_error("invalid P-256 private key size");
  std::memcpy(&header, blob.bytes.data(), sizeof(header));
  if (header.dwMagic != BCRYPT_ECDSA_PRIVATE_P256_MAGIC || header.cbKey != 32) throw std::runtime_error("invalid P-256 private key header");
  detail::Key key;
  detail::import(key, BCRYPT_ECCPRIVATE_BLOB, blob.bytes);
  static const auto sign_hash = detail::bind<decltype(&BCryptSignHash)>(detail::bcrypt(), "BCryptSignHash");
  std::array<unsigned char, 64> raw{};
  ULONG size{};
  detail::checked(sign_hash(key.handle, nullptr, const_cast<PUCHAR>(file.hash.data()), static_cast<ULONG>(file.hash.size()),
                            raw.data(), static_cast<ULONG>(raw.size()), &size, 0), "ECDSA signature");
  if (size != raw.size()) throw std::runtime_error("unexpected P-256 signature size");
  return {std::move(id), base64({reinterpret_cast<const char*>(raw.data()), raw.size()})};
}
}  // namespace nl::signatures
