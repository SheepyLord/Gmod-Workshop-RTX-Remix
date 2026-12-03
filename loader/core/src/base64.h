#pragma once
#include "nl/signatures.h"

namespace nl::signatures::detail {
constexpr std::string_view kAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
template<class Output> Output encode(std::string_view bytes) {
  Output out;
  out.reserve(4 * ((bytes.size() + 2) / 3));
  for (std::size_t i = 0; i < bytes.size(); i += 3) {
    const auto a = static_cast<unsigned char>(bytes[i]);
    const unsigned b = i + 1 < bytes.size() ? static_cast<unsigned char>(bytes[i + 1]) : 0;
    const unsigned c = i + 2 < bytes.size() ? static_cast<unsigned char>(bytes[i + 2]) : 0;
    out.push_back(kAlphabet[a >> 2]);
    out.push_back(kAlphabet[((a & 3) << 4) | (b >> 4)]);
    out.push_back(i + 1 < bytes.size() ? kAlphabet[((b & 15) << 2) | (c >> 6)] : '=');
    out.push_back(i + 2 < bytes.size() ? kAlphabet[c & 63] : '=');
  }
  return out;
}
template<class Output> Output decode(std::string_view text) {
  if (text.size() % 4) throw std::runtime_error("invalid base64 length");
  Output out;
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
    out.push_back(static_cast<char>(n >> 16));
    if (padding < 2) out.push_back(static_cast<char>(n >> 8));
    if (!padding) out.push_back(static_cast<char>(n));
  }
  return out;
}

}  // namespace nl::signatures::detail
