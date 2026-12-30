#pragma once
// From a map's file to a finished scene, without holding up the game: the add-on reads the file in slices, a thread of its own takes it apart and builds.
#include "hulls.h"
#include "mapfile.h"
#include "scene.h"

#include <atomic>
#include <memory>
#include <string>
#include <thread>
#include <vector>

namespace nl::audio {

class MapJob {
 public:
  enum class State : int { reading, parsing, asking, building, ready, failed };
  explicit MapJob(std::size_t file_size);
  ~MapJob();

  // reading: the next stretches of the file; when there are none left the parsing begins.
  std::vector<MapFile::Range> needs();
  void feed(std::size_t offset, std::span<const std::uint8_t> bytes) {
    if (state_ == State::reading) file_.feed(offset, bytes);  // (later the other thread has it)
  }
  State state() const { return state_; }
  const std::string& reason() const { return reason_; }

  // asking: what the textures are made of and what the props collide with, by number; whatever is not answered is guessed or left out. Then build.
  const MapGeometry& geometry() const { return geometry_; }
  void surface(std::size_t texture, std::string_view property);
  void hulls(std::size_t model, std::span<const std::uint8_t> phy);
  void build();

  // ready
  std::shared_ptr<const Scene> scene() const { return scene_; }
  std::shared_ptr<const Bodies> brushes(std::size_t model) const { return model < brush_models_.size() ? brush_models_[model] : nullptr; }

 private:
  template <class Work>
  void run(State during, State after, Work&& work);
  void assemble(const std::stop_token& stop);
  std::vector<Face> faces(const MapBrush& brush) const;

  MapFile file_;
  MapGeometry geometry_;
  std::vector<Matter> matter_;
  std::vector<std::vector<std::uint8_t>> phy_;
  std::shared_ptr<const Scene> scene_;
  std::vector<std::shared_ptr<const Bodies>> brush_models_;
  std::string reason_;
  std::atomic<State> state_{State::reading};
  std::jthread thread_;
};

}  // namespace nl::audio
