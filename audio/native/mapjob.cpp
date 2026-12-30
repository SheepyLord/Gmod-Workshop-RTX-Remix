#include "mapjob.h"

#include <windows.h>

#include <algorithm>
#include <array>

namespace nl::audio {

MapJob::MapJob(std::size_t file_size) : file_(file_size) {}
MapJob::~MapJob() {
  if (thread_.joinable()) thread_.request_stop(), thread_.join();
}

template <class Work>
void MapJob::run(State during, State after, Work&& work) {
  if (thread_.joinable()) thread_.join();
  state_ = during;
  thread_ = std::jthread([this, after, work = std::forward<Work>(work)](const std::stop_token& stop) {
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
    try {
      work(stop);
      state_ = after;
    } catch (const std::exception& e) {
      reason_ = e.what();
      state_ = State::failed;
    }
  });
}

std::vector<MapFile::Range> MapJob::needs() {
  if (state_ != State::reading) return {};
  auto next = file_.needs();
  if (next.empty())
    run(State::parsing, State::asking, [this](const std::stop_token& stop) {
      geometry_ = file_.read(stop);
      file_ = MapFile(1036);  // (the bytes have done their work)
      matter_.assign(geometry_.textures.size(), Matter::count);
      phy_.resize(geometry_.prop_models.size());
    });
  return next;
}
void MapJob::surface(std::size_t texture, std::string_view property) {
  if (state_ == State::asking && texture < matter_.size()) matter_[texture] = matter_of_surface(property);
}
void MapJob::hulls(std::size_t model, std::span<const std::uint8_t> phy) {
  if (state_ == State::asking && model < phy_.size()) phy_[model].assign(phy.begin(), phy.end());
}
void MapJob::build() {
  if (state_ == State::asking) run(State::building, State::ready, [this](const std::stop_token& stop) { assemble(stop); });
}

std::vector<Face> MapJob::faces(const MapBrush& brush) const {
  // A brush is of what most of its painted sides are; the sides nobody sees are too.
  std::array<int, static_cast<std::size_t>(Matter::count)> votes{};
  for (std::uint32_t i = 0; i < brush.count; ++i) {
    const MapSide& s = geometry_.sides[brush.first + i];
    if (s.texture >= 0 && !s.sky) ++votes[static_cast<std::size_t>(matter_[static_cast<std::size_t>(s.texture)])];
  }
  const auto most = std::ranges::max_element(votes);
  const Matter all = brush.water ? Matter::water : *most > 0 ? static_cast<Matter>(most - votes.begin()) : Matter::concrete;
  std::vector<Face> out;
  out.reserve(brush.count);
  for (std::uint32_t i = 0; i < brush.count; ++i) {
    const MapSide& s = geometry_.sides[brush.first + i];
    out.push_back({s.n, s.d, s.sky ? Matter::sky : brush.water || s.texture < 0 ? all : matter_[static_cast<std::size_t>(s.texture)]});
  }
  return out;
}

void MapJob::assemble(const std::stop_token& stop) {
  const auto alive = [&] {
    if (stop.stop_requested()) throw MapError("stopped");
  };
  for (std::size_t i = 0; i < matter_.size(); ++i) {
    if (matter_[i] == Matter::count) matter_[i] = matter_of_texture(geometry_.textures[i]);
    if (matter_[i] == Matter::count) matter_[i] = Matter::generic;
  }
  auto scene = std::make_shared<Scene>();
  for (std::size_t m = 0; m < geometry_.models.size(); ++m) {
    auto own = m ? std::make_shared<Bodies>() : nullptr;
    for (const MapBrush& b : geometry_.models[m]) {
      const auto f = faces(b);
      if (m == 0) scene->body(f);
      else own->add(f);
    }
    brush_models_.push_back(std::move(own));
    alive();
  }
  for (const MapTriangle& t : geometry_.triangles) scene->triangle(t.a, t.b, t.c, t.texture >= 0 ? matter_[static_cast<std::size_t>(t.texture)] : Matter::dirt);
  std::vector<Hulls> hulls;
  std::vector<Matter> made;
  for (const auto& phy : phy_) {
    hulls.push_back(read_hulls(phy));
    const Matter m = matter_of_surface(hulls.back().surface);
    made.push_back(m == Matter::count ? Matter::generic : m);
  }
  alive();
  std::size_t count = 0;
  for (const MapProp& p : geometry_.props) {
    if (++count % 256 == 0) alive();
    const Hulls& h = hulls[static_cast<std::size_t>(p.model)];
    if (made[static_cast<std::size_t>(p.model)] == Matter::grate) continue;
    V3 axis[3];
    axes_of(p.angles, axis);
    for (std::size_t b = 0; b < h.bodies.size(); ++b) {
      const V3 size = (h.boxes[b].hi - h.boxes[b].lo) * p.scale;
      if (std::max({size.x, size.y, size.z}) < 24) continue;  // too small to hide or mirror anything one hears
      std::vector<Face> f = h.bodies[b];
      for (Face& face : f) {
        face.n = axis[0] * face.n.x + axis[1] * face.n.y + axis[2] * face.n.z;
        face.d = face.d * p.scale + face.n.dot(p.origin);
        face.matter = made[static_cast<std::size_t>(p.model)];
      }
      Box box;
      for (int c = 0; c < 8; ++c) {
        const Box& o = h.boxes[b];
        const V3 corner = V3{c & 1 ? o.hi.x : o.lo.x, c & 2 ? o.hi.y : o.lo.y, c & 4 ? o.hi.z : o.lo.z} * p.scale;
        box.grow(p.origin + axis[0] * corner.x + axis[1] * corner.y + axis[2] * corner.z);
      }
      scene->body(f, &box);
    }
  }
  if (!scene->bodies() && !scene->triangles()) throw MapError("the map has nothing solid");
  alive();
  scene->finish();
  scene_ = std::move(scene);
  geometry_ = {};
  phy_.clear();
}

}  // namespace nl::audio
