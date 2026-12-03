#pragma once
#include "nl/loader_update.h"
namespace nl::update {
// Only resolves System32 WinHTTP exports. Never opens a session or contacts a server.
bool available() noexcept;
class GitHub final : public Transport {
 public:
  Response get(const std::string& url, std::size_t cap) override;
};
}  // namespace nl::update
