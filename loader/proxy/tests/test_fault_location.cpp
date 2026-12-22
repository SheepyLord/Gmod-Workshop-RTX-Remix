#include "exit_report.h"
#include "nl_test.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl/sha256.h"
#include <dbghelp.h>
#include <array>
#include <cstring>
#include <fstream>
#include <vector>

namespace {
namespace f = nl::proxy::fault;
constexpr std::uint64_t epoch = 116444736000000000, second = 10000000;
const auto game_image = std::filesystem::absolute("observer-fixture.exe");
const f::Process game{0x135, game_image, epoch + 70 * second + 1234, epoch + 92 * second, 0xC0000005u};

// A standard little-endian Windows minidump with exactly the streams needed to prove a location.
struct Fixture {
  std::vector<char> bytes = std::vector<char>(sizeof(MINIDUMP_HEADER) + 3 * sizeof(MINIDUMP_DIRECTORY));
  template<class T> RVA append(const T& value) {
    const auto at = static_cast<RVA>(bytes.size());
    bytes.resize(bytes.size() + sizeof(T));
    std::memcpy(bytes.data() + at, &value, sizeof(T));
    return at;
  }
  RVA name(const std::wstring& text) {
    const auto size = static_cast<DWORD>(text.size() * sizeof(wchar_t));
    const auto at = append(size);
    const auto begin = reinterpret_cast<const char*>(text.data());
    bytes.insert(bytes.end(), begin, begin + size);
    return at;
  }
  Fixture(DWORD pid, DWORD born, DWORD reported, const std::filesystem::path& image, bool overlap = false) {
    MINIDUMP_HEADER header{};
    header.Signature = MINIDUMP_SIGNATURE; header.Version = MINIDUMP_VERSION;
    header.NumberOfStreams = 3; header.StreamDirectoryRva = sizeof(header); header.TimeDateStamp = reported;
    MINIDUMP_MODULE exe{}, dll{};
    exe.ModuleNameRva = name(image.wstring()); exe.BaseOfImage = 0x1000; exe.SizeOfImage = 0x100;
    dll.ModuleNameRva = name(L"modules\\engine.dll"); dll.BaseOfImage = overlap ? 0x1000 : 0x8000; dll.SizeOfImage = 0x400;
    const auto mods = append(DWORD{2}); append(exe); append(dll);
    MINIDUMP_MISC_INFO misc{};
    misc.SizeOfInfo = sizeof(misc); misc.Flags1 = MINIDUMP_MISC1_PROCESS_ID | MINIDUMP_MISC1_PROCESS_TIMES;
    misc.ProcessId = pid; misc.ProcessCreateTime = born;
    MINIDUMP_EXCEPTION_STREAM fault{};
    fault.ExceptionRecord.ExceptionCode = 0xC0000005u;
    fault.ExceptionRecord.ExceptionAddress = dll.BaseOfImage + 0xAB;
    const std::array<MINIDUMP_DIRECTORY, 3> streams{{
      {ModuleListStream, {sizeof(DWORD) + 2 * sizeof(MINIDUMP_MODULE), mods}},
      {MiscInfoStream, {sizeof(misc), append(misc)}}, {ExceptionStream, {sizeof(fault), append(fault)}}}};
    std::memcpy(bytes.data(), &header, sizeof(header));
    std::memcpy(bytes.data() + sizeof(header), streams.data(), sizeof(streams));
  }
  std::optional<f::Location> read(const std::filesystem::path& path) const {
    std::ofstream(path, std::ios::binary).write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
    return f::from_dump(game, path);
  }
};
}

TEST_CASE("fault location: named Application Error fields must prove the stopped process") {
  const auto module = (game_image.parent_path() / "engine.dll").wstring();
  std::array<EVT_VARIANT, 8> values{};
  const auto number = [&](unsigned i, std::uint64_t n) { values[i].Type = EvtVarTypeHexInt64; values[i].UInt64Val = n; };
  const auto string = [&](unsigned i, LPCWSTR s) { values[i].Type = EvtVarTypeString; values[i].StringVal = s; };
  number(0, game.pid); number(1, game.created); number(2, game.exited);
  string(3, L"00000000000000ab"); string(4, game_image.c_str()); string(5, L"engine.dll"); string(6, module.c_str());
  string(7, L"c0000005");
  const auto read = [&] { return f::from_event_values(game, values); };
  const auto hit = read();
  REQUIRE(hit); CHECK(hit->module == "engine.dll" && hit->offset == 0xAB);
  auto terminating = game;
  terminating.exception = 0xC0000005u; CHECK(f::from_event_values(terminating, values));
  terminating.exception = 0xC0000409u; CHECK(!f::from_event_values(terminating, values));
  number(0, game.pid + 1); CHECK(!read()); number(0, game.pid);  // same executable, different process
  number(1, game.created - 1); CHECK(!read()); number(1, game.created);
  number(2, game.exited + 6 * second); CHECK(!read()); number(2, game.exited);
  string(4, L"observer-fixture.exe"); CHECK(!read()); string(4, game_image.c_str());
  string(5, L"unknown"); CHECK(!read()); string(5, L"engine.dll");
  string(3, L"2xyz"); CHECK(!read());
  for (const char* locale : {"en", "zh-CN", "zh-TW", "ja", "ko", "fr", "ru"}) {
    const auto plain = nl::proxy::exit_report::message({"crash", {}, {}}, 0xc0000005, {}, locale);
    const auto text = nl::proxy::exit_report::message({"crash", {}, {}}, 0xc0000005, {}, locale, hit);
    CHECK(plain.find("engine.dll") == plain.npos);
    CHECK(text.find("engine.dll+0xAB") != text.npos && text.find("{location}") == text.npos);
  }
}

TEST_CASE("fault location: minidump identity, exception address and a single candidate") {
  const auto dir = nl::test::scratch_dir("fault_location");
  const auto dump = dir / "test.mdmp";
  Fixture good(game.pid, 70, 91, game_image);
  const auto hit = good.read(dump);
  REQUIRE(hit); CHECK(hit->module == "engine.dll" && hit->offset == 0xAB);
  CHECK(!Fixture(game.pid + 1, 70, 91, game_image).read(dump));
  CHECK(!Fixture(game.pid, 69, 91, game_image).read(dump));
  CHECK(!Fixture(game.pid, 70, 110, game_image).read(dump));
  CHECK(!Fixture(game.pid, 70, 91, std::filesystem::absolute("another") / game_image.filename()).read(dump));
  CHECK(!Fixture(game.pid, 70, 91, game_image, true).read(dump));
  good.bytes.resize(good.bytes.size() - 1); CHECK(!good.read(dump));
  f::Matches matches;
  matches.add({}); matches.add(hit);
  REQUIRE(matches.location);
  matches.add(f::from_event(game, {game.pid, game.created, game.exited, 0xDE, game.image, "handler.dll", game.exception}));
  CHECK(matches.count == 2 && !matches.location);
  nl::test::remove_scratch(dir);
}

TEST_CASE("fault location: termination, agreement, disagreement and incomplete evidence") {
  f::Candidates dumps{{{{"engine.dll", 8}, 0xC0000005u}, {{"ENGINE.DLL", 8}, 0xC0000005u}}};
  auto plain = game;
  plain.exception.reset();
  CHECK(!f::resolve(plain, dumps, {}).location);
  CHECK(f::resolve(game, dumps, {}).count == 1);
  f::Candidates events{{{{"Engine.dll", 8}, 0xC0000005u}}};
  CHECK(f::resolve(plain, dumps, events).location.has_value());
  events.found[0].where.offset = 9;
  CHECK(f::resolve(plain, dumps, events).count == 2 && !f::resolve(plain, dumps, events).location);
  dumps.incomplete = true;
  CHECK(!f::resolve(game, dumps, {}).location);
}

TEST_CASE("fault location: authenticate receipt and each dump, continue after a locked candidate") {
  namespace fs = std::filesystem;
  const auto root = nl::test::scratch_dir("receipt_integrity");
  const std::string archive = "native-loader/logs/sessions/fixture";
  const auto dir = root / archive / "crashes";
  fs::create_directories(dir);
  Fixture fixture(game.pid, 70, 91, game_image);
  const std::string good(fixture.bytes.begin(), fixture.bytes.end());
  std::string different = good;
  auto at = different.find("e\0n\0g\0i\0n\0e\0", 0, 12);
  REQUIRE(at != different.npos);
  different[at] = 'x';
  auto put = [](const fs::path& path, const std::string& bytes) { std::ofstream(path, std::ios::binary) << bytes; };
  const auto receipt = [&](bool third, int marker) {
    std::string doc = "{\"native_loader_session\":" + std::to_string(marker) + ",\"files\":[";
    auto add = [&](const char* name, const std::string& bytes) {
      if (doc.back() != '[') doc += ',';
      doc += "{\"path\":\"crashes/" + std::string(name) + "\",\"size\":" + std::to_string(bytes.size())
          + ",\"sha256\":\"" + nl::sha256::of(bytes) + "\"}";
    };
    add("a.dmp", good); add("b.dmp", good);
    if (third) add("c.dmp", different);
    doc += "]}";
    put(root / archive / "evidence.json", doc);
    return nl::sha256::of(doc);
  };
  put(dir / "a.dmp", good); put(dir / "b.dmp", good); put(dir / "c.dmp", different);
  auto digest = receipt(false, 1);
  auto find = [&] { return f::resolve(game, f::read_dumps(game, root, archive, digest), {}); };
  REQUIRE(find().location);
  put(dir / "a.dmp", different);
  CHECK(find().incomplete && !find().location);
  put(dir / "a.dmp", good + 'x');
  CHECK(find().incomplete && !find().location);
  put(dir / "a.dmp", good);
  digest = receipt(false, 2);
  CHECK(!find().location);
  digest = receipt(false, 1);
  receipt(true, 1);  // even a well-formed replacement is not the receipt we published
  CHECK(!find().location);
  digest = receipt(false, 1);
  HANDLE held = CreateFileW((dir / "b.dmp").c_str(), GENERIC_READ, 0, nullptr, OPEN_EXISTING, 0, nullptr);
  REQUIRE(held != INVALID_HANDLE_VALUE);
  const auto unknown = find();
  CHECK(unknown.incomplete && unknown.count == 1 && !unknown.location);
  digest = receipt(true, 1);
  const auto conflict = find();
  CHECK(conflict.incomplete && conflict.count == 2 && !conflict.location);
  CloseHandle(held);
  nl::test::remove_scratch(root);
}

TEST_CASE("fault location: a full collector receipt is eligible and live mdmp is not archived") {
  namespace fs = std::filesystem;
  namespace e = nl::evidence;
  const auto root = nl::test::scratch_dir("receipt_limit");
  const auto now = e::now_filetime();
  const f::Process live{0x5A01, game_image, now - 10 * second, now + 10 * second, 0xC0000005u};
  e::collect(root, now - 5 * second, live.pid);
  const auto dir = root / "crashes";
  fs::create_directories(dir);
  Fixture bytes(live.pid, static_cast<DWORD>((live.created - epoch) / second),
                static_cast<DWORD>((now - epoch) / second), game_image);
  const auto put = [&](const fs::path& path) {
    std::ofstream(path, std::ios::binary).write(bytes.bytes.data(), static_cast<std::streamsize>(bytes.bytes.size()));
  };
  put(dir / "only.mdmp");
  const auto token = std::to_string(live.pid) + '-' + std::to_string(live.created);
  const auto first = e::finish(root, now - 5 * second, live.pid, *live.exception, token, true);
  REQUIRE(!first.previous.folder.empty());
  CHECK(!fs::exists(root / first.previous.folder / "crashes/only.mdmp"));
  CHECK(f::resolve(live, f::read_dumps(live, root, first.previous.folder, first.receipt_sha256), {}).location.has_value());
  fs::remove(dir / "only.mdmp");
  const auto start = e::now_filetime();
  e::collect(root, start, live.pid);
  put(dir / "a.dmp");
  for (unsigned i = 0; i < 255; ++i) std::ofstream(dir / ("support-" + std::to_string(i) + ".txt")) << "support";
  const auto second_run = e::finish(root, start, live.pid, *live.exception, token, true);
  REQUIRE(!second_run.previous.folder.empty());
  const auto record = nl::json::parse(nl::fs::read_file(root / second_run.previous.folder / "evidence.json", e::kReceiptBytes));
  REQUIRE(record.find("files")->as_array().size() > 256);
  fs::remove(dir / "a.dmp");  // success must come from that receipt
  CHECK(f::resolve(live, f::read_dumps(live, root, second_run.previous.folder, second_run.receipt_sha256), {}).location.has_value());
  nl::test::remove_scratch(root);
}
