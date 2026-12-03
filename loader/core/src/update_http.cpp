#include "nl/update_http.h"
#include "nl/signatures.h"
#include "nl/version.h"
#include "update_json.h"
#include <windows.h>
#include <winhttp.h>
#include <charconv>

namespace nl::update {
namespace {
struct Api {
  HMODULE lib = LoadLibraryExW(L"winhttp.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
#define NL_HTTP(method)               \
  decltype(&WinHttp##method) method = \
      lib ? reinterpret_cast<decltype(method)>(GetProcAddress(lib, "WinHttp" #method)) : nullptr
  NL_HTTP(Open);
  NL_HTTP(Connect);
  NL_HTTP(OpenRequest);
  NL_HTTP(SetOption);
  NL_HTTP(SetTimeouts);
  NL_HTTP(SendRequest);
  NL_HTTP(ReceiveResponse);
  NL_HTTP(QueryHeaders);
  NL_HTTP(ReadData);
  NL_HTTP(CloseHandle);
#undef NL_HTTP
  bool complete() const {
    return Open && Connect && OpenRequest && SetOption && SetTimeouts && SendRequest && ReceiveResponse &&
           QueryHeaders && ReadData && CloseHandle;
  }
};
const Api& api() {
  static const Api instance;
  return instance;
}
struct Http {
  HINTERNET h;
  explicit Http(HINTERNET value) : h(value) {
    detail::require(h != nullptr, "Windows could not open the HTTPS request.");
  }
  ~Http() { api().CloseHandle(h); }
};
std::string header(HINTERNET h, DWORD name) {
  std::array<wchar_t, 8193> buf{};
  DWORD size = sizeof(buf);
  if (!api().QueryHeaders(h, name, WINHTTP_HEADER_NAME_BY_INDEX, buf.data(), &size, WINHTTP_NO_HEADER_INDEX)) {
    if (GetLastError() == ERROR_WINHTTP_HEADER_NOT_FOUND) return {};
    throw std::runtime_error("A release response header is invalid or too large.");
  }
  std::string value;
  for (auto c : std::wstring_view(buf.data(), size / sizeof(wchar_t))) {
    detail::require(c >= 32 && c < 127, "An update response header contains an invalid character.");
    value += static_cast<char>(c);
  }
  return value;
}
}  // namespace
// Decided without loading anything: a trusted key and System32's winhttp.dll on disk. WinHTTP itself is bound
// only when a player's click asks for the release record (GitHub::get), never at an ordinary start.
bool available() noexcept {
  if (!signatures::trusts(signatures::Purpose::loader_update)) return false;
  wchar_t path[MAX_PATH]{};
  const auto n = GetSystemDirectoryW(path, MAX_PATH);
  if (!n || n + 13 >= MAX_PATH) return false;
  wcscat_s(path, L"\\winhttp.dll");
  const auto attributes = GetFileAttributesW(path);
  return attributes != INVALID_FILE_ATTRIBUTES && !(attributes & FILE_ATTRIBUTE_DIRECTORY);
}
Response GitHub::get(const std::string& url, std::size_t cap) {
  detail::require(api().complete() && redirect_allowed(url),
                  "Windows HTTPS or the requested release host is unavailable.");
  const std::wstring wide(url.begin(), url.end());
  const auto slash = wide.find(L'/', 8);
  const auto host = wide.substr(8, slash - 8);
  constexpr char product[] = "GMod-Native-Loader/" NL_VERSION_STRING;
  const std::wstring agent(product, product + sizeof(product) - 1);
  const Http session(
      api().Open(agent.c_str(), WINHTTP_ACCESS_TYPE_NO_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0));
  detail::require(api().SetTimeouts(session.h, 5000, 5000, 8000, 8000) != FALSE,
                  "Windows could not set update timeouts.");
  const Http server(api().Connect(session.h, host.c_str(), INTERNET_DEFAULT_HTTPS_PORT, 0));
  const Http request(api().OpenRequest(server.h, L"GET", wide.c_str() + slash, nullptr, WINHTTP_NO_REFERER,
                                       WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE | WINHTTP_FLAG_REFRESH));
  DWORD disabled = WINHTTP_DISABLE_COOKIES | WINHTTP_DISABLE_AUTHENTICATION | WINHTTP_DISABLE_REDIRECTS;
  DWORD policy = WINHTTP_AUTOLOGON_SECURITY_LEVEL_HIGH;
  detail::require(api().SetOption(request.h, WINHTTP_OPTION_DISABLE_FEATURE, &disabled, sizeof(disabled)) &&
                      api().SetOption(request.h, WINHTTP_OPTION_AUTOLOGON_POLICY, &policy, sizeof(policy)) &&
                      api().SetOption(request.h, WINHTTP_OPTION_CLIENT_CERT_CONTEXT, WINHTTP_NO_CLIENT_CERT_CONTEXT, 0),
                  "Windows could not disable automatic authentication and redirects.");
  detail::require(api().SendRequest(request.h, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
                      api().ReceiveResponse(request.h, nullptr),
                  "The project release service could not be reached over HTTPS.");
  DWORD status = 0, size = sizeof(status);
  detail::require(api().QueryHeaders(request.h, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                                     WINHTTP_HEADER_NAME_BY_INDEX, &status, &size, WINHTTP_NO_HEADER_INDEX) != FALSE,
                  "The release service returned no HTTP status.");
  if (status != 200)
    return {status, status >= 300 && status < 400 ? header(request.h, WINHTTP_QUERY_LOCATION) : "", {}};
  const auto length = header(request.h, WINHTTP_QUERY_CONTENT_LENGTH);
  std::size_t expected = 0;
  if (!length.empty()) {
    const auto end = length.data() + length.size();
    const auto result = std::from_chars(length.data(), end, expected);
    detail::require(result.ec == std::errc{} && result.ptr == end && expected <= cap,
                    "The release download has an invalid size.");
  }
  std::array<char, 32768> chunk;
  std::string body;
  const auto began = GetTickCount64();
  while (true) {
    DWORD n = 0;
    detail::require(GetTickCount64() - began < 60000 &&
                        api().ReadData(request.h, chunk.data(), static_cast<DWORD>(chunk.size()), &n),
                    "The release download timed out or was interrupted.");
    if (!n) break;
    detail::require(n <= cap - body.size(), "The release download exceeds its size limit.");
    body.append(chunk.data(), n);
  }
  detail::require(length.empty() || body.size() == expected, "The release download ended early.");
  return {status, {}, std::move(body)};
}
}  // namespace nl::update
