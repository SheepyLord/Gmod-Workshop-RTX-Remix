#include "blood.h"
#include "blood_flow.h"
#include "blood_lua.h"
#include "blood_mesh.h"
#include "blood_room.h"
#include "blood_view.h"
#include "../../../glass/native/tests/fake_lua.h"
#include "nl_test.h"

#include <Windows.h>

#include <chrono>
#include <cstdio>
#include <limits>
#include <map>
#include <memory>

using namespace nl::fluid::blood;
using nl::fluid::blood::test::Box;
using nl::fluid::blood::test::Room;

namespace {

constexpr float kFrame = 1.0f / 60;

Hit pistol(std::uint32_t seed, Vec at = {0, 0, 50}, Vec way = {1, 0, 0}) {
  Hit h;
  h.at = at;
  h.way = way;
  h.gain = 1.7f;
  h.drops = 147;
  h.seed = seed;
  return h;
}
Room yard() {
  Room r;
  r.boxes.push_back({{-2000, -2000, -20}, {2000, 2000, 0}, 0});  // a floor
  r.boxes.push_back({{70, -2000, 0}, {90, 2000, 400}, 0});       // a wall
  return r;
}
struct Pair {
  std::unique_ptr<Blood> blood = std::make_unique<Blood>();
  Surface surface;
  Mesh mesh, still;
  Look look{{-60, -90, 60}, 960};
  Blood* operator->() { return blood.get(); }
  void picture(Room& room, float seconds = kFrame) {
    blood->step(seconds);
    draw();
    room.serve(*blood);
  }
  void draw() {
    surface.draw(*blood, look, mesh);
    if (blood->may_bake()) surface.still(*blood, look, still);
  }
};
Vec position(const Corner& c) { return {c.position[0], c.position[1], c.position[2]}; }
Vec normal(const Corner& c) { return {c.normal[0], c.normal[1], c.normal[2]}; }
Vec before(const Corner& c) { return {c.before[0], c.before[1], c.before[2]}; }

// Every corner is a number and in range, each normal is one long, and faces are clockwise seen from where their normals point to.
void sound(const Mesh& m) {
  for (unsigned p = 0; p < m.part_count; ++p) {
    const auto& part = m.parts[p];
    REQUIRE(part.first + part.count <= m.face_count);
    REQUIRE(part.first_corner + part.corners <= m.corner_count);
    REQUIRE(part.count % 3 == 0);
    float all = 0, wrong = 0;
    for (unsigned i = part.first; i < part.first + part.count; i += 3) {
      Vec q[3], n;
      for (unsigned k = 0; k < 3; ++k) {
        REQUIRE(m.faces[i + k] < part.corners);
        const auto& c = m.corners[part.first_corner + m.faces[i + k]];
        q[k] = position(c);
        n += normal(c);
      }
      const Vec c = (q[1] - q[0]).cross(q[2] - q[0]);
      all += c.length();
      if (c.dot(n) > 0) wrong += c.length();
    }
    CHECK(wrong <= all * .004f);  // (a thread that bends sharply has a fold here and there)
  }
  for (unsigned i = 0; i < m.corner_count; ++i) {
    const auto& c = m.corners[i];
    CHECK(position(c).valid());
    CHECK(before(c).valid());
    CHECK(std::abs(normal(c).length() - 1) < .01f);
  }
}
// Each edge belongs to two faces that go along it in opposite ways: a skin without holes.
bool closed(const Mesh& m) {
  for (unsigned p = 0; p < m.part_count; ++p) {
    const auto& part = m.parts[p];
    std::map<std::pair<unsigned, unsigned>, int> edges;
    for (unsigned i = part.first; i < part.first + part.count; i += 3)
      for (unsigned k = 0; k < 3; ++k) {
        const unsigned a = m.faces[i + k], b = m.faces[i + (k + 1) % 3];
        if (a < b) ++edges[{a, b}];
        else --edges[{b, a}];
      }
    for (const auto& [edge, sum] : edges)
      if (sum) return false;
  }
  return true;
}
float volume(const Mesh& m) {
  double all = 0;
  for (unsigned p = 0; p < m.part_count; ++p) {
    const auto& part = m.parts[p];
    for (unsigned i = part.first; i < part.first + part.count; i += 3) {
      double q[3][3];  // (products of three coordinates a hundred units away are too much for a float)
      for (unsigned k = 0; k < 3; ++k)
        for (unsigned x = 0; x < 3; ++x) q[k][x] = static_cast<double>(m.corners[part.first_corner + m.faces[i + k]].position[x]);
      all -= (q[0][0] * (q[1][1] * q[2][2] - q[1][2] * q[2][1]) + q[0][1] * (q[1][2] * q[2][0] - q[1][0] * q[2][2]) + q[0][2] * (q[1][0] * q[2][1] - q[1][1] * q[2][0])) / 6;  // clockwise from outside
    }
  }
  return static_cast<float>(all);
}

}  // namespace

TEST_CASE("blood keeps its volume until it lands") {
  Room nowhere;
  for (std::uint32_t seed = 1; seed <= 12; ++seed) {
    Pair b;
    REQUIRE(b->hit(pistol(seed)) == 147);
    const float all = b->sum();
    CHECK(all > .1f);
    for (int k = 0; k < 40; ++k) {
      b.picture(nowhere);
      for (unsigned i = 0; i < b->count(); ++i) {
        CHECK(b->place(i).valid());
        CHECK(b->moves(i).valid(1e5f));
        CHECK(b->size(i) > .005f && b->size(i) < 1.2f);
      }
    }
    CHECK(std::abs(b->sum() - all) <= all * .02f);
    if (seed <= 3) std::printf("blood: %.3f units^3 in a hit, %.3f after %.2f s\n", all, b->sum(), 40 * kFrame);
  }
}

TEST_CASE("blood flies in threads that stretch thin out and part into uneven drops") {
  Room nowhere;
  float last_thread = 0, fewest = 1e9f, most = 0;
  for (std::uint32_t seed = 1; seed <= 8; ++seed) {
    Pair b;
    b->hit(pistol(seed));
    const auto start = b->stats().threads;
    CHECK(start >= 3);
    float longest = 0, early = 0, later = 0;
    for (int k = 0; k < 60; ++k) {
      b.picture(nowhere);
      // How far apart neighbours are, on average: a thread that flies stretches.
      float gaps = 0;
      unsigned links = 0;
      for (unsigned i = 0; i < b->count(); ++i)
        if (const int j = b->next(i); j >= 0) gaps += (b->place(static_cast<unsigned>(j)) - b->place(i)).length(), ++links;
      if (k == 0) early = gaps / static_cast<float>(std::max(links, 1u));
      if (k == 2) later = gaps / static_cast<float>(std::max(links, 1u));
      for (unsigned i = 0; i < b->count(); ++i)
        if (b->before(i) < 0 && b->next(i) >= 0) {
          float length = 0;
          for (int j = static_cast<int>(i); b->next(static_cast<unsigned>(j)) >= 0; j = b->next(static_cast<unsigned>(j)))
            length += (b->place(static_cast<unsigned>(b->next(static_cast<unsigned>(j)))) - b->place(static_cast<unsigned>(j))).length();
          longest = std::max(longest, length);
          last_thread = std::max(last_thread, static_cast<float>(k + 1) * kFrame);
        }
    }
    CHECK(longest > 4);
    CHECK(later > early * 1.2f);
    CHECK(b->stats().tears > 10);
    CHECK(b->stats().threads == 0);
    float small = 1e9f, large = 0;
    for (unsigned i = 0; i < b->count(); ++i) small = std::min(small, b->size(i)), large = std::max(large, b->size(i));
    CHECK(large > small * 3);
    fewest = std::min(fewest, longest), most = std::max(most, longest);
  }
  std::printf("blood threads: the longest of a hit %.1f to %.1f units, the last tears after %.2f s\n", fewest, most, last_thread);
  CHECK(last_thread > .12f && last_thread < 1);
}

TEST_CASE("blood is the same from the same seed") {
  Room one = yard(), two = yard(), other = yard();
  Pair a, b, c;
  a->hit(pistol(7)), b->hit(pistol(7)), c->hit(pistol(8));
  bool differs = false;
  for (int k = 0; k < 120; ++k) {
    a.picture(one), b.picture(two), c.picture(other);
    REQUIRE(a->count() == b->count());
    REQUIRE(a.mesh.face_count == b.mesh.face_count);
    REQUIRE(a.mesh.corner_count == b.mesh.corner_count);
    CHECK(std::memcmp(a.mesh.corners.data(), b.mesh.corners.data(), a.mesh.corner_count * sizeof(Corner)) == 0);
    differs = differs || c.mesh.face_count != a.mesh.face_count;
  }
  CHECK(differs);
  CHECK(one.drops.size() == two.drops.size());
}

TEST_CASE("blood has a closed skin with normals outwards at every size on the screen") {
  Room nowhere;
  for (const float away : {8.f, 25.f, 90.f, 400.f, 2500.f}) {
    Pair b;
    b.look.eye = {0, -away, 50};
    b->hit(pistol(3));
    unsigned most = 0;
    for (int k = 0; k < 45; ++k) {
      b.picture(nowhere);
      sound(b.mesh);
      CHECK(closed(b.mesh));
      most = std::max(most, b.mesh.triangles());
    }
    std::printf("blood from %4.0f units: at most %u triangles\n", away, most);
  }
  // What is drawn has the volume of what is there.
  Pair b;
  b.look = {{0, -300, 50}, 20000};
  b->hit(pistol(5));
  for (int k = 0; k < 30; ++k) {
    b.picture(nowhere);
    if (k < 6) continue;  // (they still lie in one another)
    CHECK(std::abs(volume(b.mesh) - b->sum()) < b->sum() * .08f);
  }
  std::printf("blood: %.3f units^3 drawn of %.3f\n", volume(b.mesh), b->sum());
}

TEST_CASE("blood knows where each corner was in the picture before") {
  // In free air every corner was somewhere on what the picture before showed: exactly at a corner of it, but for a few round a tear or with a finer ring now.
  Room nowhere;
  Pair b;
  b->hit(pistol(11));
  std::vector<Corner> last;
  unsigned same = 0, near_ = 0, all = 0;
  float worst = 0;
  for (int k = 0; k < 40; ++k) {
    b.picture(nowhere);
    for (unsigned i = 0; i < b.mesh.corner_count && !last.empty(); i += 5) {
      float nearest = 1e9f;
      for (const auto& c : last) nearest = std::min(nearest, (position(c) - before(b.mesh.corners[i])).length());
      ++all;
      same += nearest < .02f;
      near_ += nearest < .2f;
      worst = std::max(worst, nearest);
    }
    last.assign(b.mesh.corners.begin(), b.mesh.corners.begin() + b.mesh.corner_count);
  }
  std::printf("blood's motion: of %u corners %.1f %% are where one was, %.1f %% nearly; the farthest is %.2f units from any\n", all, 100. * same / all, 100. * near_ / all, worst);
  CHECK(all > 5000);
  CHECK(same > all * .94f);
  CHECK(near_ > all * .99f);
  CHECK(worst < 1);
  // Among walls something new has no place before. No corner moves farther than anything flies.
  Room room = yard();
  for (int k = 0; k < 60; ++k) {
    if (k == 0) b->hit(pistol(12));
    b.picture(room);
    float farthest = 0;
    for (unsigned i = 0; i < b.mesh.corner_count; ++i) farthest = std::max(farthest, (position(b.mesh.corners[i]) - before(b.mesh.corners[i])).length());
    CHECK(farthest < 1200 * kFrame);
  }
}

TEST_CASE("blood comes down where each drop goes not where its neighbours do") {
  // Walls, a floor and a corner near the wound: what shares a path goes to different surfaces.
  unsigned long long landings = 0, lost = 0, behind = 0;
  for (std::uint32_t seed = 1; seed <= 12; ++seed) {
    Room room = yard();
    room.boxes.push_back({{-2000, 40, 0}, {70, 60, 400}, 0});
    Pair b;
    b->hit(pistol(seed, {static_cast<float>(seed % 4) * 15, 10, 30}, Vec{1, .3f, -.1f}.unit()));
    for (int k = 0; k < 60 * 6 && b->busy(); ++k) b.picture(room);
    for (const auto& d : room.drops) behind += d.at.x > 70.1f || d.at.z < -.1f || d.at.y > 40.1f;
    landings += b->stats().landings;
    lost += b->stats().lost;
  }
  std::printf("blood in a corner: %llu landings, %llu large ones lost, %llu on the far side\n", landings, lost, behind);
  CHECK(landings > 1000);
  CHECK(lost * 100 <= landings);
  CHECK(behind == 0);
}

TEST_CASE("blood stays within its limits in a storm") {
  Room room = yard();
  Pair b;
  double spent = 0, most = 0;
  unsigned frames = 0, triangles = 0, full = 0;
  for (int k = 0; k < 240; ++k) {
    if (k < 160)
      for (std::uint32_t h = 0; h < 6; ++h) b->hit(pistol(static_cast<std::uint32_t>(k) * 6 + h, {static_cast<float>(h) * 12 - 30, 0, 60}, Vec{1, .3f * static_cast<float>(h) - .8f, .1f}.unit()));
    const auto start = std::chrono::steady_clock::now();
    b->step(kFrame);
    b.draw();
    const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
    if (b->count() > 1200) spent += ms, ++frames, most = std::max(most, ms);
    full = std::max(full, b->count());
    CHECK(b->count() <= kMostDrops);
    CHECK(b.mesh.triangles() <= kMostTriangles);
    CHECK(b.still.triangles() <= kMostTriangles);
    CHECK(b->plan(40) <= 40);
    CHECK(b->landings() <= kMostLandings);
    room.serve(*b.blood);
    triangles = std::max(triangles, b.mesh.triangles());
    const auto s = b->stats();
    CHECK(s.ways <= kMostWays && s.pools <= kMostPools);
  }
  std::printf("blood in a storm: %u drops, %u triangles; a picture's step and mesh take %.3f ms, at most %.3f\n", full, triangles, frames ? spent / frames : 0, most);
  CHECK(full > 1300);
  sound(b.mesh);
}

TEST_CASE("blood splashes by the way it comes down") {
  for (const float angle : {90.f, 20.f}) {
    Room room = yard();
    Pair b;
    const float a = angle * kPi / 180;
    const Vec way{std::cos(a), 0, -std::sin(a)};
    // (aimed as much higher as gravity takes it down on the way: it comes down at 0)
    REQUIRE(b->fling(Vec{0, 0, 0} - way * 30, way * 330 + Vec{0, 0, 600 * (30.f / 330) / 2}, .3f, 0));
    const float all = b->sum();
    Vec sum;
    unsigned crumbs = 0;
    float lost = 0;
    for (int k = 0; k < 90 && !crumbs; ++k) {
      const auto splashes = b->stats().splashes;
      b.picture(room, kStep);
      if (b->stats().splashes == splashes) continue;
      for (unsigned i = 0; i < b->count(); ++i) sum += b->moves(i), ++crumbs;
      lost = b->sum();
      REQUIRE(room.drops.size() == 1);
      CHECK(std::abs(room.drops[0].at.x) < 4 && std::abs(room.drops[0].at.z) < .01f);
    }
    CHECK(b->stats().splashes == 1);
    REQUIRE(crumbs > 5);
    const Vec mean = sum * (1 / static_cast<float>(crumbs));
    std::printf("blood at %2.0f degrees: %u small ones, on average %.0f along and %.0f up, %.0f %% of it\n", angle, crumbs, mean.x, mean.z, 100 * lost / all);
    CHECK(lost < all * .5f);
    if (angle > 45) CHECK(std::abs(mean.x) < 25);
    else CHECK(mean.x > 60);
    CHECK(mean.z > 5);
  }
}

namespace {
// Enough blood on a wall to run.
void pour(Pair& b, Room& room, Vec at, int times = 5) {
  Stream s;
  s.at = at;
  s.way = {1, 0, 0};
  s.strength = 1.4f;
  s.seconds = .1f * static_cast<float>(times);
  s.beat = 0;
  b->stream(9, s);
  for (int k = 0; k < times * 12; ++k) b.picture(room);
}
}  // namespace

TEST_CASE("blood runs down a wall slows stops and leaves a film and a mark") {
  Room room = yard();
  Pair b;
  pour(b, room, {40, 0, 90});
  float fastest = 0, lowest = 1e9f;
  unsigned ran = 0;
  for (int k = 0; k < 60 * 25 && b->busy(); ++k) {
    b.picture(room);
    for (const auto& p : b->pools()) {
      if (p.state == Pool::Runs) {
        ++ran;
        fastest = std::max(fastest, p.speed);
        lowest = std::min(lowest, p.at.z);
        CHECK(std::abs(p.at.x - 70) < .1f);
      }
    }
    sound(b.mesh);
  }
  CHECK(ran > 60);
  CHECK(fastest > 3 && fastest <= 27);
  CHECK(!b->busy());
  REQUIRE(!room.runs.empty());
  float longest = 0;
  for (const auto& r : room.runs) {
    CHECK(r.velocity.z < 0);
    CHECK(r.radius > .05f && r.radius < 1.5f);
    longest = std::max(longest, r.velocity.length());
  }
  unsigned films = 0;
  for (const auto& p : b->pools()) films += p.state == Pool::Lies && p.trail > 2;
  std::printf("blood on a wall: %zu runs, the longest %.1f units, the fastest %.1f a second; %u films lie, %u triangles\n", room.runs.size(), longest, fastest, films, b.still.triangles());
  CHECK(films > 0);
  CHECK(longest > 3);
  sound(b.still);
  // At rest nothing is wanted but a look when the first dries.
  const float rests = b->rests();
  CHECK(rests > 5 && rests < 80);
  b->step(rests + .01f);
  CHECK(b->busy());
  for (int k = 0; k < 60 * 6; ++k) b.picture(room);
  for (int k = 0; k < 40000 && b->stats().pools; ++k) {
    if (b->busy()) b.picture(room);
    else b->step(b->rests() + .01f);
  }
  CHECK(b->stats().pools == 0);
  for (int k = 0; k < 40; ++k) b.picture(room);
  CHECK(b.still.empty() && b.mesh.empty());
}

TEST_CASE("blood drips from an edge") {
  Room room;
  room.boxes.push_back({{-2000, -2000, -20}, {2000, 2000, 0}, 0});
  room.boxes.push_back({{70, -200, 70}, {90, 200, 400}, 0});  // a wall that ends above the floor
  Pair b;
  pour(b, room, {40, 0, 84}, 8);
  bool hung = false;
  for (int k = 0; k < 60 * 20 && b->busy(); ++k) {
    b.picture(room);
    for (const auto& p : b->pools())
      if (p.state == Pool::Hangs) {
        hung = true;
        CHECK(std::abs(p.at.z - 70) < 1);
      }
    sound(b.mesh);
  }
  std::printf("blood over an edge: %llu drips\n", static_cast<unsigned long long>(b->stats().drips));
  CHECK(hung);
  CHECK(b->stats().drips > 1);
  CHECK(!b->busy());
}

TEST_CASE("blood comes off what moves or is gone") {
  Room room = yard();
  room.boxes[1].thing = 42;
  Pair b;
  pour(b, room, {40, 0, 90});
  unsigned lay = 0;
  for (const auto& p : b->pools()) lay += p.state != Pool::Gone && p.thing == 42;
  REQUIRE(lay > 0);
  b->let_go(41, {});
  unsigned still = 0;
  for (const auto& p : b->pools()) still += p.state != Pool::Gone && p.thing == 42;
  CHECK(still == lay);
  const unsigned flew = b->count();
  b->let_go(42, {0, 0, 50});
  for (const auto& p : b->pools()) CHECK(p.state == Pool::Gone || p.thing != 42);
  CHECK(b->count() > flew);
  b->clear();
  CHECK(!b->flies());
}

TEST_CASE("blood that nobody answers for does not fall for ever") {
  Pair b;
  for (std::uint32_t k = 0; k < 8; ++k) b->hit(pistol(k));
  for (int k = 0; k < 60 * 5; ++k) b->step(kFrame);
  CHECK(b->count() == 0);
}

TEST_CASE("all referenced colours stay reserved until the last drop, stream and pool leave") {
  Pair b;
  CHECK(b->colours() == 0);
  REQUIRE(b->fling({0, 0, 80}, {0, 0, -15}, .2f, 31));
  Stream s;
  s.at = {0, 5, 50};
  s.colour = 3;
  REQUIRE(b->stream(9, s));
  CHECK(b->colours() == (0x80000000u | 8u));
  b->end(9);
  CHECK(b->colours() == 0x80000000u);
  b->clear();
  CHECK(b->colours() == 0);
  for (unsigned i = 0; i < kMostColours; ++i)
    REQUIRE(b->fling({static_cast<float>(i), 0, 60}, {}, .15f, static_cast<std::uint8_t>(i)));
  CHECK(b->colours() == 0xffffffffu);
  b->retire(0x80000001u);
  CHECK(b->colours() == 0x7ffffffeu && b->count() == 30);
  b->clear();
  CHECK(b->colours() == 0);
}

TEST_CASE("retiring a palette stops its stream and drops without dropping other palettes") {
  Flow flow;
  Stream stream;
  stream.at = {0, 0, 50};
  stream.seconds = 45;
  stream.colour = 31;
  REQUIRE(flow.stream(3, stream));
  REQUIRE(flow.fling({0, 0, 5}, {}, .2f, 0));
  flow.go(kFrame, {}, 40);
  flow.retire(0x80000000u);
  CHECK(flow.report().colours == 0x80000001u);
  flow.go(kFrame, {}, 40);
  CHECK(flow.report().colours == 1u && flow.report().drops == 1);
  flow.retire(1);
  flow.go(kFrame, {}, 40);
  CHECK(flow.report().colours == 0 && !flow.report().busy);
}

TEST_CASE("blood beside the game answers for each picture and is the same each time") {
  const auto play = [](std::vector<float>& told) {
    Room room = yard();
    auto flow = std::make_unique<Flow>();
    const Look look{{-60, -90, 60}, 960};
    unsigned pictures = 0, most = 0;
    for (int k = 0; k < 60 * 25; ++k) {
      const auto& r = flow->report();
      if (!r.busy && k > 40) break;
      for (unsigned i = 0; i < r.landings.size(); ++i) {
        const Landing l = r.landings[i];
        told.insert(told.end(), {l.at.x, l.at.y, l.at.z, l.radius});
        if (l.kind == Landing::Run) continue;
        const auto t = room.under(l);
        if (t.hit && !t.solid) flow->landed(i, t.at, t.normal, 0, true);
        else flow->missed(i);
      }
      for (unsigned i = 0; i < r.asks.size(); ++i) {
        const auto t = room.trace(r.asks[i].from, r.asks[i].to);
        flow->answer(i, t.solid ? -1 : t.share, t.normal);
      }
      most = std::max(most, r.drops);
      if (k == 0) CHECK(flow->hit(pistol(21)) == 147);
      if (k == 10) CHECK(flow->hit(pistol(22, {0, 20, 60})) == 147);
      flow->go(kFrame, look, 40);
      ++pictures;
    }
    CHECK(!flow->report().busy);
    CHECK(most > 200);
    // What lies there has grown old when somebody asks again after a long time.
    const float rests = flow->report().rests;
    CHECK(rests > 5 && rests < 80);
    flow->go(rests + 1, look, 40);
    CHECK(flow->report().busy);
    flow->clear();
    CHECK(!flow->report().busy && flow->report().drops == 0);
    return pictures;
  };
  std::vector<float> one, two;
  const auto pictures = play(one);
  CHECK(play(two) == pictures);
  CHECK(one.size() > 40 && one == two);
  std::printf("blood beside the game: %u pictures, %zu landings\n", pictures, one.size() / 4);
}

TEST_CASE("worker room freed by retirement cannot enlarge an already admitted hit") {
  Flow flow;
  Hit h = pistol(41);
  h.drops = 238;
  for (int i = 0; i < 7; ++i) REQUIRE(flow.hit(h) > 0);
  h.colour = 1;
  REQUIRE(flow.hit(h) == 39);
  flow.go(0, {}, 40);
  REQUIRE(flow.report().drops == 1461);
  flow.retire(1);  // only the other colour's 39 drops will remain
  flow.go(0, {}, 40);
  // Deliberately do not call report(): the producer's last known occupancy is still 1461.
  const unsigned admitted = flow.hit(h);
  REQUIRE(admitted == 19);
  flow.go(0, {}, 40);
  const unsigned drawn = flow.report().drops;
  std::printf("blood admission after retirement: 39 kept, %u admitted, %u total\n", admitted, drawn);
  CHECK(drawn == 39 + admitted);
}

TEST_CASE("single drops reserve capacity for each other and for a following hit") {
  Flow flow;
  Hit h = pistol(87);
  h.drops = 238;
  for (int i = 0; i < 8; ++i) REQUIRE(flow.hit(h) > 0);
  flow.go(0, {}, 40);
  REQUIRE(flow.report().drops == 1461);
  const auto one = [&] { return flow.fling({0, 0, 40}, {0, 0, 1}, .2f, 0); };
  for (int i = 0; i < 16; ++i) REQUIRE(one());
  CHECK(flow.hit(h) == 0);  // only 23 left, less than two minimum hits
  for (int i = 0; i < 23; ++i) REQUIRE(one());
  CHECK(!one());
  flow.go(0, {}, 40);
  CHECK(flow.report().drops == kMostDrops);
}

TEST_CASE("what was just handed to the thread is counted, however far it is") {
  for (int turn = 0; turn < 20; ++turn) {
    Flow flow;
    unsigned drops = 0, hits = 0;
    while (const unsigned more = flow.hit(pistol(hits))) drops += more, ++hits;
    CHECK(drops > kMostDrops * 9 / 10 && drops <= kMostDrops);
    CHECK(!flow.fling({0, 0, 40}, {0, 0, 10}, .5f, 0) == (drops >= kMostDrops));
    // The next picture takes all of it over. Whether its thread is through, half way or has not begun: there is no room.
    flow.go(kFrame, Look{{-60, -90, 60}, 960}, 40);
    CHECK(flow.hit(pistol(99)) == 0);
    CHECK(flow.report().drops > kMostDrops / 2);
    CHECK(flow.hit(pistol(99)) <= kMostDrops - flow.report().drops);
    flow.clear();
    CHECK(flow.hit(pistol(99)) == 147);
  }
}

// ---- Lua ----

using namespace nl::glass::test;
namespace {
struct Module {
  Lua lua;
  lua_State state{};
  Value api;
  Module() {
    state.luabase = &lua;
    lua.CreateTable();
    nl::fluid::open_blood(&lua);
    if (lua.Top() != 1) throw std::runtime_error("open_blood left something on the stack");
    api = lua.at(-1);
    lua.stack.clear();
  }
  ~Module() { nl::fluid::close_blood(); }
  std::vector<Value> call(const char* name, std::vector<Value> args = {}) {
    lua.stack = args;
    const auto fn = api.table->at(std::string("s") + name).f;
    const int returns = fn(&state);
    if (lua.Top() != static_cast<int>(args.size()) + returns) throw std::runtime_error("binding stack imbalance");
    return {lua.stack.end() - returns, lua.stack.end()};
  }
};
Value num(double n) { return Value::num(n); }
bool refused(const std::vector<Value>& v) { return v.size() == 2 && v[0].type == Type::Bool && !v[0].b && v[1].type == Type::String && !v[1].s.empty(); }
std::vector<Value> nums(std::initializer_list<double> values) {
  std::vector<Value> out;
  for (const double v : values) out.push_back(num(v));
  return out;
}
}  // namespace

TEST_CASE("blood's Lua functions check every number and leave the stack as it was") {
  Module m;
  const double nan = std::numeric_limits<double>::quiet_NaN();
  CHECK(refused(m.call("BloodOpen")));  // no path tracer runs here
  CHECK(refused(m.call("BloodHit")));
  CHECK(refused(m.call("BloodHit", nums({0, 0, 50, 1, 0, 0, 1.7, 72, 0}))));
  CHECK(refused(m.call("BloodHit", nums({nan, 0, 50, 1, 0, 0, 1.7, 72, 0, 1}))));
  CHECK(refused(m.call("BloodHit", nums({0, 0, 50, 1, 0, 0, 1.7, 72, 32, 1}))));
  CHECK(refused(m.call("BloodHit", nums({0, 0, 50, 1, 0, 0, 1.7, 7.5, 0, 1}))));
  CHECK(refused(m.call("BloodHit", {Value::text("a"), num(0), num(0), num(0), num(0), num(0), num(0), num(0), num(0), num(0)})));
  CHECK(refused(m.call("BloodGo", nums({-1, 0, 0, 0, 960, 40}))));
  CHECK(refused(m.call("BloodAsk", nums({1}))));
  CHECK(refused(m.call("BloodLanding", nums({1}))));
  CHECK(refused(m.call("BloodAnswer", nums({1, 2, 0, 0, 1}))));
  CHECK(refused(m.call("BloodLetGo", nums({0, 0, 0, 0}))));
  CHECK(refused(m.call("BloodColour", nums({0, 2, 0, 0}))));
  CHECK(m.call("BloodColour", nums({0, .3, .01, .008}))[0].b);
  CHECK(m.call("BloodStyle", nums({.08, .5, 1}))[0].b);
  REQUIRE(m.call("BloodHit", nums({0, 0, 50, 1, 0, 0, 1.7, 147, 0, 1}))[0].n == 147);
  // A picture after the other, with a floor at 0.
  unsigned asked = 0, landed = 0;
  bool busy = true;
  for (int k = 0; k < 60 * 3 && busy; ++k) {
    const auto step = m.call("BloodStep");
    REQUIRE(step.size() == 5);
    CHECK(step[4].n == (k == 0 ? 0 : 1));  // slot zero still colours the wet patches at rest
    busy = step[0].b;
    for (int i = 1; i <= step[1].n; ++i) {
      const auto l = m.call("BloodLanding", nums({static_cast<double>(i)}));
      REQUIRE(l.size() == 14);
      if (l[0].n != 1) continue;
      ++landed;
      CHECK(l[2].n > 0 && l[8].n > .99);
      CHECK(m.call("BloodLanded", {num(i), l[3], l[4], num(0), num(0), num(0), num(1), num(0), Value::boolean(true)})[0].b);
    }
    for (int i = 1; i <= step[2].n; ++i) {
      const auto a = m.call("BloodAsk", nums({static_cast<double>(i)}));
      REQUIRE(a.size() == 6);
      ++asked;
      if (a[5].n < 0) CHECK(m.call("BloodAnswer", nums({static_cast<double>(i), a[2].n / (a[2].n - a[5].n), 0, 0, 1}))[0].b);
      else CHECK(m.call("BloodAnswer", nums({static_cast<double>(i), 1}))[0].b);
    }
    CHECK(m.call("BloodGo", nums({1.0 / 60, 0, -100, 60, 960, 40}))[0].b);
  }
  CHECK(asked > 20 && landed > 5);
  const auto stats = m.call("BloodStats");
  REQUIRE(stats.size() == 1 && stats[0].type == Type::Table);
  CHECK(stats[0].table->at("shits").n == 1);
  CHECK(m.call("BloodDrop", nums({0, 0, 40, 0, 0, 0, .2, 0}))[0].b);
  CHECK(refused(m.call("BloodDrop", nums({0, 0, 40, 0, 0, 0, 0, 0}))));
  CHECK(m.call("BloodStream", nums({3, 0, 0, 40, 1, 0, 0, 1, 1, 1.5, 0, 5}))[0].b);
  CHECK(m.call("BloodEnd", nums({3}))[0].b);
  CHECK(refused(m.call("BloodRetire", nums({-1}))));
  CHECK(m.call("BloodRetire", nums({2147483648.0}))[0].b);
  CHECK(m.call("BloodClear")[0].b);
  CHECK(m.call("BloodStep")[4].n == 0);
  // Another realm's Lua gets nothing.
  Lua foreign;
  lua_State f{};
  f.luabase = &foreign;
  CHECK(m.api.table->at("sBloodStats").f(&f) == 2);
  CHECK(foreign.at(-2).type == Type::Bool && !foreign.at(-2).b);
}

TEST_CASE("blood is not promised before the renderer can draw it") {
  // Lua leaves the drops of before out as soon as the view says that it is open.
  View view;
  const char* why = nullptr;
  CHECK(!view.open(why));
  const auto renderer = LoadLibraryW(NL_BLOOD_FAKES_DIR L"\\remix\\d3d9.dll");
  REQUIRE(renderer != nullptr);
  const auto ready = reinterpret_cast<void (*)(int)>(reinterpret_cast<void*>(GetProcAddress(renderer, "nl_remix_ready")));
  why = nullptr;
  CHECK(!view.open(why));  // its interface is there, its device is not
  CHECK(!view.opened());
  CHECK(why != nullptr);
  ready(1);
  CHECK(view.open(why));
  CHECK(view.opened());
  CHECK(view.stats().materials == 1);

  // A colour change wakes a resting pool without another hit. Its geometry is unchanged and
  // the fresh material must reach the persistent mesh. A second identical setting needs no mesh.
  Flow flow;
  REQUIRE(flow.open(why));
  Room room = yard();
  const Look look{{-60, -90, 60}, 960};
  REQUIRE(flow.colour(31, {.3f, .005f, .004f}));
  REQUIRE(flow.fling({0, 0, 2}, {0, 0, -5}, .24f, 31));
  bool saw_contact = false;
  for (unsigned k = 0; k < 240; ++k) {
    const auto& r = flow.report();
    if (!r.busy) break;
    for (unsigned i = 0; i < r.landings.size(); ++i) {
      const auto& landing = r.landings[i];
      REQUIRE(landing.colour == 31);
      CHECK(r.colours == 0x80000000u);
      saw_contact = true;
      flow.landed(i, landing.at, {0, 0, 1}, 0, true);
    }
    for (unsigned i = 0; i < r.asks.size(); ++i) {
      const auto t = room.trace(r.asks[i].from, r.asks[i].to);
      flow.answer(i, t.solid ? -1 : t.share, t.normal);
    }
    flow.go(kFrame, look, 40);
  }
  REQUIRE(saw_contact);
  REQUIRE(!flow.report().busy && flow.report().lying > 0);
  CHECK(flow.report().colours == 0x80000000u);
  const auto before = flow.view_stats().meshes;
  for (unsigned i = 0; i < 1100; ++i) REQUIRE(flow.colour(31, {.02f, .107f, .807f}));
  flow.go(kFrame, look, 40);
  CHECK(flow.view_stats().meshes == before + 1);
  CHECK(flow.colour(31, {.02f, .107f, .807f}));
  flow.go(kFrame, look, 40);
  CHECK(flow.view_stats().meshes == before + 1);
  flow.retire(0x80000000u);
  flow.go(kFrame, look, 40);
  CHECK(flow.report().colours == 0 && flow.report().lying == 0);
  flow.clear();
  CHECK(flow.report().colours == 0 && flow.report().lying == 0);
}
