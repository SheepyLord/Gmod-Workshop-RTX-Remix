#include "nl/game_claim.h"
#include "nl_test.h"
#include <windows.h>

TEST_CASE("game claim: a PID alone never identifies the install") {
  using namespace nl::game_claim;
  const auto root = nl::test::scratch_dir("claim-policy");
  const auto here = root / "game";
  const Identity live{23, 900};
  const Claim same{live, root / "Game" / "."};
  const Claim other{live, root / "other"};
  CHECK(decide(here, live, false, Image::unreadable, same) == Decision::same_root);
  if (here.root_name().wstring().size() == 2)
    CHECK(decide(here, live, false, Image::unreadable, Claim{live, L"\\\\?\\" + here.wstring()}) == Decision::same_root);
  CHECK(decide(here, live, false, Image::unreadable, other) == Decision::clear);
  CHECK(decide(here, live, true, Image::here, same) == Decision::clear);
  CHECK(decide(here, {23, 901}, false, Image::unreadable, other) == Decision::unknown);
  CHECK(decide(here, {24, 900}, false, Image::unreadable, other) == Decision::unknown);
  CHECK(decide(here, live, false, Image::here, other) == Decision::same_root);
  CHECK(decide(here, live, false, Image::elsewhere, same) == Decision::same_root);
  // Released 0.16.0 and a vanilla process supply no claim.
  CHECK(decide(here, live, false, Image::here, {}) == Decision::same_root);
  CHECK(decide(here, live, false, Image::elsewhere, {}) == Decision::clear);
  CHECK(decide(here, live, false, Image::unreadable, {}) == Decision::unknown);
  CHECK(decide(here, {23, 0}, false, Image::unreadable, other) == Decision::unknown);
  std::filesystem::remove(root);
}
