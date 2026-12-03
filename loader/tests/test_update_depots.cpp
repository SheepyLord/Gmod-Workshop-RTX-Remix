#include "nl/update_depots.h"
#include "nl_test.h"
#include <cstring>
#include <stdexcept>

namespace {
void word(std::string& data, std::uint32_t n) { data.append(reinterpret_cast<const char*>(&n), 4); }
std::string manifest(std::string file, unsigned char encrypted = 0) {
  auto name = std::string("\x0a", 1) + static_cast<char>(file.size()) + file;
  auto payload = std::string("\x0a", 1) + static_cast<char>(name.size()) + name;
  auto meta = std::string("\x08\x01\x10\x02\x20", 5) + static_cast<char>(encrypted);
  std::string data;
  word(data, 0x71F617D0);
  word(data, static_cast<std::uint32_t>(payload.size()));
  data += payload;
  word(data, 0x1F4812BE);
  word(data, static_cast<std::uint32_t>(meta.size()));
  data += meta;
  word(data, 0x1B81B817);
  word(data, 0);
  word(data, 0x32C415AB);
  return data;
}
}  // namespace
TEST_CASE("loader update: current readable Steam inventories must exclude both DLLs and symbols") {
  using nl::update::check_depot;
  const auto good = manifest("bin/win64/engine.dll");
  check_depot(good, 1, 2);
  CHECK_THROWS_AS(check_depot(manifest("bin//win64/winmm.dll"), 1, 2), std::exception);
  for (const auto* file :
       {"BIN\\win64\\WinMM.DlL", "bin/win64/wsock32.dll", "bin/win64/winmm.pdb", "bin/win64/wsock32.pdb",
        "bin/win64./winmm.dll", "bin/win64/winmm.dll.", "bin/../bin/win64/winmm.dll"})
    CHECK_THROWS_AS(check_depot(manifest(file), 1, 2), std::exception);
  CHECK_THROWS_AS(check_depot(good, 2, 2), std::exception);
  CHECK_THROWS_AS(check_depot(good, 1, 3), std::exception);
  CHECK_THROWS_AS(check_depot(manifest("encrypted", 1), 1, 2), std::exception);
  for (std::size_t n = 0; n < good.size(); ++n)
    CHECK_THROWS_AS(check_depot(std::string_view(good).substr(0, n), 1, 2), std::exception);
}
