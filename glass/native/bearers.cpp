#include "grains.h"
#include <algorithm>
#include <cmath>

namespace nl::glass {
// Part of Grains (grains.h): what lies on a table, a crate, a car, a lift (ADR 0579). Such a thing is a set of convex parts that Lua tells of, with a number
// that stays with it. What came to rest on it is kept in its own frame and drawn as one mesh there: it goes where the thing goes and costs nothing
// more than telling its place. It slides off what tilts or starts too hard, and falls when the thing is gone.
namespace {
constexpr float kPack=1.45f;       // as in grains.cpp: the room a die takes in a heap, times its own volume
constexpr float kSteep=.87f;       // of what was up: beyond thirty degrees nothing stays
constexpr float kHard=1500;        // units a second a second from which on what lies there stays behind, a few at first
V3 unit(V3 v) { const float l=v.length();return l>1e-6f?v*(1/l):V3{0,0,1}; }
std::int64_t down(float v) { return static_cast<std::int64_t>(std::floor(v)); }
}
std::uint64_t Grains::Bearer::cell(V3 local) const { // one unit of its top, eight of its height
  return (static_cast<std::uint64_t>(down(local.dot(east))&0xfffff)<<40)|(static_cast<std::uint64_t>(down(local.dot(north))&0xfffff)<<20)|static_cast<std::uint64_t>(down(local.dot(up)/8+.06f)&0xfffff);
}
// The highest thing whose upper side lies under a point and over `to`.
bool Grains::under(Surroundings& around,std::span<const Solid> solids,V3 from,float to,Top& top) {
  std::uint32_t last=0;
  for(const auto& s:solids) {
    if(s.looks && s.thing) { // by what one sees of it, once for all its parts; one on its way up is met a little higher
      if(s.thing==last || from.x<s.lo.x-2 || from.x>s.hi.x+2 || from.y<s.lo.y-2 || from.y>s.hi.y+2 || s.lo.z-2>from.z || s.hi.z+2<to || s.hi.z+2<=top.z)continue;
      last=s.thing;const float over=s.velocity.z>1?2.0f:0.0f;
      if(Floor f;around.seen(s,from+V3{0,0,over},from.z+over-to,f) && f.z>top.z)top={f.z,f.normal,&s};
      continue;
    }
    if(!s.thing || from.x<s.lo.x || from.x>s.hi.x || from.y<s.lo.y || from.y>s.hi.y || s.lo.z>from.z || s.hi.z<to || s.hi.z<=top.z)continue;
    const Turn back=s.turn.conjugated();const V3 at=back(from-s.position),way=back({0,0,-1});
    float in=-1e9f,out=1e9f;V3 normal;bool beside=false;
    for(const auto& p:s.planes) {
      const float over=p.normal.dot(at)-p.distance,falls=p.normal.dot(way);
      if(std::abs(falls)<1e-5f) { if(over>0) { beside=true;break; }continue; }
      const float t=-over/falls;if(falls<0) { if(t>in) { in=t;normal=p.normal; } } else out=std::min(out,t);
    }
    if(beside || in>out || in<-2.5f)continue; // (deeper inside it is no floor any more)
    const float z=from.z-in;if(z<=top.z || z<to)continue;
    top={z,s.turn(normal),&s};
  }
  return top.on!=nullptr;
}
float Grains::height_on(const Solid& s,V3 at) const {
  const auto it=bearers_.find(s.thing);if(it==bearers_.end())return 0;
  const auto& b=it->second;const auto h=b.heap.find(b.cell(s.turn.conjugated()(at-s.position)));return h==b.heap.end()?0:h->second;
}
void Grains::lie_on(Awake& g,const Solid& s,float floor,float heap) {
  auto [it,fresh]=bearers_.try_emplace(s.thing);auto& b=it->second;const Turn back=s.turn.conjugated();
  if(fresh || b.rest.empty()) {
    b.up=back({0,0,1});b.east=unit(b.up.cross(std::abs(b.up.x)<.8f?V3{1,0,0}:V3{0,1,0}));b.north=b.up.cross(b.east);
    b.position=s.position;b.turn=s.turn;b.frame=s.frame;b.looks=s.looks;b.velocity=s.velocity;b.spin=s.spin;b.heap.clear();b.drops=false;b.moved=true;
  }
  const V3 place=back(V3{g.p.x,g.p.y,floor}-s.position);
  Rest r;r.p=back(V3{g.p.x,g.p.y,floor+heap+g.high}-s.position);r.q=(back*g.q).unit();r.floor=place.dot(b.up);
  r.size=g.size;r.longer=g.longer;r.seed=g.seed;r.shape=g.shape;r.look=g.look;r.born=clock_;
  b.heap[b.cell(place)]+=2*g.size*2*g.size*g.high*2*kPack;
  b.rest.push_back(r);++lying_;b.stacked=b.stacked && b.reach>0 && (r.p-b.centre).length()<b.reach;changed_=true;
}
Grains::Awake* Grains::wake(Bearer& b,std::size_t index,V3 velocity) {
  if(awake_.size()>=kMostAwake)return nullptr;
  const Rest r=b.rest[index];
  if(index<b.baked) { b.lost=true;--b.baked;std::swap(b.rest[index],b.rest[b.baked]);index=b.baked; }
  b.rest[index]=b.rest.back();b.rest.pop_back();--lying_;b.stacked=false;changed_=true;
  Awake g;g.p=b.position+b.turn(r.p);g.v=velocity;g.size=r.size;g.longer=r.longer;g.seed=r.seed;g.shape=r.shape;g.look=r.look;g.fresh=false;
  g.q=(b.turn*r.q).unit();g.seen=g.p;g.seen_q=g.q;g.high=tall(r)*.5f;
  awake_.push_back(g);return &awake_.back();
}
// Before a step: where the things are now, and what they shake off.
void Grains::carry(float dt,std::span<const Solid> solids) {
  for(auto it=bearers_.begin();it!=bearers_.end();) {
    auto& [thing,b]=*it;
    const auto s=std::find_if(solids.begin(),solids.end(),[thing=thing](const Solid& q) { return q.thing==thing; });
    float hard=0;V3 left;
    if(s!=solids.end()) {
      if(s->frame!=b.frame)rebase(b,*s);
      if(s->looks!=b.looks)b.looks=s->looks,b.drops=true; // now one knows better where its surface is
      if((s->position-b.position).length()>.004f || std::abs(s->turn.x*b.turn.x+s->turn.y*b.turn.y+s->turn.z*b.turn.z+s->turn.w*b.turn.w)<.9999995f || (s->velocity-b.velocity).length()>.01f)b.moved=changed_=true;
      const V3 before=b.velocity;hard=(s->velocity-before).length()/dt;
      b.position=s->position;b.turn=s->turn;b.velocity=s->velocity;b.spin=s->spin;
      left=before*.6f; // what a jerk leaves behind has the speed of before
      if(b.turn(b.up).z<kSteep)b.drops=true;
    }
    const float share=hard>kHard?std::min(1.0f,(hard-kHard)/9000+.04f):0;
    if((b.drops || share>0) && !b.rest.empty()) {
      unsigned n=0;
      for(std::size_t i=b.rest.size();i-->0;) {
        if(!b.drops && random()>share)continue;
        const V3 arm=b.turn(b.rest[i].p);const V3 with=b.drops?b.velocity+b.spin.cross(arm):left;
        auto* g=wake(b,i,with+anywhere()*7);if(!g)break;
        g->w=anywhere()*5;if(++n>=1200)break;
      }
      if(n>=8)tell(b.middle(),static_cast<float>(n));
    }
    if(b.rest.empty() && !b.lost) { if(b.shown)unloaded_.push_back(thing),changed_=true;it=bearers_.erase(it); } else ++it;
  }
}
// It is told in another frame than before, where it stands: a box of the engine's gave way to its own shape. What lies there stays where it is.
void Grains::rebase(Bearer& b,const Solid& s) {
  const Turn back=s.turn.conjugated();const float rise=(b.position-s.position).dot(b.turn(b.up));
  for(auto& r:b.rest) { r.p=back(b.position+b.turn(r.p)-s.position);r.q=(back*b.turn*r.q).unit();r.floor+=rise; }
  b.up=back(b.turn(b.up));b.east=back(b.turn(b.east));b.north=back(b.turn(b.north));
  b.position=s.position;b.turn=s.turn;b.frame=s.frame;b.lost=b.moved=changed_=true;b.stacked=false;
}
void Grains::lost(std::uint32_t thing) {
  const auto it=bearers_.find(thing);if(it==bearers_.end())return;
  it->second.drops=true;it->second.velocity=it->second.spin=V3{};changed_=true;
}
unsigned Grains::carried() const { std::size_t n=0;for(const auto& [k,b]:bearers_)n+=b.rest.size();return static_cast<unsigned>(n); }
std::vector<V3> Grains::places(bool moving) const {
  std::vector<V3> out;if(moving) { for(const auto& g:awake_)out.push_back(g.p);return out; }
  for(const auto& [k,p]:plots_)for(const auto& q:p.parts)for(const auto& r:q.rest)out.push_back(r.p);
  for(const auto& [k,b]:bearers_)for(const auto& r:b.rest)out.push_back(b.position+b.turn(r.p));
  return out;
}
// What was taken out from under others lets them down; and how far they reach.
void Grains::settle(Bearer& b) {
  if(b.stacked || b.rest.empty())return;
  b.stacked=true;b.heap.clear();
  std::vector<Rest*> order;order.reserve(b.rest.size());for(auto& r:b.rest)order.push_back(&r);
  std::sort(order.begin(),order.end(),[&](const Rest* p,const Rest* q) { const float s=p->p.dot(b.up),t=q->p.dot(b.up);return s!=t?s<t:p->seed<q->seed; });
  V3 lo{1e9f,1e9f,1e9f},hi=lo*-1;
  for(auto* r:order) {
    const float t=tall(*r),at=r->p.dot(b.up);auto& h=b.heap[b.cell(r->p+b.up*(r->floor-at))];
    const float lower=r->floor+h+t*.5f-at;if(lower<-.02f) { r->p=r->p+b.up*lower;b.lost=true;changed_=true; }
    h+=2*r->size*2*r->size*t*kPack;
    lo={std::min(lo.x,r->p.x),std::min(lo.y,r->p.y),std::min(lo.z,r->p.z)};hi={std::max(hi.x,r->p.x),std::max(hi.y,r->p.y),std::max(hi.z,r->p.z)};
  }
  b.centre=(lo+hi)*.5f;b.reach=(hi-lo).length()*.5f+1;
}
void Grains::draw_loads(std::vector<Load>& loads,GrainMesh& moving) {
  loads.clear();
  for(const auto k:unloaded_)if(!bearers_.contains(k))loads.push_back({k,true,false,true,{},{}});
  unloaded_.clear();
  for(auto& [thing,b]:bearers_) {
    const bool upright=b.up.z>.95f;const bool more=b.baked<b.rest.size();Load out;out.thing=thing;
    const float many=static_cast<float>(b.rest.size()); // a lorry full of them is made anew less often: the few that are waiting are seen all the same
    if((b.lost && clock_-b.built>.022f+many*2e-5f) || (more && (clock_-b.built>.15f+many*5e-5f || awake_.empty()))) {
      for(const auto& r:b.rest)draw_grain(out.mesh,r.shape,r.p,r.q,r.size,r.longer,r.look,r.seed,nullptr,nullptr,upright);
      out.changed=true;out.lost=b.lost;b.baked=b.rest.size();b.built=clock_;b.lost=false;
    } else if(b.lost || more)changed_=true;
    for(std::size_t i=b.baked;i<b.rest.size();++i) {
      const auto& r=b.rest[i];draw_grain(moving,r.shape,b.position+b.turn(r.p),(b.turn*r.q).unit(),r.size,r.longer,r.look,r.seed,nullptr,nullptr,upright);
    }
    if(!out.changed && !(b.moved && b.shown))continue;
    // It is drawn where it was told to be a picture ago: on its way up they would sink into it.
    const float lead=std::clamp(b.velocity.z*frame_,0.0f,4.0f);
    const V3 x=b.turn({1,0,0}),y=b.turn({0,1,0}),z=b.turn({0,0,1});out.place={x.x,y.x,z.x,b.position.x,x.y,y.y,z.y,b.position.y,x.z,y.z,z.z,b.position.z+lead};
    b.moved=false;
    if(out.changed) { out.gone=out.mesh.empty();b.shown=!out.gone; }
    loads.push_back(std::move(out));
  }
}
}
