#include "grains.h"

namespace nl::glass {
namespace {
constexpr float kLevel=4,kBand=48;  // units between two places where the floor is asked for; a third of how far down it is looked for
constexpr float kStorey=16;         // height of a storey of squares: heaps on two floors farther apart know nothing of one another
constexpr float kPack=1.45f;        // the room a die takes in a heap, times its own volume
constexpr unsigned kAsk=2000;       // rays for the floor in one step, and as many for the walls
constexpr float kRestAt=11;         // units a second below which a grain on the floor lies down
constexpr float kClear=.5f;                 // of the dice are clear glass, the others white, green and grey breaks
constexpr unsigned kQuarters=8,kBoxes=640; // still meshes and boxes made in one picture
constexpr std::size_t kStrewn=60;          // a square with fewer has no mesh of its own
int down(float v,float by) { return static_cast<int>(std::floor(v/by)); }
float clamp(float v,float lo,float hi) { return std::max(lo,std::min(hi,v)); }
// Chance that belongs to a grain for good: its shape does not change when it is drawn again.
float own(std::uint32_t seed,unsigned which) {
  std::uint32_t h=seed*2654435761u+which*40503u;h^=h>>15;h*=2246822519u;h^=h>>13;
  return static_cast<float>(h>>8)*(1.0f/16777216);
}
V3 normalized(V3 v) { const float l=v.length();return l>1e-6f?v*(1/l):V3{0,0,1}; }
}

float Grains::tall(GrainShape shape,float size,std::uint32_t seed) {
  return shape==GrainShape::Die?size*(1.5f+own(seed,3)*.7f):size*.8f;
}
float Grains::tall(const Rest& r) { return tall(r.shape,r.size,r.seed); }

// ------------------------------------------------------------------------------------------------ drawing
// A die is a little box, none of its corners square: the lower four, the upper four, and six sides. One that lies has a flat
// top and a round of sides that share their corners, twelve for twenty-four: what a frame costs is the way of its corners. A flake
// is a splinter of four, folded a little, whose normals lean apart: whichever way it lies it glints.
void draw_grain(GrainMesh& mesh,GrainShape shape,V3 p,Turn q,float size,float longer,std::uint8_t look,std::uint32_t seed,
  const V3* before,const Turn* before_q,bool resting) {
  const float left=look*.25f-.19f,right=look*.25f-.06f;
  const V3 was=before?*before:p;const Turn was_q=before_q?*before_q:q;
  auto put=[&](V3 local,V3 normal,float u,float v) {
    const V3 at=p+q(local),old=was+was_q(local);
    GrainVertex o;
    o.position[0]=at.x;o.position[1]=at.y;o.position[2]=at.z;
    o.normal[0]=normal.x;o.normal[1]=normal.y;o.normal[2]=normal.z;
    o.texcoord[0]=u;o.texcoord[1]=v;
    o.previous[0]=old.x;o.previous[1]=old.y;o.previous[2]=old.z;
    mesh.vertices.push_back(o);
  };
  const bool glass=own(seed,69)<(shape==GrainShape::Die?kClear:look==3?1:.45f);
  auto& indices=!glass?mesh.indices:shape==GrainShape::Die?mesh.clear_ones:mesh.thin_ones;
  // The path tracer takes a side for a front where its corners run clockwise, as the game's own meshes have them.
  auto quad=[&](std::uint32_t first) { for(auto i:{0u,2u,1u,0u,3u,2u})indices.push_back(first+i); };
  // Each side of a die has a look of its own (tools/glass/textures.py, crumb): into one of them one sees the dark clear depth, another is a
  // white break. In a hundred: clear, deep green, grey, white; light green, dark green, a mirror, pale.
  struct Look { float left,right,v; };
  auto side=[&](unsigned i) {
    static constexpr unsigned upto[8]={14,24,38,66,76,82,88,100};
    const float d=own(seed,70+i)*100;unsigned k=0;while(k<7 && d>=static_cast<float>(upto[k]))++k;
    return Look{(k%4+1)*.25f-.19f,(k%4+1)*.25f-.06f,k<4?.125f:.875f};
  };
  if(shape==GrainShape::Die) {
    static constexpr float corners[4][2]={{-1,-1},{1,-1},{1,1},{-1,1}};
    std::array<V3,8> c;const float h=size*(1.5f+own(seed,3)*.7f)*.5f;
    for(unsigned i=0;i<4;++i) {
      const float e=corners[i][0]*(.66f+own(seed,6+i)*.52f)*size,w=corners[i][1]*(.66f+own(seed,13+i)*.52f)*size;
      c[i]={e,w,-h};c[i+4]={e*(.66f+own(seed,27+i)*.42f),w*(.66f+own(seed,34+i)*.42f),h+(own(seed,20+i)-.5f)*.36f*size};
    }
    static constexpr unsigned sides[6][4]={{4,5,6,7},{0,1,5,4},{1,2,6,5},{2,3,7,6},{3,0,4,7},{3,2,1,0}};
    if(resting && !glass && q({0,0,1}).z>.7f) { // clear glass is a closed body, whatever lies under it
      const auto first=static_cast<std::uint32_t>(mesh.vertices.size());const V3 up=q({0,0,1});
      const Look top=side(0),round=side(1);
      for(unsigned i=0;i<4;++i)put(c[i+4],up,i==1 || i==2?top.right:top.left,top.v+(i>1?.06f:-.06f));
      for(unsigned i=0;i<8;++i)put(c[i],q(normalized({c[i%4].x,c[i%4].y,0})),i%4==1 || i%4==2?round.right:round.left,round.v+(i>3?.06f:-.06f));
      quad(first);
      for(std::uint32_t i=0;i<4;++i) { const std::uint32_t a=first+4+i,b=first+4+(i+1)%4;for(auto k:{a,b+4,b,a,a+4,b+4})indices.push_back(k); }
      return;
    }
    for(unsigned s=0;s<6;++s) {
      const auto& k=sides[s];const V3 n=q(normalized((c[k[2]]-c[k[0]]).cross(c[k[3]]-c[k[1]])));
      if(resting && !glass && n.z<-.7f)continue; // nobody sees what it lies on
      const auto first=static_cast<std::uint32_t>(mesh.vertices.size());
      const Look l=side(s);
      put(c[k[0]],n,l.left,l.v-.06f);put(c[k[1]],n,l.right,l.v-.06f);put(c[k[2]],n,l.right,l.v+.06f);put(c[k[3]],n,l.left,l.v+.06f);quad(first);
    }
    return;
  }
  const float l=size*1.4f*longer,w=size*.85f/std::sqrt(longer),lean=look<3?.41f:0,one=look<3?.912f:1,h=size*.4f/one;
  const V3 x=q({1,0,0}),y=q({0,1,0}),n=q({0,0,1})*one;
  const auto first=static_cast<std::uint32_t>(mesh.vertices.size());
  put({l,0,0},n+x*lean,left,.3f);put({0,w,0},n+y*lean,left,.7f);put({-l*.7f,0,h},n-x*lean,right,.7f);put({0,-w,0},n-y*lean,right,.3f);
  quad(first);
}

// ------------------------------------------------------------------------------------------------ where they lie
std::uint64_t Grains::key(int x,int y,int z) {
  return (static_cast<std::uint64_t>(static_cast<std::uint32_t>(x)&0x3ffff)<<32)|(static_cast<std::uint64_t>(static_cast<std::uint32_t>(y)&0x3ffff)<<14)|
    (static_cast<std::uint32_t>(z)&0x3fff);
}
Grains::Plot& Grains::plot(int x,int y,int z) {
  auto& p=plots_[key(x,y,z)];p.x=x;p.y=y;p.z=z;return p;
}
const Grains::Plot* Grains::find(float x,float y,float z) const {
  const auto it=plots_.find(key(down(x,kSquare),down(y,kSquare),down(z,kStorey)));return it==plots_.end()?nullptr:&it->second;
}
Grains::Plot* Grains::find(float x,float y,float z) { return const_cast<Plot*>(static_cast<const Grains*>(this)->find(x,y,z)); }
namespace { unsigned cell(float x,float y) {
  const int i=down(x,1)-down(x,kSquare)*kSquare,j=down(y,1)-down(y,kSquare)*kSquare;return static_cast<unsigned>(j*kSquare+i);
} }
float Grains::height(float x,float y,float z) const {
  const auto* p=find(x,y,z);return p?p->heap[cell(x,y)]:0;
}
bool Grains::near(V3 lo,V3 hi) const {
  if(!lying_ && awake_.empty())return false;
  if(static_cast<double>(hi.x-lo.x)*(hi.y-lo.y)>static_cast<double>(kSquare)*kSquare*256)return true;
  for(const auto& [k,b]:bearers_)if(!b.rest.empty()) {
    const V3 m=b.middle();if(m.x+b.reach>=lo.x && m.x-b.reach<=hi.x && m.y+b.reach>=lo.y && m.y-b.reach<=hi.y && m.z+b.reach>=lo.z && m.z-b.reach<=hi.z)return true;
  }
  for(int x=down(lo.x,kSquare);x<=down(hi.x,kSquare);++x)for(int y=down(lo.y,kSquare);y<=down(hi.y,kSquare);++y)
    for(int z=down(lo.z,kStorey);z<=down(hi.z,kStorey);++z)
      if(const auto it=plots_.find(key(x,y,z));it!=plots_.end() && !it->second.empty() && it->second.lo<=hi.z && it->second.hi>=lo.z)return true;
  return false;
}
std::pair<V3,V3> Grains::bounds() const {
  V3 lo{1e9f,1e9f,1e9f},hi{-1e9f,-1e9f,-1e9f};
  auto take=[&](V3 a,V3 b) {
    lo={std::min(lo.x,a.x),std::min(lo.y,a.y),std::min(lo.z,a.z)};hi={std::max(hi.x,b.x),std::max(hi.y,b.y),std::max(hi.z,b.z)};
  };
  for(const auto& [k,p]:plots_)if(!p.empty())
    take({static_cast<float>(p.x*kSquare),static_cast<float>(p.y*kSquare),p.lo},{static_cast<float>((p.x+1)*kSquare),static_cast<float>((p.y+1)*kSquare),p.hi});
  for(const auto& [k,b]:bearers_)for(const auto& r:b.rest) { const V3 p=b.position+b.turn(r.p);take(p,p); }
  for(const auto& g:awake_)take(g.p,g.p);
  return {lo,hi};
}
// The floor under a place, asked for once on every four units and kept: a plane, for as long as nothing of the world lies between.
Grains::Level Grains::level(float x,float y,float z,Surroundings& around) {
  const int i=down(x,kLevel),j=down(y,kLevel);
  auto& known=levels_[key(i,j,0)];
  const float cx=(i+.5f)*kLevel,cy=(j+.5f)*kLevel;
  auto at=[&](const Level& l) {
    Level out=l;if(l.there && l.normal.z>.2f)out.floor=l.floor-(l.normal.x*(x-cx)+l.normal.y*(y-cy))/l.normal.z;return out;
  };
  Level* oldest=&known[0];
  for(auto& l:known) {
    if(l.top!=0 && z<=l.top && z>=(l.there?l.floor-3:l.floor+kBand))return at(l); // (where none was found within reach it is asked again further down)
    if(l.asked<oldest->asked)oldest=&l;
  }
  if(asked_>=kAsk) { Level none;none.top=z;none.floor=z-1e4f;return none; } // in the air for one more step
  ++asked_;
  Floor f;const float from=z+1;Level l;
  l.there=around.floor({cx,cy,from},kBand*3,f);
  if(!l.there || f.inside) { l.uneven=f.inside;f={};l.there=around.floor({x,y,from},kBand*3,f);l.inside=l.there && f.inside; } // the middle of the place may be over an edge, or in a wall
  l.floor=l.there?f.z:z-kBand*3;l.normal=f.normal;l.top=from;l.asked=clock_+1e-3f;
  // A stair, a kerb, a hole: where one of its corners lies on another floor everybody asks for the floor under themselves; and so where its middle met the side of a step.
  l.uneven=l.uneven || (l.there && l.normal.z<=.2f);
  if(l.there && !l.uneven && l.normal.z>.2f)for(const float side:{-1.8f,1.8f})for(const float along:{-1.8f,1.8f}) {
    ++asked_;Floor c;const float flat=l.floor-(l.normal.x*side+l.normal.y*along)/l.normal.z;
    if(!around.floor({cx+side,cy+along,from},kBand*3,c) || c.inside || std::abs(c.z-flat)>.8f) { l.uneven=true;break; }
  }
  if(l.there && !l.inside && !l.uneven)for(auto& k:known)if(k.top!=0 && k.there && !k.inside && !k.uneven && std::abs(k.floor-l.floor)<.5f) { k.top=std::max(k.top,l.top);k.asked=l.asked;return at(k); }
  *oldest=l;return at(l);
}
// What is taken out from under others lets them down: those of a square whose heap has changed are stood on one another again.
void Grains::restack(Plot& p) {
  if(p.stacked)return;
  p.stacked=true;p.heap.fill(0);p.lo=1e9f;p.hi=-1e9f;
  std::vector<Rest*> order;for(auto& part:p.parts)for(auto& r:part.rest)order.push_back(&r);
  std::sort(order.begin(),order.end(),[](const Rest* a,const Rest* b) { return a->p.z!=b->p.z?a->p.z<b->p.z:a->seed<b->seed; });
  for(auto* r:order) {
    auto& h=p.heap[cell(r->p.x,r->p.y)];const float t=tall(*r);
    r->p.z=std::min(r->p.z,r->floor+h+t*.5f);
    h+=2*r->size*2*r->size*t*kPack;p.lo=std::min(p.lo,r->p.z-t);p.hi=std::max(p.hi,r->p.z+t);
  }
}
void Grains::set_most(unsigned lying) { most_=std::min(lying,kMostLying); }
void Grains::forget(Plot& p,Quarter& q,std::size_t index) {
  if(index<q.baked) { // the still mesh loses one: what is left of it stays in front
    --q.baked;std::swap(q.rest[index],q.rest[q.baked]);index=q.baked;q.lost=true;
  } else --unbaked_;
  std::swap(q.rest[index],q.rest.back());q.rest.pop_back();--lying_;p.stacked=false;p.stirred=clock_;changed_=true;
}
Grains::Awake* Grains::wake(Plot& p,Quarter& q,std::size_t index,V3 velocity) {
  if(awake_.size()>=kMostAwake)return nullptr;
  const auto r=q.rest[index];forget(p,q,index);
  Awake g;g.p=r.p;g.v=velocity;g.size=r.size;g.longer=r.longer;g.seed=r.seed;g.shape=r.shape;g.look=r.look;g.fresh=false;
  g.q=r.q;
  g.seen=g.p;g.seen_q=g.q;g.high=tall(r)*.5f;
  awake_.push_back(g);return &awake_.back();
}
void Grains::lie(Awake& g,float floor) {
  auto& p=plot(down(g.p.x,kSquare),down(g.p.y,kSquare),down(floor+.5f,kStorey));
  const unsigned at=cell(g.p.x,g.p.y);auto& q=p.parts[(at%kSquare>=kSquare/2?1:0)+(at/kSquare>=kSquare/2?2:0)];
  const float t=g.high*2;auto& h=p.heap[at];
  Rest r;r.p={g.p.x,g.p.y,floor+h+g.high};r.floor=floor;r.size=g.size;r.longer=g.longer;r.seed=g.seed;r.shape=g.shape;r.look=g.look;
  r.born=clock_;
  r.q=g.q; // as one saw it last: nobody sees it change its look
  h+=2*g.size*2*g.size*t*kPack;p.lo=std::min(p.lo,r.p.z-t);p.hi=std::max(p.hi,r.p.z+t);p.stirred=clock_;
  q.rest.push_back(r);++lying_;++unbaked_;
}

// ------------------------------------------------------------------------------------------------ what comes and goes
void Grains::add(const Grain& in) {
  if(!in.position.valid() || !in.velocity.valid(100000) || !(in.size>=.02f && in.size<=2) || !(in.longer>=1 && in.longer<=40) || in.look<1 || in.look>4)return;
  Awake g;g.p=in.position;g.v=in.velocity;g.size=in.size;g.longer=in.longer;g.shape=in.shape;g.look=in.look;
  g.seed=static_cast<std::uint32_t>(random()*4294967040.0f)|1u;g.high=tall(g.shape,g.size,g.seed)*.5f;
  g.q=Turn::about(anywhere(),random()*6.28f);g.w=anywhere()*(8+random()*22);
  g.seen=g.p;g.seen_q=g.q;g.gone=in.gone;
  if(awake_.size()<kMostAwake)awake_.push_back(g);
  else if(in.gone<=0 && laid_.size()<kMostAwake*2)laid_.push_back(g);
}
namespace {
bool inside(std::span<const V3> poly,float x,float y) {
  for(std::size_t i=0;i<poly.size();++i) {
    const auto a=poly[i],b=poly[(i+1)%poly.size()];
    if((b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x)<0)return false;
  }
  return true;
}
}
void Grains::shatter(std::span<const V3> poly,V3 position,Turn turn,V3 velocity,V3 spin,unsigned count,float apart,float swell) {
  if(poly.size()<3 || !position.valid() || !velocity.valid(100000) || !spin.valid(100000))return;
  float x0=1e9f,y0=1e9f,x1=-1e9f,y1=-1e9f,area=0;
  for(std::size_t i=0;i<poly.size();++i) {
    const auto a=poly[i],b=poly[(i+1)%poly.size()];area+=(a.x*b.y-a.y*b.x)*.5f;
    x0=std::min(x0,a.x);y0=std::min(y0,a.y);x1=std::max(x1,a.x);y1=std::max(y1,a.y);
  }
  area=std::abs(area);count=std::min(count,1024u);if(!count || area<.01f)return;
  // One for each place of a net as fine as that many ask for: the dice are where the plate was.
  const float step=std::sqrt(area/count);const float shift=random()*step;
  for(float x=x0+shift*.5f;x<x1;x+=step)for(float y=y0+shift*.3f;y<y1;y+=step) {
    const float u=x+(random()-.5f)*step*.7f,v=y+(random()-.5f)*step*.7f;
    if(!inside(poly,u,v))continue;
    const V3 arm=turn({u,v,0});
    // Most of them stay about where the plate came down, a ridge below the frame; the others run.
    Grain g;g.position=position+arm;g.velocity=velocity+spin.cross(arm)+anywhere()*(random()<.62f?apart*.3f:apart);
    const float d=random();g.size=(.14f+.13f*d*d)*swell;g.look=static_cast<std::uint8_t>(random()<.55f?1:random()<.86f?2:random()<.8f?4:3);
    const auto before=awake_.size();add(g);if(awake_.size()>before)awake_.back().q=turn;
  }
}
void Grains::shed(std::span<const V3> poly,V3 position,Turn turn,V3 velocity,V3 spin,unsigned count,float apart) {
  if(poly.size()<3 || !position.valid() || !velocity.valid(100000) || !spin.valid(100000))return;
  for(unsigned i=0,n=std::min(count,256u);i<n;++i) {
    const auto k=std::min(poly.size()-1,static_cast<std::size_t>(random()*static_cast<float>(poly.size())));
    const auto a=poly[k],b=poly[(k+1)%poly.size()];const V3 arm=turn(a+(b-a)*random());
    Grain g;g.shape=GrainShape::Flake;g.position=position+arm;
    // Some a little faster than the shard, a third all but dropped where they were.
    g.velocity=(velocity+spin.cross(arm))*(i%3?.35f+.9f*random():.05f+.25f*random())+anywhere()*apart;
    const float d=random(),l=random();g.size=.07f+d*d*d*.42f;g.longer=l<.22f?2+l*60:1+random()*.8f;
    g.look=static_cast<std::uint8_t>(random()<.45f?1:random()<.45f?2:random()<.5f?3:4);add(g);
  }
}
void Grains::clear() {
  for(auto& [k,p]:plots_) {
    if(p.shown==Shown::Whole)gone_.push_back(k*8+7);
    for(unsigned i=0;i<4;++i)if(p.parts[i].shown)gone_.push_back(k*8+i);
  }
  for(const auto& [k,b]:blocks_)gone_.push_back(k*8+6);
  for(const auto& [k,b]:bearers_)if(b.shown)unloaded_.push_back(k);
  bearers_.clear();awake_.clear();laid_.clear();plots_.clear();blocks_.clear();levels_.clear();blasts_.clear();events_.clear();lying_=unbaked_=0;changed_=!gone_.empty() || !unloaded_.empty();
}
std::vector<GrainEvent> Grains::take_events() { std::vector<GrainEvent> out;out.swap(events_);return out; }

// ------------------------------------------------------------------------------------------------ what moves among them
// Out of a body that is where the grain is: by the side that lies nearest, sooner by the one it moves towards, never through the
// floor. The grain gets at least the body's own speed on that side, and some of its drag.
bool Grains::meet(const Solid& s,V3& p,V3& v,float size,bool fresh) {
  const Turn back=s.turn.conjugated();const V3 local=back(p-s.position);
  const V3 at=s.velocity+s.spin.cross(p-s.position);const V3 way=back(at);
  float best=1e9f,depth=0;V3 out;
  for(const auto& plane:s.planes) {
    const float d=plane.distance+size*.6f-plane.normal.dot(local);
    if(d<=0)return false;
    const V3 n=s.turn(plane.normal);if(n.z<-.25f)continue;
    const float score=d-clamp(plane.normal.dot(way)*.05f,-3,4)+(n.z>.7f?1.2f:0);
    if(score<best) { best=score;depth=d;out=n; }
  }
  if(best>=1e9f) { out={0,0,1};depth=.5f; }
  p=p+out*std::min(depth+.02f,2.5f);
  const float speed=at.length(),wanted=speed>1.5f?(at.dot(out)*1.05f+4+random()*(6+speed*.12f))*give_:0,has=v.dot(out);
  if(has<wanted)v=v+out*(wanted-has);
  if(fresh) {
    v=v+(at-out*at.dot(out))*((.15f+.3f*random())*give_);
    if(speed>50)v=v+V3{(random()-.5f)*speed*.35f,(random()-.5f)*speed*.35f,random()*random()*speed*.32f}*give_;
  }
  return true;
}
void Grains::disturb(const Solid& s) {
  if(s.velocity.length()<1.5f && s.spin.length()<.06f)return;
  const float reach=.45f;unsigned moved=0;V3 middle;
  auto among=[&](Plot& p) {
    if(p.empty() || p.lo>s.hi.z+reach || p.hi<s.lo.z-reach)return;
    every(p,[&](Quarter& part,std::size_t i) {
      const V3 at=part.rest[i].p;
      if(at.x<s.lo.x-reach || at.x>s.hi.x+reach || at.y<s.lo.y-reach || at.y>s.hi.y+reach || at.z<s.lo.z-reach || at.z>s.hi.z+reach)return true;
      V3 q=at,v;if(!meet(s,q,v,part.rest[i].size,true))return true;
      auto* g=wake(p,part,i,v);if(!g)return false;
      g->p=q;g->w=anywhere()*(4+v.length()*.25f);++moved;middle=middle+at;return true;
    });
  };
  const double squares=((s.hi.x-s.lo.x)/kSquare+2.0)*((s.hi.y-s.lo.y)/kSquare+2.0)*((s.hi.z-s.lo.z)/kStorey+2.0);
  if(squares>static_cast<double>(plots_.size()))for(auto& [k,p]:plots_)among(p); // a thing larger than all the glass there is
  else
  for(int x=down(s.lo.x-reach,kSquare);x<=down(s.hi.x+reach,kSquare);++x)for(int y=down(s.lo.y-reach,kSquare);y<=down(s.hi.y+reach,kSquare);++y)
  for(int z=down(s.lo.z-reach,kStorey);z<=down(s.hi.z+reach,kStorey);++z) {
    const auto it=plots_.find(key(x,y,z));if(it!=plots_.end())among(it->second);
  }
  for(auto& [k,b]:bearers_)if(k!=s.thing && !b.rest.empty()) {
    const V3 m=b.middle();if(m.x+b.reach<s.lo.x || m.x-b.reach>s.hi.x || m.y+b.reach<s.lo.y || m.y-b.reach>s.hi.y || m.z+b.reach<s.lo.z || m.z-b.reach>s.hi.z)continue;
    for(std::size_t i=b.rest.size();i-->0;) {
      const V3 at=b.position+b.turn(b.rest[i].p);
      if(at.x<s.lo.x-reach || at.x>s.hi.x+reach || at.y<s.lo.y-reach || at.y>s.hi.y+reach || at.z<s.lo.z-reach || at.z>s.hi.z+reach)continue;
      V3 q=at,v;if(!meet(s,q,v,b.rest[i].size,true))continue;
      auto* g=wake(b,i,v);if(!g)break;
      g->p=q;g->w=anywhere()*(4+v.length()*.25f);++moved;middle=middle+at;
    }
  }
  if(moved>=3) {
    if(events_.size()<32)events_.push_back({s.foot?1u:2u,middle*(1.0f/moved),static_cast<float>(moved),s.mass,s.key});
  }
}
void Grains::strike(V3 from,V3 at,float radius,float speed) {
  if(!from.valid() || !at.valid() || !(radius>0 && radius<=64) || !(speed>=0 && speed<=4000) || !lying_ || give_<=0)return;
  speed*=give_;
  const V3 way=normalized(at-from);unsigned moved=0;
  for(int x=down(at.x-radius,kSquare);x<=down(at.x+radius,kSquare);++x)for(int y=down(at.y-radius,kSquare);y<=down(at.y+radius,kSquare);++y)
  for(int z=down(at.z-radius,kStorey);z<=down(at.z+radius,kStorey);++z) {
    const auto it=plots_.find(key(x,y,z));if(it==plots_.end())continue;
    auto& p=it->second;
    every(p,[&](Quarter& part,std::size_t i) {
      const V3 d=part.rest[i].p-at;const float far=d.length();if(far>=radius)return true;
      const float force=(1-far/radius)*(.35f+.65f*random());
      // Up and out, and a little on the way the blow had: a small fountain.
      const V3 aside=normalized({d.x+(random()-.5f)*.8f,d.y+(random()-.5f)*.8f,0});
      const V3 v=aside*(speed*.45f*force)+V3{way.x,way.y,0}*(speed*.2f*force)+V3{0,0,speed*(.35f+.65f*random())*force};
      auto* g=wake(p,part,i,v);if(!g)return false;
      g->w=anywhere()*(10+speed*.1f);++moved;return true;
    });
  }
  for(auto& [k,b]:bearers_)if((b.middle()-at).length()<b.reach+radius)for(std::size_t i=b.rest.size();i-->0;) {
    const V3 d=b.position+b.turn(b.rest[i].p)-at;const float far=d.length();if(far>=radius)continue;
    const float force=(1-far/radius)*(.35f+.65f*random());const V3 aside=normalized({d.x+(random()-.5f)*.8f,d.y+(random()-.5f)*.8f,0});
    auto* g=wake(b,i,b.velocity+aside*(speed*.45f*force)+V3{way.x,way.y,0}*(speed*.2f*force)+V3{0,0,speed*(.35f+.65f*random())*force});if(!g)break;
    g->w=anywhere()*(10+speed*.1f);++moved;
  }
  if(moved>=3 && events_.size()<32)events_.push_back({3,at,static_cast<float>(moved),0,0});
}
void Grains::blast(V3 origin,float radius,float speed) {
  if(!origin.valid() || !(radius>0 && radius<=131072) || !(speed>=0 && speed<=100000))return;
  for(auto& g:awake_) {
    const V3 d=g.p-origin;const float far=d.length();
    if(far<radius)g.v=g.v+normalized(d)*(speed*(1-far/radius)),g.still=0,g.hops=0;
  }
  if(lying_ && give_>0 && blasts_.size()<8)blasts_.push_back({origin,radius,std::min(speed*give_,1800.0f),clock_,0});
}
// The wave runs out from its middle, and what there is no room for yet waits its turn: a floor is swept from the inside out.
// Answers whether it is over.
bool Grains::sweep(Wave& w) {
  w.reached=std::min(w.radius,w.reached+w.radius*.34f);unsigned moved=0;bool full=false;
  for(auto& [k,p]:plots_) {
    if(p.empty() || full)continue;
    const float cx=(p.x+.5f)*kSquare-w.origin.x,cy=(p.y+.5f)*kSquare-w.origin.y;
    if(std::sqrt(cx*cx+cy*cy)-kSquare*.75f>w.reached || p.lo-w.origin.z>w.reached || w.origin.z-p.hi>w.reached)continue;
    every(p,[&](Quarter& part,std::size_t i) {
      const V3 d=part.rest[i].p-w.origin;const float far=d.length(),force=1-far/w.radius;
      if(far>=w.reached || w.speed*force<12)return true;
      const V3 v=normalized({d.x,d.y,std::abs(d.z)*.4f+far*.16f})*(w.speed*force*(.35f+.75f*random()))+V3{0,0,w.speed*force*.22f*random()};
      auto* g=wake(p,part,i,v);if(!g) { full=true;return false; }
      g->w=anywhere()*30;++moved;return true;
    });
  }
  for(auto& [k,b]:bearers_)if(!full && (b.middle()-w.origin).length()-b.reach<=w.reached)for(std::size_t i=b.rest.size();i-->0;) {
    const V3 d=b.position+b.turn(b.rest[i].p)-w.origin;const float far=d.length(),force=1-far/w.radius;if(far>=w.reached || w.speed*force<12)continue;
    auto* g=wake(b,i,normalized({d.x,d.y,std::abs(d.z)*.4f+far*.16f})*(w.speed*force*(.35f+.75f*random()))+V3{0,0,w.speed*force*.22f*random()});if(!g) { full=true;break; }
    g->w=anywhere()*30;++moved;
  }
  if(moved>=8 && events_.size()<32)events_.push_back({3,w.origin,static_cast<float>(moved),1,0});
  return (w.reached>=w.radius && !full) || clock_-w.born>.7f;
}
void Grains::rest(float seconds) { if(seconds>0) { clock_+=seconds;age(); } }
void Grains::age() {
  if(clock_-aged_<.3f)return;
  aged_=clock_;
  // What is too much goes a few in a hundred at a time, or thousands would be gone in one picture; only far more than there may be goes at once.
  float over=lying_>most_?static_cast<float>(lying_-most_)/lying_:0;if(lying_<most_*2)over=std::min(over,.05f);const auto turn=41+static_cast<unsigned>(clock_*3);
  for(auto& [k,p]:plots_)every(p,[&](Quarter& part,std::size_t i) {
    // They go one by one over the last seconds, not all of a window's in one picture.
    const auto& r=part.rest[i];const float lived=clock_-r.born;
    if((life_>0 && lived>life_+own(r.seed,40)*4) || (lived>1 && own(r.seed,turn)<over))forget(p,part,i);
    return true;
  });
  for(auto& [k,b]:bearers_)for(std::size_t i=b.rest.size();i-->0;) {
    const auto& r=b.rest[i];const float lived=clock_-r.born;
    if((life_>0 && lived>life_+own(r.seed,40)*4) || (lived>1 && own(r.seed,turn)<over)) { b.rest[i]=b.rest.back();b.rest.pop_back();--lying_;b.lost=true;b.stacked=false;changed_=true; }
  }
}

// ------------------------------------------------------------------------------------------------ a step
void Grains::step(float dt,Surroundings& around,std::span<const Solid> solids) {
  if(!(dt>0))return;
  dt=std::min(dt,.05f);clock_+=dt;frame_=dt;asked_=looked_=0;
  carry(dt,solids);
  if(give_>0)for(const auto& s:solids)if(!s.planes.empty())disturb(s);
  for(std::size_t i=blasts_.size();i-->0;)if(sweep(blasts_[i]))blasts_.erase(blasts_.begin()+static_cast<std::ptrdiff_t>(i));
  const bool bears=std::any_of(solids.begin(),solids.end(),[](const Solid& s) { return s.thing!=0; }),looked=std::any_of(solids.begin(),solids.end(),[](const Solid& s) { return s.looks!=0; });
  // For these there was no room in the air: a whole front came down at once. They lie where they were let go, a few hundred a step.
  for(unsigned n=0;n<700 && !laid_.empty();++n) {
    auto g=laid_.back();laid_.pop_back();const V3 let=g.p;g.p=g.p+V3{(random()-.5f)*7,(random()-.5f)*7,0}+V3{g.v.x,g.v.y,0}*(.05f*random());
    auto l=level(g.p.x,g.p.y,g.p.z,around);if(l.inside) { g.p=let;l=level(g.p.x,g.p.y,g.p.z,around);l.there=l.there && !l.inside; } // (not into a wall)
    if(Top top;bears && under(around,solids,g.p,l.there?l.floor:g.p.z-400,top) && top.normal.z>.86f) { lie_on(g,*top.on,top.z,height_on(*top.on,{g.p.x,g.p.y,top.z}));continue; } // a table is in between
    if(l.there)lie(g,l.floor);
  }
  for(std::size_t i=0;i<awake_.size();) {
    auto& g=awake_[i];g.age+=dt;
    if(g.gone>0) { // powder: the air stops it, and it is gone before one can say where
      const float k=1-std::min(.9f,7*dt);g.v=g.v*k;g.v.z-=gravity_*.25f*dt;g.p=g.p+g.v*dt;
      if(g.age>=g.gone) { g=awake_.back();awake_.pop_back(); } else ++i;
      continue;
    }
    if(around.water(g.p)) { // sinks, slower than it falls, and forgets where it was going
      const float k=std::exp(-3.2f*dt);g.v=g.v*k;g.v.z-=gravity_*.35f*dt;g.w=g.w*k;
    } else { // the air: half of a die's weight at 500 units a second
      g.v=g.v*(1-std::min(.5f,gravity_*g.v.length()*dt*(1.0f/490000)));g.v.z-=gravity_*dt;
    }
    const float run=std::sqrt(g.v.x*g.v.x+g.v.y*g.v.y);
    if(run>(g.edge?1.0f:3.0f)) { // walls: the way ahead is looked at once in a while, not in every step
      const float go=run*dt;
      if(g.free<go && looked_<kAsk) {
        ++looked_;const V3 way=V3{g.v.x,g.v.y,0}*(std::max(40.0f,go*3)/run);
        const auto w=around.wall(g.p+V3{0,0,g.high+.3f},way);const float open=w.share*way.length()-g.size-.1f;
        if(w.share>=1)g.free=way.length();
        else if(open>go)g.free=open;
        else {
          const float into=g.v.x*w.normal.x+g.v.y*w.normal.y;
          if(into<0) { g.v.x-=w.normal.x*into*1.35f;g.v.y-=w.normal.y*into*1.35f; }
          g.v=g.v*.7f;g.free=0;g.w=anywhere()*20;
        }
      }
      g.free-=go;
    }
    V3 next=g.p+g.v*dt;
    // The highest thing it comes down on in this step: a floor like another, only that it may move.
    Top top;if(bears)under(around,solids,{next.x,next.y,std::max(g.p.z,next.z)+.6f},next.z-g.high-6,top);
    if(top.normal.z<=.5f)top.on=nullptr;
    // What stands there and is known by its looks is met where one sees it, on the way that is taken; its planes are where nothing is to be seen.
    if(looked)for(const auto& s:solids)if(s.looks && s.velocity.length()<1.5f && std::max(g.p.x,next.x)>s.lo.x-1 && std::min(g.p.x,next.x)<s.hi.x+1 && std::max(g.p.y,next.y)>s.lo.y-1 &&
      std::min(g.p.y,next.y)<s.hi.y+1 && std::max(g.p.z,next.z)>s.lo.z-1 && std::min(g.p.z,next.z)<s.hi.z+1) {
      const V3 way=next-g.p;const float far=way.length();if(far<1e-4f)break;
      if(const auto met=around.side(s,g.p,way*((far+g.size)/far));met.share<1 && std::abs(met.normal.z)<.6f) {
        const float into=g.v.dot(met.normal);if(into<0)g.v=g.v-met.normal*(into*1.35f);
        next.x=g.p.x;next.y=g.p.y;g.free=0;
      }
      break; // (its parts share one look; two such things in one place are rare)
    }
    for(const auto& s:solids)if(&s!=top.on && !(s.looks && (s.velocity.length()<1.5f || (top.on && top.on->thing==s.thing))) && !s.planes.empty() && next.x>s.lo.x-.5f && next.x<s.hi.x+.5f && next.y>s.lo.y-.5f && next.y<s.hi.y+.5f && next.z>s.lo.z-.5f && next.z<s.hi.z+.5f)
      if(meet(s,next,g.v,g.size,false)) {
        g.free=0;
        if(s.velocity.length()>1.5f)g.still=0;
        else if(g.v.z>=0 && g.v.length()<4 && random()<dt*2) { // off a crate, by and by, the shortest way
          const V3 out{next.x-s.position.x+(random()-.5f)*6,next.y-s.position.y+(random()-.5f)*6,0};g.v=g.v+out*(85/std::max(1.0f,out.length()))+V3{0,0,20};
        }
      }
    Level l;const float from=std::max(g.p.z,next.z);
    if(!g.off)l=level(next.x,next.y,from,around);
    g.edge=g.off || l.uneven;
    if(g.edge) {
      if(asked_>=kAsk*3) { ++i;continue; } // it waits where it is
      ++asked_;Floor f;l.there=around.floor({next.x,next.y,from+1},kBand*3,f);l.floor=l.there?f.z:next.z-1e4f;l.normal=f.normal.z<.02f?V3{0,0,1}:f.normal;l.inside=l.there && f.inside;
    }
    if(l.inside) { // into a wall, a step, a ledge that it has fallen past: it stays before it
      g.v.x*=-.3f;g.v.y*=-.3f;next.x=g.p.x;next.y=g.p.y;g.free=0;l.there=g.below>-1e8f;l.floor=l.there?g.below:next.z-1e4f;l.normal={0,0,1};
    }
    // Over an edge, or into a step, a ledge, a low wall that it has fallen past? In there no floor is found, or one far below: a wall is asked for on
    // just the way it took.
    if(g.below>-1e8f && (!l.there || l.floor<g.below-3)) {
      const V3 way=next-g.p;++looked_;
      if(const auto w=around.wall(g.p+V3{0,0,.3f},way+normalized({way.x,way.y,0})*(g.size+.1f));w.share<1) {
        const float into=g.v.x*w.normal.x+g.v.y*w.normal.y;if(into<0) { g.v.x-=w.normal.x*into*1.35f;g.v.y-=w.normal.y*into*1.35f; }
        next.x=g.p.x;next.y=g.p.y;g.free=0;l.there=true;l.floor=g.below;l.normal={0,0,1};
      }
    }
    g.below=l.there?l.floor:-1e9f;
    const Solid* on=top.on && (!l.there || top.z>=l.floor)?top.on:nullptr;
    if(on) { l.there=true;l.floor=top.z;l.normal=top.normal; }
    const float heap=on?height_on(*on,{next.x,next.y,l.floor}):height(next.x,next.y,l.floor+.5f),ground=l.floor+heap+g.high;
    if(next.z<=ground && l.there) {
      const V3 along=on?on->velocity+on->spin.cross(next-on->position):V3{};g.v=g.v-along;
      const V3 n=l.normal;const float into=g.v.dot(n);
      if(g.p.z<ground-3 && g.age>.05f && !g.fresh && heap<.5f)next=g.p; // a step up: it stays before it
      else next.z=g.p.z>=ground?ground:std::min(ground,std::max(next.z,g.p.z)+1.5f); // a heap that grew under it lifts it by and by
      if(into<-58 && g.hops<5) {
        ++g.hops;g.v=g.v-n*(into*(1.16f+random()*.26f));
        const float out=28-into*.5f;g.v=g.v*(.62f+.2f*random())+V3{(random()-.5f)*out,(random()-.5f)*out,0};g.w=anywhere()*(6+std::min(40.0f,-into*.12f));g.still=g.free=0;
      } else {
        if(into<0)g.v=g.v-n*into;
        // Dice run on over a floor, stick in a heap, and come to rest on a ramp of up to thirty degrees.
        const float steep=n.z>.8f?std::sqrt(std::max(0.0f,1-n.z*n.z))/n.z*1.25f:0,holds=g.shape==GrainShape::Die?.3f:.5f;
        const float speed=g.v.length(),stop=gravity_*(heap>.1f?.75f:std::max(holds,std::min(.75f,steep)))*dt;
        g.v=speed>stop?g.v*((speed-stop)/speed):V3{};
        if(speed>34) { const V3 roll=n.cross(g.v)*(.8f/std::max(.1f,g.high));g.w=g.w+(roll-g.w)*std::min(1.0f,9*dt); }
        else { // comes down on a side
          // On others it leans, on the floor it lies flat.
          const float lean=g.shape==GrainShape::Flake?.45f:heap>.12f?.4f:.05f;
          const V3 leans=normalized(n+V3{(own(g.seed,30)-.5f)*2*lean,(own(g.seed,31)-.5f)*2*lean,0});
          g.w=g.w*std::exp(-40*dt);const V3 up=g.q.conjugated()(n);
          const float ax=std::abs(up.x),ay=std::abs(up.y),az=std::abs(up.z);
          const V3 side=g.shape==GrainShape::Flake || (az>=ax && az>=ay)?V3{0,0,up.z<0?-1.0f:1.0f}:ax>=ay?V3{up.x<0?-1.0f:1.0f,0,0}:V3{0,up.y<0?-1.0f:1.0f,0};
          const V3 now=g.q(side),axis=now.cross(leans);const float s=axis.length();
          if(s>1e-4f)g.q=(Turn::about(axis,std::asin(std::min(1.0f,s))*(1-std::exp(-24*dt)))*g.q).unit();
        }
        // A slope of its own heap: what stands higher than its neighbours rolls down.
        if(heap>.35f && g.age<5) { // and has found its place after a while, between two slopes too
          const auto high=[&](float x,float y) { return on?height_on(*on,{x,y,l.floor}):height(x,y,l.floor+.5f); };
          const float e=high(next.x+1,next.y)-high(next.x-1,next.y),w=high(next.x,next.y+1)-high(next.x,next.y-1);
          if(e*e+w*w>.8f) { g.v=g.v+V3{-e,-w,0}*(gravity_*.32f*dt);if(g.edge)g.free=0; }
        }
        g.still=g.v.length()<kRestAt && g.w.length()<4?g.still+dt:0; // one that still turns would be seen to stop
      }
      g.v=g.v+along;
    } else g.still=0;
    g.p=next;
    if(const float turning=g.w.length();turning>.01f)g.q=(Turn::about(g.w,turning*dt)*g.q).unit();
    const bool lost=!g.p.valid() || g.p.z<-kCoordinateLimit+10 || g.age>14;
    if(lost || g.still>.05f) {
      if(!lost && on) {
        if(l.normal.z>.86f && on->velocity.length()<500) { lie_on(g,*on,l.floor,heap);g=awake_.back();awake_.pop_back();continue; }
        g.still=0;++i;continue; // too steep, or too fast
      }
      if(!lost && l.there) {
        float z=l.floor;
        if(asked_<kAsk*2) { // exactly the floor under it, not that of its four units: an edge, a stair, a kerb
          ++asked_;Floor f;
          if(around.floor(g.p+V3{0,0,1.5f},6,f)) { if(!f.inside)z=f.z; }
          else if(!g.off) { g.off=true;g.still=g.free=0;g.v=g.v+V3{(random()-.5f)*24,(random()-.5f)*24,0};++i;continue; } // over it after all
        }
        lie(g,z);
      }
      g=awake_.back();awake_.pop_back();continue;
    }
    ++i;
  }
  age();
  for(auto& [k,p]:plots_)restack(p);
  for(auto& [k,b]:bearers_)settle(b);
}

// ------------------------------------------------------------------------------------------------ what is drawn
void Grains::bake(const Plot& p,const Quarter& part,GrainMesh& mesh) const {
  mesh.vertices.reserve(mesh.vertices.size()+part.rest.size()*14);mesh.indices.reserve(mesh.indices.size()+part.rest.size()*33);
  for(const auto& r:part.rest) {
    if(r.p.z+tall(r)<r.floor+p.heap[cell(r.p.x,r.p.y)]-.4f)continue; // buried under others
    draw_grain(mesh,r.shape,r.p,r.q,r.size,r.longer,r.look,r.seed,nullptr,nullptr,true);
    // Beside every other one lies a grain finer than anything that moves: they make a floor glitter under a flashlight.
    if(own(r.seed,49)<.5f)continue;
    const float a=own(r.seed,50)*6.283f,d=.4f+own(r.seed,54)*own(r.seed,54)*4;
    draw_grain(mesh,GrainShape::Flake,{r.p.x+std::cos(a)*d,r.p.y+std::sin(a)*d,r.floor+.05f},
      Turn::about({0,0,1},a*7)*Turn::about({1,0,0},(own(r.seed,58)-.5f)*1.6f),.035f+own(r.seed,62)*.05f,1,own(r.seed,66)<.6f?4:1,r.seed,nullptr,nullptr,true);
  }
}
void Grains::draw(std::vector<Square>& squares,GrainMesh& moving) {
  squares.clear();moving.clear();
  for(const auto k:gone_)squares.push_back({k,{},true});
  gone_.clear();changed_=false;
  unsigned made=0;std::vector<std::uint64_t> empty;
  for(auto& [k,p]:plots_) {
    const bool calm=clock_-p.stirred>1.2f;bool waits=false,parted=false;
    // A quarter that lost one is made anew at once, a few of them in a picture: until then that one is seen twice. What came to
    // lie joins it a few times a second. A square that has had its peace becomes one mesh again.
    if(p.shown!=Shown::Quarters)for(const auto& q:p.parts)waits=waits || q.lost || q.baked<q.rest.size();
    if(waits) { // the first thing that stirs it: four quarters take its place, all of them in one picture
      if(made+4>kQuarters)changed_=true;
      else {
        for(auto& q:p.parts)q.shown=false,q.lost=true;
        if(p.shown==Shown::Whole)parted=true;
        else { auto& b=blocks_[block(p)];std::erase(b.plots,k);b.dirty=b.lost=true; }
        p.shown=Shown::Quarters;
      }
    }
    const bool quarters=p.shown==Shown::Quarters;
    for(unsigned i=0;i<4;++i) {
      auto& q=p.parts[i];const bool more=q.baked<q.rest.size();
      const bool due=(q.lost && clock_-q.built>.022f) || (more && (clock_-q.built>.15f || awake_.empty()));
      if(quarters && due && made<kQuarters) {
        ++made;Square s{k*8+i,{},q.lost};bake(p,q,s.mesh);
        unbaked_-=static_cast<unsigned>(q.rest.size()-q.baked);q.baked=static_cast<unsigned>(q.rest.size());q.built=clock_;q.lost=false;
        if(q.shown || !s.mesh.empty())squares.push_back(std::move(s));
        q.shown=!q.rest.empty();
        continue;
      }
      if(due || q.lost)changed_=true;
      if(more)for(std::size_t j=q.baked;j<q.rest.size();++j) {
        const auto& r=q.rest[j];
        draw_grain(moving,r.shape,r.p,r.q,r.size,r.longer,r.look,r.seed,nullptr,nullptr,true);
      }
    }
    if(parted)squares.push_back({k*8+7,{},true}); // after what takes its place
    if(!quarters)continue;
    if(p.empty()) { if(!p.parts[0].shown && !p.parts[1].shown && !p.parts[2].shown && !p.parts[3].shown)empty.push_back(k);continue; }
    changed_=true; // it waits for its peace
    if(!calm || made>=kQuarters)continue;
    bool ready=true;for(const auto& q:p.parts)ready=ready && !q.lost && q.baked==q.rest.size();
    if(!ready)continue;
    if(p.count()>kStrewn) {
      made+=4;Square s{k*8+7,{},false};for(const auto& q:p.parts)bake(p,q,s.mesh);
      squares.push_back(std::move(s));p.shown=Shown::Whole;
    } else { auto& b=blocks_[block(p)];b.plots.push_back(k);b.dirty=true;p.shown=Shown::Strewn; }
    for(unsigned i=0;i<4;++i)if(p.parts[i].shown) { squares.push_back({k*8+i,{},true});p.parts[i].shown=false; }
  }
  for(auto it=blocks_.begin();it!=blocks_.end();) {
    auto& b=it->second;
    if(b.dirty) {
      Square s{it->first*8+6,{},b.lost};for(const auto k:b.plots) { const auto& p=plots_.at(k);for(const auto& q:p.parts)bake(p,q,s.mesh); }
      // It takes the place of quarters that are told to go: it comes before them.
      if(b.lost)squares.push_back(std::move(s));else squares.insert(squares.begin(),std::move(s));
      b.dirty=b.lost=false;
    }
    if(b.plots.empty())it=blocks_.erase(it);else ++it;
  }
  for(const auto k:empty)plots_.erase(k);
  // Boxes for the nearest few hundred; a splinter of four corners stands for one of the others.
  unsigned boxes=0;
  for(auto& g:awake_) {
    const float near=awake_.size()<kBoxes?700.0f:260.0f;
    const bool fine=g.shape==GrainShape::Die && boxes<kBoxes && (g.p-eye_).length()<near;if(fine)++boxes;
    draw_grain(moving,fine?GrainShape::Die:GrainShape::Flake,g.p,g.q,g.size,g.longer,g.look,g.seed,&g.seen,&g.seen_q);
    g.seen=g.p;g.seen_q=g.q;
  }
}
}
