#pragma once
// Liquid blood beside the game: one picture after the other on a thread of its own. The game's thread only says what happened, and takes back what the picture
// before wants to know. Whatever it says is taken over at the beginning of the next picture, in the same order.
//
// In each of the game's pictures: report() (waits for the picture before, which is long done), answers, go(). All calls come from one thread.
#include "blood_mesh.h"
#include "blood_view.h"

#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <thread>
#include <vector>

namespace nl::fluid::blood {

class Flow {
 public:
  struct Report {
    bool busy = false;       // another picture is wanted
    float rests = 1e9f;      // else: in how many seconds something will stir
    unsigned drops = 0, triangles = 0, lying = 0;
    std::uint32_t colours = 0;  // live slots as of the last completed picture, not including unsent orders
    std::vector<Landing> landings;
    std::vector<Ask> asks;
    double ms = 0;           // of the last picture, beside the game
  };

  Flow();
  ~Flow();
  Flow(const Flow&) = delete;
  Flow& operator=(const Flow&) = delete;

  bool open(const char*& why);
  bool colour(unsigned number, Vec thin);
  void style(float rough, float deep, float through);

  unsigned hit(const Hit& what);  // maximum admitted for this throw, zero if there is no room
  bool fling(Vec at, Vec velocity, float radius, std::uint8_t colour);
  bool stream(std::uint32_t id, const Stream& says);
  void end(std::uint32_t id);
  void let_go(std::uint32_t thing, Vec velocity);

  const Report& report();
  void answer(unsigned i, float share, Vec normal);
  void landed(unsigned i, Vec at, Vec normal, std::uint32_t thing, bool stays);
  void missed(unsigned i);
  void go(float seconds, const Look& look, unsigned asks);

  // At once, and nothing of it is left in the picture.
  void clear();
  void retire(std::uint32_t mask);  // order for the next picture, even when the ordinary queue is full
  Stats stats();
  View::Stats view_stats();

 private:
  struct Order {
    enum Kind : std::uint8_t { Throw, Fling, Run, End, LetGo, Answer, Landed, Missed, Colour, Style };
    Kind kind = Throw;
    bool stays = false;
    unsigned i = 0;
    std::uint32_t thing = 0;
    float a = 0;
    Vec at, normal;
    Hit hit;
    Stream stream;
  };
  void wait();
  void work();
  void picture();
  void obey(const Order& o, std::uint32_t& repaint);
  bool give(const Order& o);

  std::unique_ptr<Blood> blood_;
  Surface surface_;
  View view_;
  Mesh moving_, lying_;
  Report report_;
  std::vector<Order> orders_, taken_;
  // How many drops there are, for the game's thread, which asks at any time: the thread writes report_ meanwhile. Those of the picture before, those handed
  // over since, and the admitted hits and single drops that wait among the orders.
  unsigned drops_ = 0, coming_ = 0;
  std::uint32_t pending_retirement_ = 0, retiring_ = 0;
  float seconds_ = 0;
  Look look_;
  unsigned most_ = 0;

  std::mutex mutex_;
  std::condition_variable wake_, done_;
  bool running_ = false, quits_ = false;
  std::thread thread_;
};

}  // namespace nl::fluid::blood
