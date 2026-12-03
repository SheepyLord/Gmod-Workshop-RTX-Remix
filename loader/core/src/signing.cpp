#include "signature_cng.h"
#include "base64.h"
#include <wincrypt.h>
#include <cstring>

namespace nl::signatures {
namespace {
constexpr std::size_t kPrivateBlobSize = sizeof(BCRYPT_ECCKEY_BLOB) + 3 * 32;

struct LocalData {
  DATA_BLOB blob{};
  ~LocalData() {
    if (blob.pbData) {
      SecureZeroMemory(blob.pbData, blob.cbData);
      LocalFree(blob.pbData);
    }
  }
};
Secret dpapi(Secret& input, bool protect) {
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
  Secret result(out.blob.cbData);
  std::memcpy(result.data(), out.blob.pbData, result.size());
  return result;
}

// All fields in the private format use ASCII. Decode escaped ASCII into wiping storage as well.
// The generic JSON DOM would make ordinary string copies of an unprotected key on parse errors.
struct PrivateFields {
  Secret id, algorithm, protection, secret;
};
PrivateFields private_fields(std::string_view text) {
  const auto invalid = [] { throw std::runtime_error("invalid project private key file"); };
  if (text.size() > kMaxSidecar) invalid();
  const auto space = [&] {
    const auto at = text.find_first_not_of(" \r\n\t");
    text.remove_prefix(at == text.npos ? text.size() : at);
  };
  const auto consume = [&](char c) {
    space();
    if (text.empty() || text.front() != c) return false;
    text.remove_prefix(1);
    return true;
  };
  const auto string = [&] {
    if (!consume('"')) invalid();
    Secret value;
    while (!text.empty()) {
      char c = text.front();
      text.remove_prefix(1);
      if (c == '"') return value;
      if (c == '\\') {
        if (text.empty()) invalid();
        c = text.front();
        text.remove_prefix(1);
        if (c == 'u') {
          unsigned n = 0;
          if (text.size() < 4) invalid();
          for (char digit : text.substr(0, 4)) {
            n *= 16;
            if (digit >= '0' && digit <= '9') n += digit - '0';
            else if ((digit | 32) >= 'a' && (digit | 32) <= 'f') n += (digit | 32) - 'a' + 10;
            else invalid();
          }
          if (n > 126) invalid();
          c = static_cast<char>(n);
          text.remove_prefix(4);
        } else if (c != '/' && c != '\\' && c != '"') invalid();
      }
      if (c < 32 || c > 126) invalid();
      value.push_back(c);
    }
    invalid();
    return value;
  };
  if (!consume('{')) invalid();
  PrivateFields fields;
  unsigned seen = 0;
  do {
    const auto field = string();
    const std::string_view name = field;
    if (!consume(':')) invalid();
    unsigned bit = 0;
    if (name == "schema") { bit = 1; if (!consume('1')) invalid(); }
    else if (name == "id") { bit = 2; fields.id = string(); }
    else if (name == "algorithm") { bit = 4; fields.algorithm = string(); }
    else if (name == "protection") { bit = 8; fields.protection = string(); }
    else if (name == "secret") { bit = 16; fields.secret = string(); }
    else invalid();
    if (seen & bit) invalid();
    seen |= bit;
  } while (consume(','));
  if (!consume('}')) invalid();
  space();
  if (!text.empty() || seen != 31 || !detail::valid_id(fields.id) || std::string_view(fields.algorithm) != kAlgorithm)
    invalid();
  return fields;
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
  Secret blob(kPrivateBlobSize);
  ULONG size{};
  detail::checked(export_key(key.handle, nullptr, BCRYPT_ECCPRIVATE_BLOB, reinterpret_cast<PUCHAR>(blob.data()),
                             static_cast<ULONG>(blob.size()), &size, 0), "P-256 key export");
  if (size != kPrivateBlobSize) throw std::runtime_error("unexpected P-256 private key size");
  KeyPair out;
  out.public_point = base64(std::string_view(blob).substr(sizeof(BCRYPT_ECCKEY_BLOB), 64));
  const Secret stored = unprotected ? std::move(blob) : dpapi(blob, true);
  const auto encoded = detail::encode<Secret>(stored);
  const auto prefix = "{\"schema\":1,\"id\":" + json::quote(id) + ",\"algorithm\":" + json::quote(kAlgorithm) +
                      ",\"protection\":" + json::quote(unprotected ? "unprotected" : "dpapi-user") + ",\"secret\":\"";
  out.private_json.reserve(prefix.size() + encoded.size() + 3);
  out.private_json.append(prefix);
  out.private_json.append(encoded);
  out.private_json.append("\"}\n");
  return out;
}
Signature sign(const FileDigest& file, std::string_view private_json, bool require_unprotected) {
  const auto fields = private_fields(private_json);
  const auto mode = std::string_view(fields.protection);
  if (mode != "dpapi-user" && mode != "unprotected") throw std::runtime_error("invalid private key protection");
  auto blob = decode_secret(fields.secret);
  if (mode == "dpapi-user") {
    if (require_unprotected) throw std::runtime_error("--key-env needs an unprotected key");
    blob = dpapi(blob, false);
  }
  BCRYPT_ECCKEY_BLOB header{};
  if (blob.size() != kPrivateBlobSize) throw std::runtime_error("invalid P-256 private key size");
  std::memcpy(&header, blob.data(), sizeof(header));
  if (header.dwMagic != BCRYPT_ECDSA_PRIVATE_P256_MAGIC || header.cbKey != 32) throw std::runtime_error("invalid P-256 private key header");
  detail::Key key;
  detail::import(key, BCRYPT_ECCPRIVATE_BLOB, blob);
  static const auto sign_hash = detail::bind<decltype(&BCryptSignHash)>(detail::bcrypt(), "BCryptSignHash");
  std::array<unsigned char, 64> raw{};
  ULONG size{};
  detail::checked(sign_hash(key.handle, nullptr, const_cast<PUCHAR>(file.hash.data()), static_cast<ULONG>(file.hash.size()),
                            raw.data(), static_cast<ULONG>(raw.size()), &size, 0), "ECDSA signature");
  if (size != raw.size()) throw std::runtime_error("unexpected P-256 signature size");
  return {std::string(std::string_view(fields.id)), base64({reinterpret_cast<const char*>(raw.data()), raw.size()})};
}
}  // namespace nl::signatures
