// What the rays find: the tree against every body asked one by one, the readers on files made here, walls, detours and rooms against the formulas.
#include "nl_test.h"

#include "../acoustics.h"
#include "../loudness.h"
#include "../mapjob.h"
#include "rooms.h"

#include <chrono>
#include <cmath>
#include <cstring>
#include <random>

using namespace nl::audio;

namespace {

struct Bytes : std::vector<std::uint8_t> {
  template <class... T>
  void put(T... v) {
    (append(&v, sizeof(v)), ...);
  }
  void append(const void* p, std::size_t n) { insert(end(), static_cast<const std::uint8_t*>(p), static_cast<const std::uint8_t*>(p) + n); }
};
// A hall of six brushes and a door "*1", as the game's compiler would write them.
Bytes map_file() {
  Bytes lump[64];
  const char names[] = "concrete/concretefloor001a\0tools/toolsskybox\0metal/metaldoor001a";
  lump[43].append(names, sizeof(names));
  lump[44].put(0, 27, 45);
  for (int i = 0; i < 3; ++i) lump[2].put(0.f, 0.f, 0.f, i, 1, 1, 1, 1);
  for (int i = 0; i < 3; ++i) {
    for (int k = 0; k < 16; ++k) lump[6].put(0.f);
    lump[6].put(i == 1 ? 4 : 0, i);
  }
  int brushes = 0, sides = 0;
  const auto brush = [&](V3 lo, V3 hi, int info) {
    lump[18].put(sides, 6, 1);
    for (const Face& f : rooms::slab(lo, hi, Matter::generic)) {
      lump[1].put(f.n.x, f.n.y, f.n.z, f.d, 0);
      lump[19].put(static_cast<std::uint16_t>(sides++), static_cast<std::int16_t>(info), std::int16_t(-1), std::int16_t(0));
    }
    lump[17].put(static_cast<std::uint16_t>(brushes++));
  };
  brush({-16, -16, -16}, {528, 528, 0}, 0);
  brush({-16, -16, 256}, {528, 528, 272}, 1);
  brush({-16, -16, 0}, {0, 528, 256}, 0);
  brush({512, -16, 0}, {528, 528, 256}, 0);
  brush({0, -16, 0}, {512, 0, 256}, 0);
  brush({0, 512, 0}, {512, 528, 256}, 0);
  brush({-4, -24, 0}, {4, 24, 96}, 2);
  for (int leaf = 0; leaf < 2; ++leaf) {
    lump[10].put(1, 0, 0, 0, 0, 0);
    lump[10].put(static_cast<std::uint16_t>(leaf ? 6 : 0), static_cast<std::uint16_t>(leaf ? 1 : 6), 0);
  }
  for (int m = 0; m < 2; ++m) lump[14].put(0.f, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f, -1 - m, 0, 0);
  Bytes out;
  out.put(0x50534256, 20);
  int at = 1036;
  for (int i = 0; i < 64; ++i) {
    out.put(at, static_cast<int>(lump[i].size()), i == 10 ? 1 : 0, 0);
    at += static_cast<int>(lump[i].size());
  }
  out.put(0);
  for (const auto& l : lump) out.append(l.data(), l.size());
  return out;
}
// A box of 40 by 20 by 80 units in the physics library's own words.
Bytes hull_file() {
  constexpr float m = .0254f;
  Bytes surface;
  for (int i = 0; i < 7; ++i) surface.put(0.f);
  surface.put(0, 48, 0, 0, 0);
  surface.put(0, 28, 0.f, 0.f, 0.f, 1.f, 0);  // the only node: a leaf, its ledge right behind it
  const int tri[12][3] = {{0, 1, 3}, {0, 3, 2}, {4, 6, 7}, {4, 7, 5}, {0, 4, 5}, {0, 5, 1}, {2, 3, 7}, {2, 7, 6}, {0, 2, 6}, {0, 6, 4}, {1, 5, 7}, {1, 7, 3}};
  surface.put(16 + 12 * 16, 0, 0, static_cast<std::int16_t>(12), std::int16_t(0));
  for (const auto& t : tri) surface.put(0, t[0], t[1], t[2]);
  for (int i = 0; i < 8; ++i) surface.put((i & 1 ? 20 : -20) * m, -(i & 4 ? 80 : 0) * m, (i & 2 ? 10 : -10) * m, 0.f);
  Bytes out;
  out.put(16, 0, 1, 0, static_cast<int>(surface.size()) + 28, 0x59485056, 0x100, static_cast<int>(surface.size()), 0.f, 0.f, 0.f, 0);
  out.append(surface.data(), surface.size());
  const char text[] = "solid {\n\"index\" \"0\"\n\"surfaceprop\" \"wood_crate\"\n}\n";
  out.append(text, sizeof(text));
  return out;
}
SoundAnswer settle(Acoustics& a, V3 listener, V3 source, int rounds, RoomAnswer* room = nullptr, bool own = false, float level = 75) {
  const SourceQuery q{1, source, 10, multiplier_of(level), 0, own};
  a.ask(listener, {q});
  for (int i = 0; i < rounds; ++i) a.round(.05f);
  const auto out = a.answers();
  if (room) *room = out->room;
  return out->sounds.empty() ? SoundAnswer{} : out->sounds[0].second;
}

}  // namespace

TEST_CASE("rays: the tree answers as every body asked one by one") {
  std::mt19937 r(3);
  std::uniform_real_distribution<float> at(-2000, 2000), size(4, 200);
  auto scene = std::make_shared<Scene>();
  Bodies all;
  for (int i = 0; i < 1500; ++i) {
    const V3 lo{at(r), at(r), at(r)}, hi = lo + V3{size(r), size(r), size(r)};
    scene->body(rooms::slab(lo, hi, Matter::wood));
    all.add(rooms::slab(lo, hi, Matter::wood));
  }
  scene->finish();
  const World world(scene, nullptr);
  int wrong = 0;
  for (int i = 0; i < 4000; ++i) {
    const V3 o{at(r), at(r), at(r)}, d = unit(V3{at(r), at(r), at(r)});
    float best = 3000;
    for (int b = 0; b < all.size(); ++b) {
      float from, to;
      if (all.cross(b, o, d, best, from, to) && from > 0) best = from;
    }
    Hit hit;
    const bool any = world.hit(o, d, 3000, hit);
    wrong += any != (best < 3000) || (any && std::abs(hit.t - best) > .01f) || world.clear(o, o + d * 3000) != (best >= 3000);
  }
  CHECK(wrong == 0);
}

TEST_CASE("rays: a map and a prop out of their files, and nothing out of broken ones") {
  const Bytes file = map_file();
  MapJob job(file.size());
  for (auto next = job.needs(); !next.empty(); next = job.needs())
    for (const auto& n : next) job.feed(n.offset, std::span(file).subspan(n.offset, n.length));
  const auto wait = [&](MapJob::State s) {
    for (int i = 0; i < 2000 && job.state() != s && job.state() != MapJob::State::failed; ++i) std::this_thread::sleep_for(std::chrono::milliseconds(1));
    return job.state() == s;
  };
  REQUIRE(wait(MapJob::State::asking));
  REQUIRE(job.geometry().textures.size() == 3 && job.geometry().models.size() == 2);
  CHECK(job.geometry().models[0].size() == 6 && job.geometry().models[1].size() == 1);
  job.surface(0, "concrete");
  job.build();
  REQUIRE(wait(MapJob::State::ready));
  const World world(job.scene(), nullptr);
  Hit hit;
  REQUIRE(world.hit({256, 256, 100}, {0, 0, -1}, 1000, hit));
  CHECK(std::abs(hit.t - 100) < .01f && hit.matter == Matter::concrete);
  REQUIRE(world.hit({256, 256, 100}, {0, 0, 1}, 1000, hit));
  CHECK(hit.matter == Matter::sky);
  REQUIRE(job.brushes(1) && job.brushes(1)->size() == 1);
  CHECK(job.brushes(1)->matter(0) == Matter::metal);

  // Every cut of the file ends in an error, not in a crash.
  for (std::size_t cut = 1036; cut < file.size(); cut += 97) {
    Bytes broken = file;
    for (std::size_t i = cut; i < std::min(cut + 40, broken.size()); ++i) broken[i] = 0xff;
    try {
      MapFile m(broken.size());
      for (auto next = m.needs(); !next.empty(); next = m.needs())
        for (const auto& n : next) m.feed(n.offset, std::span(broken).subspan(n.offset, n.length));
      m.read({});
    } catch (const MapError&) {}
  }

  const Bytes prop = hull_file();
  const Hulls hulls = read_hulls(prop);
  REQUIRE(hulls.bodies.size() == 1);
  CHECK(hulls.bodies[0].size() == 6 && hulls.surface == "wood_crate");
  const V3 lo = hulls.boxes[0].lo, hi = hulls.boxes[0].hi;
  CHECK(std::abs(hi.x - 20) < .1f && std::abs(lo.x + 20) < .1f && std::abs(hi.y - 10) < .1f && std::abs(hi.z - 80) < .1f && std::abs(lo.z) < .1f);
  for (std::size_t cut = 0; cut < prop.size(); cut += 5) (void)read_hulls(std::span(prop).first(cut));
}

TEST_CASE("rays: walls take more the heavier and the deeper they are, and a door left open is heard as one") {
  const auto through = [](Matter m, float depth, bool door, SoundAnswer* out = nullptr) {
    auto scene = std::make_shared<Scene>();
    rooms::room(*scene, {-600, -300, 0}, {600, 300, 160}, Matter::plaster);
    scene->body(rooms::slab({-depth / 2, -300, 0}, {depth / 2, door ? 150.0f : 300.0f, 160}, m));
    scene->finish();
    Acoustics a;
    a.world(scene);
    const SoundAnswer s = settle(a, {-300, -100, 64}, {300, -100, 64}, 40);
    if (out) *out = s;
    return s;
  };
  const SoundAnswer thin = through(Matter::wood, 4, false), thick = through(Matter::wood, 16, false), stone = through(Matter::concrete, 16, false);
  CHECK(thin.seen == 0 && thick.seen < .01f);
  CHECK(thin.direct[1] > thick.direct[1] && thick.direct[1] > stone.direct[1]);
  for (const auto& s : {thin, thick, stone}) CHECK(s.direct[0] > s.direct[1] && s.direct[1] > s.direct[2]);
  CHECK(db(stone.direct[1]) < -20 && db(stone.direct[1]) > -45);
  CHECK(db(thin.direct[1]) < -5);
  CHECK(stone.bent.most() < .01f);
  // The opening is at y = 150 to 300: the sound comes from its near edge, later and duller by the detour.
  const SoundAnswer open = through(Matter::concrete, 16, true);
  std::printf("    door: seen %.2f, bent %.1f %.1f %.1f dB, %.0f units more, towards %.2f %.2f\n", open.seen, db(open.bent[0]), db(open.bent[1]), db(open.bent[2]), open.bent_delay / kSamplesPerUnit,
              open.bent_direction.x, open.bent_direction.y);
  CHECK(open.seen < .01f && open.bent[0] > .1f && open.bent[0] > open.bent[2]);
  const V3 edge = unit(V3{-8, 150, 64} - V3{-300, -100, 64});
  CHECK(open.bent_direction.dot(edge) > .985f);
  const float way = 2 * std::hypot(292.0f, 250.0f) + 16 - 600;
  CHECK(std::abs(open.bent_delay / kSamplesPerUnit - way) < 25);
  // The same crate that hides a sound does not hide its own.
  auto scene = std::make_shared<Scene>();
  scene->body(rooms::slab({-1000, -1000, -16}, {1000, 1000, 0}, Matter::grass));
  scene->finish();
  auto shape = std::make_shared<Bodies>();
  shape->add(rooms::slab({-40, -40, -40}, {40, 40, 40}, Matter::wood));
  const World world(scene, std::make_shared<Things>(std::vector<Thing>{{9, shape, {200, 0, 40}, {{0, 1, 0}, {-1, 0, 0}, {0, 0, 1}}}}));
  CHECK(!world.clear({0, 0, 40}, {400, 0, 40}));
  CHECK(world.clear({0, 0, 40}, {400, 0, 40}, 9));
}

TEST_CASE("rays: rooms ring as long and as loud as Eyring and the diffuse field say") {
  struct Room {
    V3 size;
    Matter matter;
  };
  for (const Room& r : {Room{{400, 300, 200}, Matter::plaster}, Room{{260, 200, 160}, Matter::carpet}, Room{{1600, 1200, 500}, Matter::concrete}}) {
    auto scene = std::make_shared<Scene>();
    rooms::room(*scene, {0, 0, 0}, r.size, r.matter);
    scene->finish();
    Acoustics a;
    a.settings({2, 1, 1});
    a.world(scene);
    RoomAnswer room;
    const V3 listener = r.size * .37f, source{r.size.x * .7f, r.size.y * .6f, r.size.z * .45f};
    settle(a, listener, source, 60, &room);
    const V3 m = r.size * kMetres;
    const float volume = m.x * m.y * m.z, surface = 2 * (m.x * m.y + m.y * m.z + m.z * m.x);
    constexpr float air[3] = {.001f, .007f, .10f};
    for (int b = 0; b < kBands; ++b) {
      const float swallowed = material(r.matter).absorbs[b];
      const float eyring = .161f * volume / (-surface * std::log(1 - swallowed) + 4 * volume * air[b] / 4.343f);
      CHECK(std::abs(room.decay[b] / (eyring / (1 + eyring / 12)) - 1) < .22f);  // (long ones are shortened: a map's halls stand empty)
    }
    CHECK(room.open == 0);
  }
  // Under the open sky nothing rings.
  auto field = std::make_shared<Scene>();
  field->body(rooms::slab({-9000, -9000, -16}, {9000, 9000, 0}, Matter::grass));
  field->finish();
  Acoustics a;
  a.world(field);
  RoomAnswer room;
  const SoundAnswer s = settle(a, {0, 0, 64}, {300, 0, 40}, 30, &room);
  std::printf("    field: open %.2f, decay %.2f, late %.3f, seen %.2f, %d reflections\n", room.open, room.decay[1], s.late.most(), s.seen, s.early);
  CHECK(room.open > .9f && room.decay[1] < .3f && s.late.most() < .1f && s.seen == 1);
  CHECK(s.early >= 1);  // the ground
}

TEST_CASE("rays: the first answer comes at once and agrees with the later ones; a round is cheap") {
  auto scene = std::make_shared<Scene>();
  rooms::room(*scene, {0, 0, 0}, {800, 600, 200}, Matter::concrete);
  scene->finish();
  Acoustics a;
  a.world(scene);
  settle(a, {200, 200, 64}, {600, 400, 64}, 20);
  std::vector<SourceQuery> many;
  for (unsigned i = 0; i < 32; ++i) many.push_back({i + 10, {100 + 20.0f * static_cast<float>(i), 450, 60}, 10, multiplier_of(80), 0, false});
  a.ask({200, 200, 64}, {});  // (as in the game, where every block asks: only so the newest knowledge of the place is at hand)
  const SoundAnswer first = a.begin({200, 200, 64}, many[5]);
  a.ask({200, 200, 64}, many);
  for (int i = 0; i < 20; ++i) a.round(.05f);
  const auto out = a.answers();
  REQUIRE(out->sounds.size() == 32);
  const SoundAnswer& later = out->sounds[5].second;
  std::printf("    first: seen %.2f, %d reflections, late %.1f dB; later: seen %.2f, %d, %.1f dB\n", first.seen, first.early, db(first.late[1]), later.seen, later.early, db(later.late[1]));
  CHECK(first.seen == 1 && later.seen == 1 && first.early > 0);
  CHECK(std::abs(db(first.late[1]) - db(later.late[1])) < 5);
  std::printf("    32 sounds: %u rays, %.2f ms a round\n", out->rays, out->milliseconds);
}

TEST_CASE("rays: a sound inside a wall is heard on whichever side the listener is") {
  auto scene = std::make_shared<Scene>();
  scene->body(rooms::slab({-10, -4000, -4000}, {10, 4000, 4000}, Matter::concrete));
  scene->finish();
  Acoustics a;
  a.world(scene);
  const float here = settle(a, {300, 0, 64}, {0, 0, 64}, 10).direct[1], beyond = settle(a, {-300, 0, 64}, {0, 0, 64}, 10).direct[1];
  CHECK(here > .9f && beyond > .9f);
}
