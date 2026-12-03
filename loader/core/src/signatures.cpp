#include "signature_cng.h"
#include <array>
#include <istream>

namespace nl::signatures {
namespace {
constexpr std::string_view kAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
constexpr std::string_view name(Purpose use) {
  switch (use) {
    case Purpose::render_recipes: return "render-recipes";
    case Purpose::loader_update: return "loader-update";
  }
  throw std::runtime_error("unsupported signature purpose");
}
bool valid_signature(const PublicKey& trusted, const sha256::Digest& hash, std::string_view raw) {
  const auto point = unbase64(trusted.point);
  if (point.size() != 64) throw std::runtime_error("invalid compiled P-256 point");
  BCRYPT_ECCKEY_BLOB header{BCRYPT_ECDSA_PUBLIC_P256_MAGIC, 32};
  std::string blob(reinterpret_cast<const char*>(&header), sizeof(header));
  blob += point;
  detail::Key key;
  detail::import(key, BCRYPT_ECCPUBLIC_BLOB, blob);
  static const auto check = detail::bind<decltype(&BCryptVerifySignature)>(detail::bcrypt(), "BCryptVerifySignature");
  return BCRYPT_SUCCESS(check(key.handle, nullptr, const_cast<PUCHAR>(hash.data()), static_cast<ULONG>(hash.size()),
                              reinterpret_cast<PUCHAR>(const_cast<char*>(raw.data())), static_cast<ULONG>(raw.size()), 0));
}
}  // namespace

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

std::string base64(std::string_view bytes) {
  std::string out;
  out.reserve(4 * ((bytes.size() + 2) / 3));
  for (std::size_t i = 0; i < bytes.size(); i += 3) {
    const auto a = static_cast<unsigned char>(bytes[i]);
    const unsigned b = i + 1 < bytes.size() ? static_cast<unsigned char>(bytes[i + 1]) : 0;
    const unsigned c = i + 2 < bytes.size() ? static_cast<unsigned char>(bytes[i + 2]) : 0;
    out += kAlphabet[a >> 2];
    out += kAlphabet[((a & 3) << 4) | (b >> 4)];
    out += i + 1 < bytes.size() ? kAlphabet[((b & 15) << 2) | (c >> 6)] : '=';
    out += i + 2 < bytes.size() ? kAlphabet[c & 63] : '=';
  }
  return out;
}
std::string unbase64(std::string_view text) {
  if (text.size() % 4) throw std::runtime_error("invalid base64 length");
  std::string out;
  out.reserve(text.size() / 4 * 3);
  for (std::size_t i = 0; i < text.size(); i += 4) {
    unsigned n = 0;
    unsigned padding = 0;
    for (unsigned j = 0; j < 4; ++j) {
      n <<= 6;
      const char c = text[i + j];
      if (c == '=' && i + 4 == text.size() && j >= 2) { ++padding; continue; }
      const auto digit = kAlphabet.find(c);
      if (padding || digit == kAlphabet.npos) throw std::runtime_error("invalid base64");
      n |= static_cast<unsigned>(digit);
    }
    if ((padding == 1 && (n & 0xff)) || (padding == 2 && (n & 0xffff))) throw std::runtime_error("invalid base64 padding");
    out += static_cast<char>(n >> 16);
    if (padding < 2) out += static_cast<char>(n >> 8);
    if (!padding) out += static_cast<char>(n);
  }
  return out;
}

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
std::string verify(const FileDigest& file, std::string_view sidecar) {
  const auto entries = parse_sidecar(sidecar);  // validate the entire envelope before accepting any entry
  bool known = false;
  for (const auto& entry : entries) {
    for (const auto& trusted : trusted_keys()) {
      if (trusted.id != entry.key || !(trusted.purposes & static_cast<unsigned>(file.purpose))) continue;
      known = true;
      if (valid_signature(trusted, file.hash, unbase64(entry.signature))) return entry.key;
    }
  }
  throw std::runtime_error(known ? "signature did not verify" : "no signature by a key trusted for this purpose");
}
}  // namespace nl::signatures
