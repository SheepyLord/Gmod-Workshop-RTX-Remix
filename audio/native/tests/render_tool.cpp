// nl_audio_render <scene.txt> <out.wav> [--game]: plays sounds through the geometry of a map (or of rooms written down) as the module would in the game,
// and writes what two ears hear. --game writes the game's own way instead: its two-speaker law and its 10 dB for any wall, for a comparison.
// nl_audio_render --engine <engine.dll>: whether the module knows this engine's sound device.
//
// A scene is lines of words:
//   heads <file> | head <n>            map <file.bsp> | room x y z x y z <material> | slab x y z x y z <material>
//   set room|walls|quality <value>     seconds <s>
//   ear <t> x y z <yaw> [pitch]        where the listener is; straight lines between the times
//   sound <name> <noise|shots|steps|tone|voice|file.wav> <level dB> [from to]      at <name> <t> x y z
// Prints every quarter of a second what the rays say of each sound.
#include "../acoustics.h"
#include "../device.h"
#include "../loudness.h"
#include "../mapjob.h"
#include "../render.h"
#include "rooms.h"

#include <chrono>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <map>
#include <sstream>

using namespace nl::audio;

namespace {

struct Key {
  float t;
  V3 at;
  float yaw = 0, pitch = 0;
};
Key along(const std::vector<Key>& keys, float t) {
  if (keys.empty()) return {};
  for (std::size_t i = 1; i < keys.size(); ++i)
    if (t < keys[i].t) {
      const Key &a = keys[i - 1], &b = keys[i];
      const float f = std::clamp((t - a.t) / std::max(b.t - a.t, 1e-6f), 0.0f, 1.0f);
      return {t, mix(a.at, b.at, f), a.yaw + (b.yaw - a.yaw) * f, a.pitch + (b.pitch - a.pitch) * f};
    }
  return keys.back();
}
struct Sound {
  std::string kind;
  float level = 75, from = 0, to = 1e9f;
  std::vector<Key> keys;
  std::vector<float> samples;
  int voice = -1;
};
std::vector<std::uint8_t> load(const std::string& path) {
  std::ifstream f(path, std::ios::binary);
  if (!f) std::fprintf(stderr, "cannot read %s\n", path.c_str()), std::exit(2);
  return {std::istreambuf_iterator<char>(f), {}};
}
Matter named(const std::string& word) {
  for (int i = 0; i < static_cast<int>(Matter::count); ++i)
    if (word == material(static_cast<Matter>(i)).name) return static_cast<Matter>(i);
  return Matter::generic;
}
// Sounds made here, so that nothing of the game is needed.
std::vector<float> make(const std::string& kind, int n) {
  std::vector<float> x(static_cast<std::size_t>(n));
  unsigned seed = 7;
  const auto white = [&] {
    seed = seed * 1664525u + 1013904223u;
    return static_cast<float>(static_cast<std::int32_t>(seed)) / 2147483648.0f;
  };
  float low = 0, lower = 0;
  for (int i = 0; i < n; ++i) {
    const float t = static_cast<float>(i) / kRate, w = white();
    low += (w - low) * .2f, lower += (w - lower) * .03f;
    float v = 0;
    if (kind == "noise") v = (w * .25f + low) * 6000;
    else if (kind == "tone") v = 8000 * std::sin(6.2831853f * 440 * t);
    else if (kind == "shots") {
      const float b = std::fmod(t, 1.5f);
      v = b < .3f ? (w * std::exp(-b / .012f) + 3 * low * std::exp(-b / .05f) + 6 * lower * std::exp(-b / .09f)) * 14000 : 0;
    } else if (kind == "steps") {
      const float b = std::fmod(t, .5f);
      v = b < .1f ? (low * 2 + lower * 5) * std::exp(-b / .02f) * 9000 : 0;
    } else if (kind == "voice") {
      const float b = std::fmod(t, .4f), pitch = 130 + 20 * std::sin(2.1f * t);
      for (int h = 1; h < 24; ++h) v += std::sin(6.2831853f * pitch * static_cast<float>(h) * t) / static_cast<float>(h) * (h * pitch > 500 && h * pitch < 900 ? 3.0f : 1.0f);
      v *= b < .28f ? 2600 * std::sin(3.14159f * b / .28f) : 0;
    }
    x[static_cast<std::size_t>(i)] = std::clamp(v, -32000.0f, 32000.0f);
  }
  return x;
}
std::vector<float> wav(const std::string& path) {
  const auto b = load(path);
  std::vector<float> out;
  std::uint16_t channels = 1, bits = 16;
  for (std::size_t at = 12; at + 8 <= b.size();) {
    std::uint32_t size;
    std::memcpy(&size, b.data() + at + 4, 4);
    if (!std::memcmp(b.data() + at, "fmt ", 4)) std::memcpy(&channels, b.data() + at + 10, 2), std::memcpy(&bits, b.data() + at + 22, 2);
    if (!std::memcmp(b.data() + at, "data", 4) && bits == 16)
      for (std::size_t i = at + 8; i + 2u * channels <= std::min(b.size(), at + 8 + size); i += 2u * channels) {
        std::int16_t s;
        std::memcpy(&s, b.data() + i, 2);
        out.push_back(s);
      }
    at += 8 + size + (size & 1);
  }
  return out;
}

}  // namespace

int main(int argc, char** argv) {
  if (argc == 3 && !std::strcmp(argv[1], "--engine")) {
    const HMODULE engine = LoadLibraryExA(argv[2], nullptr, DONT_RESOLVE_DLL_REFERENCES);
    device::Device device;
    std::string reason;
    const auto start = std::chrono::steady_clock::now();
    const bool known = engine && device::find(engine, device, reason);
    std::printf("%s (%.1f ms)\n", known ? "known" : reason.c_str(), std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count());
    return known ? 0 : 1;
  }
  if (argc < 3) return std::fprintf(stderr, "nl_audio_render <scene.txt> <out.wav> [--game]\n"), 2;
  const bool game = argc > 3 && !std::strcmp(argv[3], "--game");
  std::map<std::string, Sound> sounds;
  std::vector<Key> ear;
  AcousticSettings settings;
  std::shared_ptr<const Heads> heads;
  std::shared_ptr<const Scene> scene;
  auto rooms_scene = std::make_shared<Scene>();
  int head = 0;
  float seconds = 5;
  std::ifstream file(argv[1]);
  for (std::string line; std::getline(file, line);) {
    std::istringstream in(line);
    std::string word, name;
    in >> word;
    V3 a, b;
    if (word == "heads") {
      in >> name;
      std::string reason;
      heads = Heads::load(load(name), reason);
      if (!heads) return std::fprintf(stderr, "%s\n", reason.c_str()), 2;
    } else if (word == "head") in >> head;
    else if (word == "map") {
      in >> name;
      const auto bytes = load(name);
      const auto start = std::chrono::steady_clock::now();
      MapJob job(bytes.size());
      for (auto next = job.needs(); !next.empty(); next = job.needs())
        for (const auto& n : next) job.feed(n.offset, std::span(bytes).subspan(n.offset, n.length));
      while (job.state() == MapJob::State::parsing) std::this_thread::sleep_for(std::chrono::milliseconds(1));
      const auto props = job.geometry().props.size();
      job.build();
      while (job.state() == MapJob::State::building) std::this_thread::sleep_for(std::chrono::milliseconds(1));
      if (job.state() != MapJob::State::ready) return std::fprintf(stderr, "map: %s\n", job.reason().c_str()), 2;
      scene = job.scene();
      std::printf("map: %d bodies, %d triangles, %zu props without hulls, %.1f MB, %.0f ms\n", scene->bodies(), scene->triangles(), props, double(scene->bytes()) / 1e6,
                  std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count());
    } else if (word == "room" || word == "slab") {
      in >> a.x >> a.y >> a.z >> b.x >> b.y >> b.z >> name;
      if (word == "room") rooms::room(*rooms_scene, a, b, named(name));
      else rooms_scene->body(rooms::slab(a, b, named(name)));
    } else if (word == "set") {
      float v;
      in >> name >> v;
      if (name == "room") settings.room = v;
      if (name == "walls") settings.walls = v;
      if (name == "quality") settings.quality = static_cast<int>(v);
    } else if (word == "seconds") in >> seconds;
    else if (word == "ear") {
      Key k{};
      in >> k.t >> k.at.x >> k.at.y >> k.at.z >> k.yaw >> k.pitch;
      ear.push_back(k);
    } else if (word == "sound") {
      in >> name;
      Sound& s = sounds[name];
      in >> s.kind >> s.level;
      if (float f; in >> f) s.from = f, in >> s.to;
    } else if (word == "at") {
      Key k{};
      in >> name >> k.t >> k.at.x >> k.at.y >> k.at.z;
      sounds[name].keys.push_back(k);
    }
  }
  if (!scene && (rooms_scene->bodies() > 0)) rooms_scene->finish(), scene = rooms_scene;
  const int total = static_cast<int>(seconds * kRate);
  for (auto& [name, s] : sounds) s.samples = s.kind.ends_with(".wav") ? wav(s.kind) : make(s.kind, total);

  Renderer renderer;
  if (heads) renderer.heads(heads);
  renderer.setup(Output::headphones, head, 1);
  Acoustics acoustics;
  acoustics.settings(settings);
  acoustics.world(scene);
  std::vector<float> left(static_cast<std::size_t>(total)), right(static_cast<std::size_t>(total));
  double block_ms = 0, round_ms = 0, rays = 0;
  int blocks = 0, rounds = 0;
  float next_round = 0, next_print = 0;
  constexpr int n = 441;
  for (int at = 0; at + n <= total; at += n) {
    const float t = static_cast<float>(at) / kRate;
    const Key e = along(ear, t);
    V3 axis[3];
    axes_of({e.pitch, e.yaw, 0}, axis);
    const Listener listener{e.at, axis[0], axis[1], axis[2]};
    std::vector<SourceQuery> queries;
    unsigned serial = 0;
    for (auto& [name, s] : sounds) {
      ++serial;
      if (t >= s.from && t < s.to) queries.push_back({serial, along(s.keys, t).at, 10, multiplier_of(s.level), 0, false});
    }
    if (t >= next_round) {
      acoustics.ask(listener.position, queries);
      if (acoustics.round(.05f)) round_ms += acoustics.answers()->milliseconds, rays += acoustics.answers()->rays, ++rounds;
      next_round += .05f;
    }
    const auto answers = acoustics.answers();
    const auto start = std::chrono::steady_clock::now();
    renderer.begin(n);
    renderer.room(answers->room);
    serial = 0;
    for (auto& [name, s] : sounds) {
      ++serial;
      const bool on = t >= s.from && t < s.to;
      if (!on) {
        if (s.voice >= 0) renderer.close(s.voice), s.voice = -1;
        continue;
      }
      const V3 place = along(s.keys, t).at;
      const float gain = game_gain(multiplier_of(s.level), (place - listener.position).length());
      SoundAnswer a;
      for (const auto& [id, found] : answers->sounds) if (id == serial) a = found;
      const auto from = static_cast<std::size_t>(at) - static_cast<std::size_t>(s.from * kRate);
      if (game) {
        // 1 - (angle / 180)^1.5 to each side, and 2.7 dB for each of four looks that meet a wall.
        const float side = std::acos(std::clamp(unit(place - listener.position).dot(axis[1]), -1.0f, 1.0f)) / 3.14159265f, wall = from_db(-10.8f * (1 - a.seen));
        for (int i = 0; i < n && from + static_cast<std::size_t>(i) < s.samples.size(); ++i) {
          const float x = s.samples[from + static_cast<std::size_t>(i)] * gain * wall;
          left[static_cast<std::size_t>(at + i)] += x * (1 - std::pow(side, 1.5f)), right[static_cast<std::size_t>(at + i)] += x * (1 - std::pow(1 - side, 1.5f));
        }
        continue;
      }
      if (s.voice < 0) s.voice = renderer.open();
      if (from < s.samples.size()) std::copy_n(s.samples.begin() + static_cast<std::ptrdiff_t>(from), std::min<std::size_t>(n, s.samples.size() - from), renderer.input(s.voice));
      SoundState state;
      state.position = place, state.gain = gain;
      renderer.sound(s.voice, state, a);
      if (t >= next_print)
        std::printf("%5.2f %-8s seen %.2f direct %5.1f %5.1f %5.1f dB, bent %5.1f %5.1f %5.1f dB +%.0f, %d reflections, tail %5.1f dB\n", t, name.c_str(), a.seen,
                    db(a.direct[0]), db(a.direct[1]), db(a.direct[2]), db(a.bent[0]), db(a.bent[1]), db(a.bent[2]), a.bent_delay, a.early, db(a.late[1]));
    }
    if (t >= next_print) {
      std::printf("%5.2f room: %.2f %.2f %.2f s, open %.2f, %d echoes\n", t, answers->room.decay[0], answers->room.decay[1], answers->room.decay[2], answers->room.open, answers->room.echoes);
      next_print += .25f;
    }
    float* const to[5] = {left.data() + at, right.data() + at, nullptr, nullptr, nullptr};
    if (!game) renderer.render(listener, to);
    block_ms += std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count(), ++blocks;
  }
  std::ofstream out(argv[2], std::ios::binary);
  const auto put = [&](auto v) { out.write(reinterpret_cast<const char*>(&v), sizeof(v)); };
  out.write("RIFF", 4), put(static_cast<std::uint32_t>(36 + total * 4)), out.write("WAVEfmt ", 8), put(16u), put(std::uint16_t(1)), put(std::uint16_t(2)), put(44100u);
  put(176400u), put(std::uint16_t(4)), put(std::uint16_t(16)), out.write("data", 4), put(static_cast<std::uint32_t>(total * 4));
  for (std::size_t i = 0; i < left.size(); ++i)
    for (const float v : {left[i], right[i]}) put(static_cast<std::int16_t>(std::lround(std::clamp(v, -32768.0f, 32767.0f))));
  std::printf("%zu sounds: %.3f ms a block of 10 ms, %.2f ms a round of %.0f rays (20 a second)\n", sounds.size(), block_ms / blocks, rounds ? round_ms / rounds : 0,
              rounds ? rays / rounds : 0);
  return 0;
}
