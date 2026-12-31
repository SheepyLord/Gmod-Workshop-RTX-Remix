#include "blood_flow.h"

#include <algorithm>
#include <chrono>

namespace nl::fluid::blood {
namespace {
constexpr std::size_t kMostOrders = 1024;  // between two pictures; the game asks for far fewer
}

Flow::Flow() : blood_(std::make_unique<Blood>()) {
  orders_.reserve(256);
  taken_.reserve(256);
  report_.landings.reserve(kMostLandings);
  report_.asks.reserve(256);
}

Flow::~Flow() {
  {
    std::unique_lock lock(mutex_);
    done_.wait(lock, [&] { return !running_; });
    quits_ = true;
  }
  wake_.notify_one();
  if (thread_.joinable()) thread_.join();
}

void Flow::wait() {
  std::unique_lock lock(mutex_);
  done_.wait(lock, [&] { return !running_; });
}

void Flow::work() {
  std::unique_lock lock(mutex_);
  for (;;) {
    wake_.wait(lock, [&] { return running_ || quits_; });
    if (quits_) return;
    lock.unlock();
    picture();
    lock.lock();
    running_ = false;
    done_.notify_one();
  }
}

bool Flow::give(const Order& o) {
  if (orders_.size() >= kMostOrders) return false;
  orders_.push_back(o);
  return true;
}

// ---- The game's thread ----

bool Flow::open(const char*& why) {
  wait();
  return view_.open(why);
}
bool Flow::colour(unsigned number, Vec thin) {
  // A colour slider can report many values before the next picture. Only the latest value will be drawn.
  for (auto& queued : orders_) {
    if (queued.kind == Order::Colour && queued.i == number) {
      queued.at = thin;
      return true;
    }
  }
  Order o;
  o.kind = Order::Colour, o.i = number, o.at = thin;
  return give(o);
}
void Flow::style(float rough, float deep, float through) {
  Order o;
  o.kind = Order::Style, o.at = {rough, deep, through};
  give(o);
}

unsigned Flow::hit(const Hit& what) {
  const unsigned drops = Blood::room(drops_ + coming_, what.drops);
  Order o;
  // More room can open before the worker consumes this hit. It may reduce the
  // submitted count again, but cannot exceed what Lua charged to its budget.
  o.kind = Order::Throw, o.hit = what, o.hit.drops = drops;
  if (!drops || !what.at.valid() || !what.way.valid(2) || !give(o)) return 0;
  coming_ += drops;
  return drops;
}
bool Flow::fling(Vec at, Vec velocity, float radius, std::uint8_t colour) {
  Order o;
  o.kind = Order::Fling, o.at = at, o.normal = velocity, o.a = radius, o.i = colour;
  if (drops_ + coming_ >= kMostDrops || !at.valid() || !velocity.valid(1e5f) || !(radius >= .01f && radius <= 2) || !give(o)) return false;
  ++coming_;
  return true;
}
bool Flow::stream(std::uint32_t id, const Stream& says) {
  Order o;
  o.kind = Order::Run, o.thing = id, o.stream = says;
  return id && says.seconds > 0 && says.strength > 0 && says.at.valid() && give(o);
}
void Flow::end(std::uint32_t id) {
  Order o;
  o.kind = Order::End, o.thing = id;
  give(o);
}
void Flow::let_go(std::uint32_t thing, Vec velocity) {
  Order o;
  o.kind = Order::LetGo, o.thing = thing, o.at = velocity;
  give(o);
}

const Flow::Report& Flow::report() {
  wait();
  drops_ = report_.drops;
  report_.busy = report_.busy || !orders_.empty() || pending_retirement_ != 0;
  return report_;
}
void Flow::answer(unsigned i, float share, Vec normal) {
  Order o;
  o.kind = Order::Answer, o.i = i, o.a = share, o.normal = normal;
  give(o);
}
void Flow::landed(unsigned i, Vec at, Vec normal, std::uint32_t thing, bool stays) {
  Order o;
  o.kind = Order::Landed, o.i = i, o.at = at, o.normal = normal, o.thing = thing, o.stays = stays;
  give(o);
}
void Flow::missed(unsigned i) {
  Order o;
  o.kind = Order::Missed, o.i = i;
  give(o);
}

void Flow::go(float seconds, const Look& look, unsigned asks) {
  wait();
  taken_.swap(orders_);
  orders_.clear();
  retiring_ = pending_retirement_;
  pending_retirement_ = 0;
  drops_ = report_.drops + coming_, coming_ = 0;
  seconds_ = seconds, look_ = look, most_ = asks;
  if (!thread_.joinable()) thread_ = std::thread([this] { work(); });
  {
    std::lock_guard lock(mutex_);
    running_ = true;
  }
  wake_.notify_one();
}

void Flow::retire(std::uint32_t mask) { pending_retirement_ |= mask; }
void Flow::clear() {
  wait();
  orders_.erase(std::remove_if(orders_.begin(), orders_.end(), [](const Order& o) { return o.kind != Order::Colour && o.kind != Order::Style; }), orders_.end());
  drops_ = coming_ = 0;
  retiring_ = pending_retirement_ = 0;
  blood_->clear();
  blood_->baked();
  view_.hide();
  moving_.clear();
  lying_.clear();
  report_.landings.clear();
  report_.asks.clear();
  report_.busy = false;
  report_.rests = 1e9f;
  report_.drops = report_.triangles = report_.lying = 0;
  report_.colours = 0;
}
Stats Flow::stats() {
  wait();
  return blood_->stats();
}
View::Stats Flow::view_stats() {
  wait();
  return view_.stats();
}

// ---- Its own ----

void Flow::obey(const Order& o, std::uint32_t& repaint) {
  auto& b = *blood_;
  switch (o.kind) {
    case Order::Throw: b.hit(o.hit); break;
    case Order::Fling: b.fling(o.at, o.normal, o.a, static_cast<std::uint8_t>(o.i)); break;
    case Order::Run: b.stream(o.thing, o.stream); break;
    case Order::End: b.end(o.thing); break;
    case Order::LetGo: b.let_go(o.thing, o.at); break;
    case Order::Answer: b.answer(o.i, o.a, o.normal); break;
    case Order::Landed: b.landed(o.i, o.at, o.normal, o.thing, o.stays); break;
    case Order::Missed: b.missed(o.i); break;
    case Order::Colour:
      if (view_.colour(o.i, o.at)) repaint |= colour_bit(o.i);
      break;
    case Order::Style:
      view_.style(o.at.x, o.at.y, o.at.z);
      repaint = ~std::uint32_t{0};
      break;
  }
}

void Flow::picture() {
  const auto start = std::chrono::steady_clock::now();
  auto& b = *blood_;
  // Nobody asked for a picture while nothing moved: that time passes for what lies, before anything new happens.
  if (!b.busy() && seconds_ > .1f) {
    b.step(seconds_ - 1.0f / 60);
    seconds_ = 1.0f / 60;
  }
  std::uint32_t repaint = 0;
  for (const auto& o : taken_) obey(o, repaint);
  taken_.clear();
  if (retiring_) b.retire(retiring_);
  b.step(seconds_);
  surface_.draw(b, look_, moving_);
  view_.moving(moving_);
  // The still mesh can outlive a replaced pool until the next bake. Keep its slots leased, and
  // rebind its materials after a palette edit even if no geometry changed while the worker slept.
  const bool bake = b.may_bake();
  if (bake) surface_.still(b, look_, lying_);
  std::uint32_t visible = 0;
  for (unsigned i = 0; i < lying_.part_count; ++i) visible |= colour_bit(lying_.parts[i].colour);
  if (bake || (visible & repaint)) view_.lying(lying_);
  b.plan(most_);
  auto& r = report_;
  r.landings.clear();
  for (unsigned i = 0; i < b.landings(); ++i) r.landings.push_back(b.landing(i));
  r.asks.clear();
  for (unsigned i = 0; i < b.asks(); ++i) r.asks.push_back(b.ask(i));
  r.busy = b.busy();
  r.rests = b.rests();
  r.drops = b.count();
  r.triangles = moving_.triangles();
  r.lying = lying_.triangles();
  r.colours = b.colours() | visible;
  r.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
}

}  // namespace nl::fluid::blood
