#include "world.h"
#include "fixture.h"
#include "nl_test.h"
#include <chrono>
#include <cstdio>
#include <map>

using namespace nl::glass;
namespace {
// A flat floor at 0 that ends at x = 200, a wall at x = 90 and a pond.
struct Yard : Surroundings {
  unsigned floors=0,walls=0;
  bool floor(V3 from,float depth,Floor& out) override {
    ++floors;if(from.x>200) { if(from.z-depth>-60 || from.z<-60)return false;out={-60,{0,0,1}};return true; }
    const float ground=from.y<-300?-40.0f:0.0f; // the bed of the pond
    if(from.z<ground || from.z-depth>ground)return false;
    out={ground,{0,0,1}};return true;
  }
  Wall wall(V3 from,V3 way) override {
    ++walls;if(from.x<90 && from.x+way.x>90)return {(90-from.x)/way.x,{-1,0,0}};
    return {};
  }
  bool water(V3 at) override { return at.y<-300 && at.z<0; }
};
const std::vector<Plane> box(V3 half) {
  return {{{1,0,0},half.x},{{-1,0,0},half.x},{{0,1,0},half.y},{{0,-1,0},half.y},{{0,0,1},half.z},{{0,0,-1},half.z}};
}
Solid solid(const std::vector<Plane>& planes,V3 half,V3 at,V3 velocity,std::uint32_t key=1,bool foot=false) {
  Solid s;s.key=key;s.position=at;s.velocity=velocity;s.planes=planes;s.lo=at-half;s.hi=at+half;s.mass=30;s.foot=foot;return s;
}
// Every triangle's corners run clockwise seen from the side its normals point to: what the path tracer takes for a front.
// folds: the share of its area that may not: a jagged outline has a tiny fold here and there.
bool clockwise(const GrainMesh& m,const std::vector<std::uint32_t>& indices,float folds=0) {
  float all=0,wrong=0;
  for(std::size_t i=0;i+2<indices.size();i+=3) {
    V3 p[3],n;for(int k=0;k<3;++k) { const auto& v=m.vertices[indices[i+static_cast<std::size_t>(k)]];p[k]={v.position[0],v.position[1],v.position[2]};n=n+V3{v.normal[0],v.normal[1],v.normal[2]}; }
    const V3 c=(p[1]-p[0]).cross(p[2]-p[0]);all+=c.length();if(c.length()>1e-6f && c.dot(n)>0)wrong+=c.length();
  }
  return wrong<=all*folds;
}
void heap(Grains& g,unsigned count,float wide) {
  for(unsigned i=0;i<count;++i) {
    const float a=i*2.39996f,r=wide*std::sqrt((i+.5f)/count);
    g.add({{std::cos(a)*r,std::sin(a)*r,1.0f+(i%7)},{0,0,-20},.2f+.05f*(i%3),GrainShape::Die,static_cast<std::uint8_t>(1+i%4)});
  }
}
unsigned run(Grains& g,Surroundings& yard,float seconds,std::span<const Solid> solids={}) {
  unsigned steps=0;for(float t=0;t<seconds;t+=1.0f/60) { g.step(1.0f/60,yard,solids);++steps; }return steps;
}
// Everything there is to see, square by square, as a client keeps it.
struct Screen {
  std::map<std::uint64_t,GrainMesh> still;GrainMesh moving;unsigned uploads=0;
  std::size_t corners=0;
  void frame(Grains& g,unsigned times=1) {
    while(times--) {
      std::vector<Grains::Square> squares;g.draw(squares,moving);corners=moving.vertices.size();
      for(auto& s:squares) { ++uploads;corners+=s.mesh.vertices.size();if(s.mesh.vertices.empty())still.erase(s.key);else still[s.key]=std::move(s.mesh); }
    }
  }
  void check() const {
    auto one=[](const GrainMesh& m) {
      for(const auto i:m.indices)CHECK(i<m.vertices.size());
      for(const auto i:m.clear_ones)CHECK(i<m.vertices.size());
      for(const auto i:m.thin_ones)CHECK(i<m.vertices.size());
      CHECK(m.clear_ones.size()%36==0); // closed boxes
      CHECK(clockwise(m,m.indices));CHECK(clockwise(m,m.clear_ones));CHECK(clockwise(m,m.thin_ones));
      for(const auto& v:m.vertices) {
        for(int k=0;k<3;++k) { CHECK(std::isfinite(v.position[k]));CHECK(std::isfinite(v.previous[k])); }
        const float l=v.normal[0]*v.normal[0]+v.normal[1]*v.normal[1]+v.normal[2]*v.normal[2];CHECK(std::abs(l-1)<.02f);
        CHECK(v.texcoord[0]>0 && v.texcoord[0]<1);
      }
    };
    one(moving);for(const auto& [k,m]:still)one(m);
  }
};
}

TEST_CASE("glass grains fall come to rest and stand on one another") {
  Grains g;Yard yard;Screen screen;heap(g,1200,9);
  CHECK(g.awake()==1200);run(g,yard,.2f);screen.frame(g);screen.check();CHECK(!screen.moving.vertices.empty());
  run(g,yard,7);screen.frame(g,14);screen.check();
  CHECK(g.awake()==0);CHECK(g.lying()==1200);CHECK(!g.busy());CHECK(screen.moving.vertices.empty());
  float most=0;for(int x=-12;x<12;++x)for(int y=-12;y<12;++y)most=std::max(most,g.height(x+.5f,y+.5f,.5f));
  std::printf("heap of 1200 dice: %.2f high, bounds %.1f to %.1f\n",most,g.bounds().first.x,g.bounds().second.x);
  CHECK(most>.35f && most<4);
  const auto [lo,hi]=g.bounds();CHECK(lo.z>-1.5f && hi.z<5);
  // At rest nothing is worked out and nothing is drawn anew.
  const auto uploads=screen.uploads;screen.frame(g);CHECK(screen.uploads==uploads);
}

TEST_CASE("glass grains a foot ploughs a lane and what moved lies where it came to rest") {
  Grains g;Yard yard;Screen screen;heap(g,2400,14);run(g,yard,5);screen.frame(g,4);
  const V3 half{2.2f,5,1.6f};const auto planes=box(half);
  auto in_lane=[&] { float sum=0;for(int y=-9;y<9;++y)for(int x=-2;x<2;++x)sum+=g.height(x+.5f,y+.5f,.5f);return sum; };
  const float before=in_lane();
  float kicked=0;
  for(float t=0;t<.5f;t+=1.0f/60) {
    const auto s=solid(planes,half,{0,-24+t*96,1.5f},{0,96,0},7,true);g.step(1.0f/60,yard,{&s,1});screen.frame(g);
    for(const auto& e:g.take_events()) { CHECK(e.kind==1 && e.key==7);kicked+=e.count; }
  }
  run(g,yard,4);screen.frame(g,6);screen.check();
  const float after=in_lane();
  std::printf("lane: %.1f before, %.1f after, %.0f kicked\n",before,after,kicked);
  CHECK(after<before*.3f);CHECK(kicked>100);CHECK(g.lying()==2400);CHECK(g.awake()==0);
  CHECK(g.bounds().second.y>16); // some skittered on
}

TEST_CASE("glass grains a crate pushes a wave before it") {
  Grains g;Yard yard;heap(g,2400,14);run(g,yard,5);
  const V3 half{10,10,10};const auto planes=box(half);
  float front=0;
  for(float t=0;t<.75f;t+=1.0f/60) { const auto s=solid(planes,half,{-30+t*40,0,10.02f},{40,0,0});g.step(1.0f/60,yard,{&s,1}); }
  const auto rests=solid(planes,half,{0,0,10.02f},{});run(g,yard,8,{&rests,1});
  for(int y=-9;y<9;++y)for(int x=10;x<14;++x)front+=g.height(x+.5f,y+.5f,.5f);
  float under=0;for(int y=-8;y<8;++y)for(int x=-19;x<9;++x)under+=g.height(x+.5f,y+.5f,.5f);
  std::printf("crate: %.1f before it, %.1f where it went\n",front,under);
  std::printf("%u lie, %u are awake\n",g.lying(),g.awake());
  CHECK(front>under);CHECK(under<12);CHECK(g.lying()+g.awake()==2400);CHECK(g.awake()<20); // a few lie on the crate
}

TEST_CASE("glass grains a bullet and a blast throw them up and out") {
  Grains g;Yard yard;heap(g,1500,12);run(g,yard,5);
  g.strike({0,-60,40},{0,0,.3f},5,260);CHECK(g.awake()>20);CHECK(g.awake()<900);
  run(g,yard,.12f);CHECK(g.bounds().second.z>4);
  const auto spray=g.take_events();CHECK(spray.size()==1 && spray[0].kind==3 && spray[0].count>20);
  run(g,yard,5);std::printf("after a shot %u lie, %u are in the air\n",g.lying(),g.awake());CHECK(g.lying()==1500);
  g.blast({0,0,1},160,500);run(g,yard,9);
  float middle=0;for(int y=-6;y<6;++y)for(int x=-6;x<6;++x)middle+=g.height(x+.5f,y+.5f,.5f);
  const auto [lo,hi]=g.bounds();std::printf("blast: %.2f left in the middle, spread %.0f to %.0f\n",middle,lo.x,hi.x);
  std::printf("after a blast %u lie, %u are in the air\n",g.lying(),g.awake());
  CHECK(middle<2);CHECK(hi.x>30);CHECK(hi.x<=96);CHECK(g.lying()==1500); // the wall holds them
}

TEST_CASE("glass grains a plate becomes dice where it is") {
  Grains g;Yard yard;const V3 plate[]{{-5,-4,0},{5,-4,0},{5,4,0},{-5,4,0}};
  g.shatter(plate,{0,0,6},Turn::about({1,0,0},1.2f),{0,80,-160},{0,0,2},90,20);
  std::printf("a plate of 90: %u dice\n",g.awake());CHECK(g.awake()>70 && g.awake()<130);
  const auto [lo,hi]=g.bounds();CHECK(lo.z>1 && hi.z<11 && lo.x>-5.5f && hi.x<5.5f);
  run(g,yard,5);CHECK(g.awake()==0);CHECK(g.lying()>70);
}

TEST_CASE("glass grains an edge a pond and the end of their time") {
  Grains g;Yard yard;g.set_life(6);
  for(int i=0;i<200;++i)g.add({{197.0f+i%4,static_cast<float>(i%20),2},{60,0,0},.2f});
  for(int i=0;i<50;++i)g.add({{0,-310,-1.0f-i*.1f},{0,0,-200},.2f});
  run(g,yard,.5f);float deep=0;for(const auto& p:{g.bounds().first})deep=p.z;CHECK(deep>-61);
  run(g,yard,4);CHECK(g.lying()>=190);CHECK(g.bounds().first.z<-55); // what went over the edge lies below
  run(g,yard,9);CHECK(g.lying()==0); // and in the end it is gone
  Screen screen;screen.frame(g,60);CHECK(screen.still.empty());CHECK(!g.busy());
}

TEST_CASE("glass grains fall from any height and leave no hole in the floor for others") {
  for(const float high:{100.0f,150.0f,300.0f,900.0f}) {
    Grains g;Yard yard;for(int i=0;i<200;++i)g.add({{(i%20)*3.0f,(i/20)*3.0f,high},{},.2f});
    run(g,yard,8);CHECK(g.lying()==200);
    for(int i=0;i<200;++i)g.add({{(i%20)*3.0f,(i/20)*3.0f,20},{},.2f});
    run(g,yard,8);CHECK(g.lying()==400);
  }
}
TEST_CASE("glass what is too much of it does not go in one picture") {
  Grains g;Yard yard;g.set_life(0);g.set_most(3000);unsigned last=0,most=0;
  for(int k=0;k<2;++k)for(int i=0;i<2000;++i)g.add({{(i%50)*.8f,i/50*.8f+k*60,1.0f+i%5},{},.2f});
  for(int i=0;i<900;++i) { g.step(1.0f/60,yard,{});most=std::max(most,last>g.lying()?last-g.lying():0u);last=g.lying(); }
  CHECK(g.lying()<=3000);CHECK(g.lying()>2500);CHECK(most<300);
}
TEST_CASE("glass what lies grows old by the time of the game though nothing stirs") {
  World w(64);w.load_map(fixture::room());w.finish();w.grains_offline();w.grains_view({0,0,60},120,20000,1);
  std::vector<Grain> some;for(int i=0;i<300;++i)some.push_back({{(i%20)*2.0f,(i/20)*2.0f,4},{},.2f});w.grains_add(some);
  std::vector<Grains::Square> squares;GrainMesh moving;auto still=[&] { for(int i=0;i<900 && w.grains_busy();++i) { w.step(1.0/60);w.grains_shown(squares,moving); } };
  still();CHECK(w.stats().grains_lying==300);
  for(int i=0;i<30;++i) { w.step(3);w.grains_shown(squares,moving);still(); }CHECK(w.stats().grains_lying==300); // a minute and a half
  for(int i=0;i<20;++i) { w.step(3);w.grains_shown(squares,moving);still(); }CHECK(w.stats().grains_lying==0);
}

TEST_CASE("glass dice lie on ramps of up to thirty degrees") {
  struct Ramp:Surroundings {
    float rise;explicit Ramp(float degrees):rise(std::tan(degrees*3.14159f/180)) {}
    bool floor(V3 from,float depth,Floor& out) override {
      const float z=-from.x*rise;if(from.z<z-.5f || from.z-depth>z)return false;const float l=std::sqrt(1+rise*rise);out={z,{rise/l,0,1/l}};return true;
    }
    Wall wall(V3,V3) override { return {}; }
    bool water(V3) override { return false; }
  };
  for(const float degrees:{10.0f,18.0f,25.0f,30.0f}) {
    Grains g;Ramp ramp(degrees);for(int i=0;i<500;++i)g.add({{(i%25)*2.0f,(i/25)*2.0f,8},{},.2f});
    for(int i=0;i<60*10 && g.busy();++i)g.step(1.0f/60,ramp,{});
    CHECK(g.lying()>475);
  }
}
// Treads of eleven units and risers of eight, down along x; a shelf over the floor, twenty units up.
struct Stairs:Surroundings {
  bool floor(V3 from,float depth,Floor& out) override { const float z=-8*std::min(9.0f,std::floor(from.x/11)); // ten treads and the floor they lead to
    if(from.z<z) { out={from.z,{0,0,1},true};return true; }if(from.z-depth>z)return false;out={z,{0,0,1}};return true; }
  Wall wall(V3 from,V3 way) override { // the riser behind a tread
    const float riser=11*std::floor(from.x/11);if(way.x<0 && from.x+way.x<riser && from.z<-8*std::min(9.0f,std::floor(from.x/11))+8 && riser<=99)return {(riser-from.x)/way.x,{1,0,0}};
    return {};
  }
  bool water(V3) override { return false; }
};
struct Shelf:Stairs {
  Wall wall(V3,V3) override { return {}; }
  bool floor(V3 from,float depth,Floor& out) override {
    const float z=std::abs(from.x)<12 && from.z>=20?20.0f:0.0f;if(from.z<z || from.z-depth>z)return false;out={z,{0,0,1}};return true;
  }
};
TEST_CASE("glass every die on a stair comes to rest on a tread") {
  Grains g;Stairs stairs;for(int i=0;i<2000;++i)g.add({{(i%50)*1.1f,(i/50)*.9f,14},{(i%7)*8.0f-24,(i%5)*8.0f-16,0},.2f});
  for(int i=0;i<60*13;++i)g.step(1.0f/60,stairs,{});
  unsigned hang=0;for(const auto& p:g.places()) { Floor f;hang+=!stairs.floor(p+V3{0,0,.3f},3,f); }
  std::printf("a stair: %u of 2000 lie, %u are on their way, %u hang over an edge\n",g.lying(),g.awake(),hang);CHECK(g.lying()>=1995);CHECK(hang==0);
}
TEST_CASE("glass what lies on a shelf knows nothing of the heap under it") {
  Grains g;Shelf shelf;for(int i=0;i<900;++i)g.add({{(i%20)*.7f-7,(i/20%15)*.7f,1.0f+i%6},{},.25f});
  for(int i=0;i<60*8;++i)g.step(1.0f/60,shelf,{});CHECK(g.lying()==900);CHECK(g.bounds().second.z>1.2f);CHECK(g.bounds().second.z<9);
  for(int i=0;i<60;++i)g.add({{(i%10)*1.4f-7,(i/10)*1.7f,24},{},.2f});
  for(int i=0;i<60*8;++i)g.step(1.0f/60,shelf,{});CHECK(g.lying()==960);CHECK(g.bounds().second.z>20);CHECK(g.bounds().second.z<21.4f);
}
TEST_CASE("glass a die looks the same when it comes to rest") {
  float most=0;unsigned far=0;
  for(int k=0;k<80;++k) {
    Grains g;Yard yard;g.add({{(k%9)*1.7f,(k%7)*2.3f,9},{(k%5)*20.0f-40,30.0f-k,0},.2f,k%4?GrainShape::Die:GrainShape::Flake,static_cast<std::uint8_t>(1+k%4)});
    std::vector<Grains::Square> squares;GrainMesh moving,before;
    for(int i=0;i<900 && !g.lying();++i) { before=moving;g.step(1.0f/60,yard,{});g.draw(squares,moving); }
    REQUIRE(g.lying()==1);
    if(moving.vertices.empty()) { REQUIRE(!squares.empty());moving=squares.back().mesh; } // its square was made at once, with a finer grain beside it perhaps
    // It still slid a little in that step: its turn is what is asked for. Every corner of before is one of now, all of them gone by the same way.
    REQUIRE(!before.vertices.empty());auto at=[](const GrainVertex& v) { return V3{v.position[0],v.position[1],v.position[2]}; };
    float worst=1e9f;for(const auto& first:moving.vertices) {
      const V3 shift=at(first)-at(before.vertices[0]);float off=0;if(shift.length()>.6f)continue;
      for(const auto& a:before.vertices) { float nearest=1e9f;for(const auto& b:moving.vertices)nearest=std::min(nearest,(at(a)+shift-at(b)).length());off=std::max(off,nearest); }
      worst=std::min(worst,off);
    }
    most=std::max(most,worst);far+=worst>.06f;
  }
  std::printf("come to rest: %u of 80 changed their look, by %.3f at most\n",far,most);CHECK(far<=4);
}
// Something that stands there: a crate, by its middle.
struct Thing {
  V3 half,at,velocity,spin;Turn turn;std::vector<Plane> planes;std::uint32_t thing=9;
  Thing(V3 h,V3 p):half(h),at(p),planes(box(h)) {}
  Solid now() const {
    Solid s;s.key=3;s.position=at;s.velocity=velocity;s.spin=spin;s.turn=turn;s.planes=planes;s.mass=40;s.thing=thing;const float r=half.length();
    const bool even=turn.w>.99999f;s.lo=at-(even?half:V3{r,r,r});s.hi=at+(even?half:V3{r,r,r});return s;
  }
};
void rain(Grains& g,int count,float wide,float high) { for(int i=0;i<count;++i)g.add({{((i*37)%101/101.0f-.5f)*wide,((i*61)%103/103.0f-.5f)*wide,high+i%9},{(i%5)*6.0f-12,(i%7)*5.0f-15,-30},.2f}); }
// How many lie at a height, within half a unit and what they stand on.
unsigned at_height(const Grains& g,float z,float over=2.5f) { unsigned n=0;for(const auto& p:g.places())n+=p.z>z-.1f && p.z<z+over;return n; }
TEST_CASE("glass dice come to rest on a crate and on the floor beside it") {
  Grains g;Yard yard;Thing crate({12,12,12},{0,0,12});rain(g,600,44,44);
  for(int i=0;i<60*9;++i) { const auto s=crate.now();g.step(1.0f/60,yard,{&s,1}); }
  std::printf("a crate: %u lie, %u of them on it, %u are awake\n",g.lying(),g.carried(),g.awake());
  CHECK(g.lying()==600);CHECK(g.carried()>80);CHECK(g.carried()<320);CHECK(at_height(g,24)==g.carried());CHECK(at_height(g,0)==600-g.carried());
  for(const auto& p:g.places())if(p.z>20) { CHECK(std::abs(p.x)<=12.01f);CHECK(std::abs(p.y)<=12.01f); } // none beside its edge, in the air
  // It is drawn once, in the crate's own frame; nothing more while it stands.
  std::vector<Grains::Load> loads;GrainMesh moving;std::vector<Grains::Square> squares;g.draw(squares,moving);g.draw_loads(loads,moving);
  REQUIRE(loads.size()==1);CHECK(loads[0].changed);CHECK(loads[0].thing==9);CHECK(!loads[0].mesh.empty());CHECK(loads[0].place[11]==12);
  for(int i=0;i<120;++i) { const auto s=crate.now();g.step(1.0f/60,yard,{&s,1});g.draw(squares,moving);g.draw_loads(loads,moving);CHECK(loads.empty()); }CHECK(!g.busy());
  // It is pulled away from under them: they fall, and lie on the floor.
  const auto on=g.carried();g.lost(9);CHECK(g.busy());run(g,yard,6);CHECK(g.carried()==0);CHECK(g.lying()==600);CHECK(at_height(g,0,4)==600);CHECK(on>0);
  g.draw(squares,moving);g.draw_loads(loads,moving);REQUIRE(loads.size()==1);CHECK(loads[0].gone);
}
TEST_CASE("glass dice go up and down with a lift and a slow train") {
  Grains g;Yard yard;Thing lift({40,40,3},{0,0,3});rain(g,500,36,30);
  for(int i=0;i<60*8;++i) { const auto s=lift.now();g.step(1.0f/60,yard,{&s,1}); }
  const auto on=g.carried();CHECK(on>480);std::vector<Grains::Load> loads;GrainMesh moving;std::vector<Grains::Square> squares;g.draw(squares,moving);g.draw_loads(loads,moving);
  unsigned meshes=0;auto go=[&](V3 way,int steps) { lift.velocity=way;for(int i=0;i<steps;++i) {
    lift.at=lift.at+way*(1.0f/60);const auto s=lift.now();g.step(1.0f/60,yard,{&s,1});g.draw(squares,moving);g.draw_loads(loads,moving);for(const auto& l:loads)meshes+=l.changed;if(way.length()>0) { CHECK(loads.size()==1);CHECK(std::abs(loads[0].place[11]-lift.at.z-way.z/60)<.001f); }
  } };
  // (Speeds as the world tells them: without a jerk.)
  for(int v=5;v<=60;v+=5)go({0,0,static_cast<float>(v)},4);go({0,0,60},120);for(int v=55;v>=0;v-=5)go({0,0,static_cast<float>(v)},4);
  std::printf("a lift: %u of %u went up to %.0f with it, %u meshes made\n",g.carried(),on,lift.at.z,meshes);
  CHECK(g.carried()==on);CHECK(meshes==0);CHECK(at_height(g,lift.at.z+3)==on);CHECK(g.awake()==0);
  for(int v=5;v<=60;v+=5)go({static_cast<float>(v),0,0},4);go({60,0,0},30);CHECK(g.carried()==on);
  // A blow that sends it off leaves some of them behind; none is lost.
  lift.velocity={420,0,0};for(int i=0;i<20;++i) { lift.at=lift.at+lift.velocity*(1.0f/60);const auto s=lift.now();g.step(1.0f/60,yard,{&s,1}); }
  CHECK(g.awake()>20);lift.velocity={};for(int i=0;i<60*8;++i) { const auto s=lift.now();g.step(1.0f/60,yard,{&s,1}); }CHECK(g.lying()==500);CHECK(g.carried()<on);
}
TEST_CASE("glass dice slide off what tilts") {
  Grains g;Yard yard;Thing plank({30,12,1},{0,0,40});rain(g,300,20,50);
  for(int i=0;i<60*8;++i) { const auto s=plank.now();g.step(1.0f/60,yard,{&s,1}); }
  const auto on=g.carried();CHECK(on>200);
  for(int i=0;i<60*9;++i) { plank.turn=Turn::about({0,1,0},std::min(.9f,i*.02f));plank.spin=i<45?V3{0,1.2f,0}:V3{};const auto s=plank.now();g.step(1.0f/60,yard,{&s,1}); }
  std::printf("a plank: %u lay on it, %u do when it is tilted, %u lie\n",on,g.carried(),g.lying());CHECK(g.carried()==0);CHECK(g.lying()==300);CHECK(at_height(g,0,4)==300);
  // As little as fifteen degrees keeps them.
  Grains h;plank.turn=Turn::about({0,1,0},.26f);plank.spin={};rain(h,300,20,52);for(int i=0;i<60*8;++i) { const auto s=plank.now();h.step(1.0f/60,yard,{&s,1}); }std::printf("at fifteen degrees %u of 300 stay\n",h.carried());CHECK(h.carried()>100);CHECK(h.lying()==300);
}
TEST_CASE("glass dice lie on a table and beside it and roll under it") {
  Grains g;Yard yard;Thing top({24,16,1},{0,0,30}),leg({1,1,14.5f},{0,0,14.5f});
  std::vector<Solid> all;for(int k=0;k<4;++k) { auto l=leg;l.at={k%2?22.0f:-22.0f,k/2?14.0f:-14.0f,14.5f};all.push_back(l.now()); }all.push_back(top.now());for(auto& s:all)s.planes=&s==&all.back()?top.planes:leg.planes;
  // As the world tells them: one frame for all of a table's parts.
  std::vector<std::vector<Plane>> own;own.reserve(5);for(auto& s:all) { auto p=std::vector<Plane>(s.planes.begin(),s.planes.end());for(auto& q:p)q.distance+=q.normal.dot(s.position);own.push_back(std::move(p));s.planes=own.back();s.position={}; }
  rain(g,700,70,44);for(int i=0;i<120;++i)g.add({{-60,(i%24)-12.0f,2},{90,0,0},.2f});
  for(int i=0;i<60*9;++i)g.step(1.0f/60,yard,all);
  unsigned under=0;for(const auto& p:g.places())under+=std::abs(p.x)<20 && std::abs(p.y)<12 && p.z<2;
  std::printf("a table: %u on it, %u under it, %u lie\n",g.carried(),under,g.lying());
  CHECK(g.lying()==820);CHECK(g.carried()>100);CHECK(at_height(g,31)==g.carried());CHECK(at_height(g,0)==820-g.carried());CHECK(under>15);
  // A thing told in another frame (a box gave way to its own shape): what lies there stays where it is.
  const auto before=g.bounds();const auto on=g.carried();for(auto& s:all) { s.position={5,6,7};s.frame=1; }for(auto& p:own)for(auto& q:p)q.distance-=q.normal.dot({5,6,7});
  for(int i=0;i<60;++i)g.step(1.0f/60,yard,all);const auto after=g.bounds();CHECK(g.carried()==on);CHECK((before.second-after.second).length()<.05f);CHECK(g.lying()==820);
}
TEST_CASE("glass dice lie on what one sees of a thing and not on the shape it is pushed by") {
  struct Lid:Yard { // a crate whose boards lie one and a half units under its rim; a hole in one corner
    bool seen(const Solid& s,V3 from,float depth,Floor& out) override {
      const V3 at=from-s.position;if(std::abs(at.x)>12 || std::abs(at.y)>12)return false;const bool rim=std::abs(at.x)>10 || std::abs(at.y)>10,hole=at.x<-6 && at.y<-6 && !rim;
      const float z=s.position.z+(rim?12.0f:hole?-11.0f:10.5f);if(from.z<z || from.z-depth>z)return false;out={z,{0,0,1}};return true;
    }
  };
  Grains g;Lid yard;Thing crate({12,12,12},{0,0,12});auto told=[&](std::uint32_t looks) { auto s=crate.now();s.looks=looks;return s; };
  rain(g,560,30,44);for(int i=0;i<40;++i)g.add({{-8.0f+(i%5-2)*.3f,-8.0f+(i/5-4)*.2f,30.0f+i%6},{},.2f});for(int i=0;i<60*8;++i) { const auto s=told(5);g.step(1.0f/60,yard,{&s,1}); }
  unsigned rim=0,boards=0,hole=0,other=0;for(const auto& p:g.places())if(p.z>.9f)(std::abs(p.z-24.2f)<1.2f && (std::abs(p.x)>9.99f || std::abs(p.y)>9.99f)?rim:std::abs(p.x)<=10 && std::abs(p.y)<=10 && p.z>22.4f && p.z<24.8f?boards:p.x<-6 && p.y<-6 && p.z<3?hole:other)++;
  std::printf("a crate with a lid: %u on its rim, %u on its boards, %u in the hole, %u elsewhere, %u lie\n",rim,boards,hole,other,g.lying());
  CHECK(boards>100);CHECK(rim>5);CHECK(hole>0);CHECK(other==0);CHECK(g.lying()==600);
  // What lay on its shape before one knew better comes down on what one sees.
  Grains h;rain(h,300,14,34);for(int i=0;i<60*6;++i) { const auto s=told(0);h.step(1.0f/60,yard,{&s,1}); }const auto high=h.bounds().second.z;CHECK(high>24.1f);CHECK(h.carried()>200);
  for(int i=0;i<60*4;++i) { const auto s=told(5);h.step(1.0f/60,yard,{&s,1}); }CHECK(h.lying()==300);CHECK(at_height(h,22.5f,1.4f)>150);
}
TEST_CASE("glass a post keeps no tower of dice") {
  Grains g;Yard yard;Thing post({3,3,15},{0,0,15});for(int i=0;i<900;++i)g.add({{((i*37)%101/101.0f-.5f)*5,((i*61)%103/103.0f-.5f)*5,34.0f+i%60},{},.2f});
  for(int i=0;i<60*10;++i) { const auto s=post.now();g.step(1.0f/60,yard,{&s,1}); }
  std::printf("a post: %u on it, up to %.1f\n",g.carried(),g.bounds().second.z);CHECK(g.lying()==900);CHECK(g.bounds().second.z<35);
}
TEST_CASE("glass dice on things are met by feet bullets blasts and their own time") {
  Grains g;Yard yard;Thing crate({14,14,14},{0,0,14});auto calm=[&](int steps) { for(int i=0;i<steps;++i) { const auto s=crate.now();g.step(1.0f/60,yard,{&s,1}); } };
  rain(g,300,20,34);calm(60*8);const auto on=g.carried();REQUIRE(on>200);
  g.strike({0,-60,60},{0,0,28.3f},5,260);CHECK(g.awake()>8);calm(60*6);CHECK(g.lying()==300);
  const V3 half{2.2f,5,1.6f};const auto planes=box(half);const auto now=g.carried();
  for(float t=0;t<.4f;t+=1.0f/60) { const std::vector<Solid> both{crate.now(),solid(planes,half,{0,-24+t*110,29.5f},{0,110,0},7,true)};g.step(1.0f/60,yard,both); }
  CHECK(g.awake()>15);calm(60*8);CHECK(g.carried()<now);CHECK(g.lying()==300);
  g.blast({0,0,30},160,600);calm(60*9);CHECK(g.carried()<30);CHECK(g.lying()==300);
  Grains old;old.set_life(5);rain(old,200,20,34);for(int i=0;i<60*20;++i) { const auto s=crate.now();old.step(1.0f/60,yard,{&s,1}); }CHECK(old.lying()==0);CHECK(old.carried()==0);
}
TEST_CASE("glass dice on a map's stairs and along its walls") {
  World w(64);w.load_map(fixture::room(20,false,false,true));w.finish();w.grains_offline();w.grains_view({400,0,60},0,20000,1);
  std::vector<Grain> some;for(int i=0;i<1500;++i)some.push_back({{397.0f+(i%50)*2,(i/50)*3.0f-45,82.0f+i%7},{(i%9)*14.0f-56,(i%5)*8.0f-16,-40},.2f});
  for(int i=0;i<400;++i)some.push_back({{1016,(i%100)*4.0f-200,100.0f+i%9*30},{20,(i%7)*6.0f-18,0},.2f}); // they drift against a wall, slowly
  w.grains_add(some);for(int i=0;i<60*13;++i)w.step(1.0/60);
  const auto s=w.stats();unsigned hang=0,out=0;
  for(const auto& p:w.grain_places()) {
    const bool on=p.x>=400 && p.x<488 && std::abs(p.y)<60;const float ground=on?64-8*std::floor((p.x-400)/11):0;hang+=p.z-ground>2.5f || p.z<ground-.1f;out+=p.x>1024;
  }
  std::printf("a map's stairs and wall: %u of 1900 lie, %u hang in the air, %u are behind the wall\n",s.grains_lying,hang,out);
  CHECK(s.grains_lying>=1898);CHECK(hang==0);CHECK(out==0);
}
TEST_CASE("glass grains what a step costs on a map") {
  World w(64);w.load_map(fixture::room(20,false,false,true));w.finish();w.grains_offline();w.grains_view({400,0,60},0,20000,1);w.set_interaction(true);w.set_collision_flags(31);
  std::vector<Grain> some;for(int i=0;i<2900;++i)some.push_back({{380.0f+(i%60)*2,(i/60)*2.4f-58,110.0f+i%9*3},{(i%9)*14.0f-56,(i%5)*8.0f-16,-40},.2f});
  w.grains_add(some);double all=0,most=0;int n=0;
  for(int i=0;i<180;++i) {
    std::vector<SceneBody> things;for(int k=0;k<20;++k) { SceneBody b;b.key=static_cast<std::uint32_t>(k+1);b.position={360.0f+(k%5)*40,-60.0f+(k/5)*40,12};b.half={9,9,12};b.mass=30;b.thing=b.key;things.push_back(b); }
    w.sync_bodies(things,1.0/60);w.step(1.0/60);const double ms=w.stats().grain_ms;all+=ms;most=std::max(most,ms);++n;
  }
  std::printf("2900 dice on a map's stairs among twenty things: %.3f ms a step, %.3f at most, %u on things\n",all/n,most,w.stats().grains_carried);
}
TEST_CASE("glass the looks of a model are met as they are turned and placed") {
  World w(64);w.load_map(fixture::room());w.finish();w.grains_offline();w.grains_view({0,0,60},0,20000,1);w.set_interaction(true);w.set_collision_flags(31);
  // Its shape is a box of 32 by 32 by 24, what one sees of it a tray that hangs four units lower, and no sides.
  const V3 a{-16,-16,8},b{16,-16,8},c{16,16,8},d{-16,16,8};CHECK(w.add_looks(3,{a,b,c,a,c,d}));CHECK(!w.add_looks(3,{a,b,c}));CHECK_THROWS_AS(w.add_looks(4,{a,b}),Error);CHECK_THROWS_AS(w.add_looks(5,{a,b,{0,0,9000}}),Error);
  std::vector<Grain> some;for(int i=0;i<300;++i)some.push_back({{(i%20)*1.0f-10,(i/20)*1.0f-7,40},{},.2f});w.grains_add(some);
  SceneBody s;s.key=7;s.position={0,0,12};s.half={16,16,12};s.mass=30;s.thing=41;s.looks=3;for(int i=0;i<60*7;++i) { w.sync_bodies({s},1.0/60);w.step(1.0/60); }
  unsigned on=0,wrong=0;for(const auto& p:w.grain_places())if(p.z>1.5f)(p.z>20 && p.z<22.5f?on:wrong)++;std::printf("a tray: %u on it, %u elsewhere\n",on,wrong);CHECK(on>220);CHECK(wrong==0);
  s.angles={0,0,20};for(int i=0;i<60*5;++i) { w.sync_bodies({s},1.0/60);w.step(1.0/60); }
  for(const auto& p:w.grain_places())if(p.z>1.5f) { const float along=std::hypot(p.x,p.y);CHECK(along<24);CHECK(std::abs(p.z-20)<9); }CHECK(w.stats().grains_lying==300);
}
TEST_CASE("glass what is thrown against the side one sees of a thing does not go through it") {
  World w(64);w.load_map(fixture::room());w.finish();w.grains_offline();w.grains_view({0,0,60},0,20000,1);w.set_interaction(true);w.set_collision_flags(31);
  std::vector<V3> panel;auto side=[&](V3 a,V3 b,V3 c,V3 d) { panel.insert(panel.end(),{a,b,c,a,c,d}); }; // a panel that stands upright, two units thick, forty high
  side({-1,-40,-20},{-1,40,-20},{-1,40,20},{-1,-40,20});side({1,-40,-20},{1,40,-20},{1,40,20},{1,-40,20});side({-1,-40,20},{1,-40,20},{1,40,20},{-1,40,20});CHECK(w.add_looks(3,panel));
  std::vector<Grain> some;for(int i=0;i<600;++i)some.push_back({{-40.0f+i%10,(i/10)*1.0f-30,6.0f+i%25},{260.0f+i%90,(i%7)*6.0f-18,40},.2f});w.grains_add(some);
  SceneBody s;s.key=7;s.position={0,0,20};s.half={1,40,20};s.mass=30;s.thing=41;s.looks=3;for(int i=0;i<60*8;++i) { w.sync_bodies({s},1.0/60);w.step(1.0/60); }
  unsigned through=0,before=0,over=0;for(const auto& p:w.grain_places())if(std::abs(p.y)<40)(p.z>35?over:p.x>0?through:before)++;
  std::printf("against a panel: %u lie before it, %u on it, %u behind it\n",before,over,through);CHECK(w.stats().grains_lying==600);CHECK(before>450);CHECK(through<40); // (a few fly over it)
}
TEST_CASE("glass a lift told by the game carries what lies on it") {
  World w(64);w.load_map(fixture::room());w.finish();w.grains_offline();w.grains_view({0,0,60},0,20000,1);w.set_interaction(true);w.set_collision_flags(31);
  std::vector<Grain> some;for(int i=0;i<300;++i)some.push_back({{(i%20)*1.0f-10,(i/20)*1.0f-7,40},{},.2f});w.grains_add(some);
  std::vector<Grains::Square> squares;GrainMesh moving;float z=12;auto tell=[&](std::uint32_t thing) { SceneBody b;b.key=7;b.position={0,0,z};b.half={16,16,12};b.mass=30;b.thing=thing;w.sync_bodies({b},1.0/60);w.step(1.0/60);w.grains_shown(squares,moving); };
  for(int i=0;i<60*8;++i)tell(41);const auto on=w.stats().grains_carried;CHECK(on>240);
  for(int i=0;i<90;++i) { z+=std::min(1.0f,i*.05f);tell(41); }for(int i=0;i<60;++i)tell(41);
  auto s=w.stats();std::printf("told by the game: %u carried up to %.0f\n",s.grains_carried,z);CHECK(s.grains_carried==on);CHECK(s.grains_awake==0);
  const std::uint32_t gone[]{41};w.sync_bodies({},1.0/60);w.grains_lost(gone);for(int i=0;i<60*6;++i)w.step(1.0/60);s=w.stats();CHECK(s.grains_carried==0);CHECK(s.grains_lying==300);
}
TEST_CASE("glass a ship that goes by costs no more than the glass there is") {
  Grains g;Yard yard;for(int i=0;i<200;++i)g.add({{(i%20)*2.0f,(i/20)*2.0f,3},{},.2f});run(g,yard,4);CHECK(g.lying()==200);
  Solid ship;ship.key=5;ship.mass=50000;ship.position={0,0,700};ship.velocity={40,0,0};ship.lo={-4000,-4000,300};ship.hi={4000,4000,1100};
  const std::vector<Plane> sides{{{1,0,0},4000},{{-1,0,0},4000},{{0,1,0},4000},{{0,-1,0},4000},{{0,0,1},400},{{0,0,-1},400}};ship.planes=sides;
  const std::vector<Solid> all(8,ship);const auto from=std::chrono::steady_clock::now();
  for(int i=0;i<600;++i)g.step(1.0f/60,yard,all); // ten seconds: half a minute of work on the code before
  CHECK(std::chrono::duration<double>(std::chrono::steady_clock::now()-from).count()<5);CHECK(g.lying()==200);
}
TEST_CASE("glass what lies grows old beside furniture that stands there") {
  World w(64);w.load_map(fixture::room());w.finish();w.grains_offline();w.grains_view({0,0,60},20,20000,1);w.set_interaction(true);w.set_collision_flags(31);
  std::vector<Grain> some;for(int i=0;i<300;++i)some.push_back({{(i%20)*2.0f,(i/20)*2.0f,4},{},.2f});w.grains_add(some);
  std::vector<Grains::Square> squares;GrainMesh moving;auto still=[&] { for(int i=0;i<900 && w.grains_busy();++i) { w.step(1.0/60);w.grains_shown(squares,moving); } };
  still();CHECK(w.stats().grains_lying==300);
  for(int i=0;i<16;++i) { w.sync_bodies({{7,{60,10,12},{},{12,12,12},{},30}},1.0/60);w.step(3);w.grains_shown(squares,moving);still(); }
  CHECK(w.stats().grains_lying==0);
}

TEST_CASE("glass grains never more than there is room for") {
  Grains g;Yard yard;for(int i=0;i<6000;++i)g.add({{i%50*.5f,i/50*.5f,1},{},.2f});
  CHECK(g.awake()==kMostAwake);g.set_most(1000);run(g,yard,12);CHECK(g.lying()<=1000);
  g.add({{std::nanf(""),0,0},{},.2f});g.add({{0,0,0},{},50});g.add({{0,0,0},{},.2f,GrainShape::Die,9});CHECK(g.awake()==0);
  g.clear();CHECK(g.lying()==0);Screen screen;screen.frame(g,2);CHECK(!g.busy());
}

TEST_CASE("glass grains what a step costs") {
  using clock=std::chrono::steady_clock;auto ms=[](auto d) { return std::chrono::duration<double,std::milli>(d).count(); };
  Grains g;Yard yard;Screen screen;for(int k=0;k<4;++k) { heap(g,3000,30);run(g,yard,3); }
  auto start=clock::now();screen.frame(g,10);const double whole=ms(clock::now()-start);
  const V3 half{2.2f,5,1.6f};const auto planes=box(half);double walk=0,draw=0;unsigned n=0,most=0;std::size_t corners=0;
  for(float t=0;t<1;t+=1.0f/60) {
    const auto s=solid(planes,half,{0,-34+t*68,1.5f},{0,96,0},7,true);
    start=clock::now();g.step(1.0f/60,yard,{&s,1});walk+=ms(clock::now()-start);
    start=clock::now();screen.frame(g);draw+=ms(clock::now()-start);++n;corners+=screen.corners;most=std::max(most,g.awake());
  }
  Grains fall;for(unsigned i=0;i<kMostAwake;++i)fall.add({{(i%64)*1.0f,static_cast<float>(i/64),20.0f+i%9},{},.2f});
  start=clock::now();for(int i=0;i<20;++i)fall.step(1.0f/60,yard,{});const double falling=ms(clock::now()-start)/20;
  start=clock::now();for(int i=0;i<20;++i)screen.frame(fall);const double shown=ms(clock::now()-start)/20;
  std::printf("%u lying: drawn once %.2f ms; a foot through them %.3f ms a step, %.3f to draw, %.0f KiB of corners a frame, %u awake at most; %u falling %.3f ms, %.3f to draw, %.0f KiB\n",
    g.lying(),whole,walk/n,draw/n,corners/double(n)*64/1024,most,fall.awake(),falling,shown,screen.corners*64/1024.0);
}

TEST_CASE("glass a pane of tempered glass is worked out in plates that fill it") {
  const std::vector<P2> pane{{-60,-66},{60,-66},{60,66},{-60,66}};Blow blow;blow.at={0,-20};blow.parts[0]={0,-20,9};blow.count=1;
  const auto a=crack(pane,blow,230,77),b=crack(pane,blow,230,77);
  REQUIRE(a.size()>150);CHECK(a.size()<=230);CHECK(b.size()==a.size());
  float sum=0,near=0,far=0;unsigned nears=0,fars=0,framed=0;
  for(std::size_t i=0;i<a.size();++i) {
    CHECK(a[i].outline.size()==a[i].beside.size());CHECK(a[i].area==b[i].area);sum+=a[i].area;
    if(a[i].gap<8) { near+=a[i].area;++nears; } else if(a[i].gap>50) { far+=a[i].area;++fars; }
    for(std::size_t e=0;e<a[i].beside.size();++e) {
      const int n=a[i].beside[e];if(n==kFrame) { ++framed;continue; }
      const auto& back=a[static_cast<std::size_t>(n)].beside;CHECK(std::find(back.begin(),back.end(),static_cast<int>(i))!=back.end()); // each knows the other
    }
  }
  CHECK(std::abs(sum-120*132)<30);CHECK(near/nears<far/fars*.8f);CHECK(framed>20);
  // A corner off: what is left and what is gone are the plate it was.
  auto p=a[5];const float before=p.area;const auto off=crumble(p,3);float gone=0;
  for(std::size_t i=0;i<off.size();++i) { const auto q=off[i],r=off[(i+1)%off.size()];gone+=(q.x*r.y-q.y*r.x)*.5f; }
  CHECK(off.size()>=3);CHECK(gone>before*.05f);CHECK(std::abs(gone+p.area-before)<.05f);
  GrainMesh faces,edge;draw_plate(p,.25f,7,faces,edge);
  CHECK(faces.vertices.size()>12);CHECK(edge.vertices.size()/4*2+2==faces.vertices.size());for(const auto i:faces.indices)CHECK(i<faces.vertices.size());CHECK(clockwise(faces,faces.indices,.01f));CHECK(clockwise(edge,edge.indices));
  CHECK(crack(std::vector<P2>{{0,0},{10,0}},blow,10,1).empty());CHECK(crack(std::vector<P2>{{0,0},{10,0},{2,2},{0,10}},blow,10,1).empty());
}
TEST_CASE("glass a pane of tempered glass comes down as dice") {
  World w(512);w.load_map(fixture::room());w.finish();w.grains_offline();w.grains_view({0,0,60},0,20000,1);
  SheetInfo info;info.outline={{-60,-66},{60,-66},{60,66},{-60,66}};info.origin={0,0,66.6f};info.angles={0,0,90};info.dice=6000;info.seed=5;
  info.blow.at={0,-20};info.blow.push={0,0,-1};info.blow.speed=420;info.blow.parts[0]={0,-20,9};info.blow.count=1;
  REQUIRE(w.sheet(info));w.step(1.0/60);
  const auto all=w.plates();CHECK(all>150);CHECK(w.stats().live==all);CHECK(w.poses().empty()); // nobody is told of them
  std::unordered_map<std::uint64_t,std::array<float,12>> seen;std::size_t most=0;float widest=0;double worst=0;unsigned dice=0,late=0;int gone=-1;
  for(int i=0;i<330;++i) {
    if(i)w.step(1.0/60);
    for(const auto& p:w.take_plates()) {
      if(p.gone)seen.erase(p.key);else { CHECK((seen.contains(p.key) || p.changed));if(p.changed)CHECK(!p.faces.indices.empty());seen[p.key]=p.place;widest=std::max(widest,std::abs(p.place[7])); }
    }
    most=std::max(most,seen.size());const auto s=w.stats();worst=std::max(worst,s.step_ms+s.grain_ms);dice=s.grains_lying+s.grains_awake;
    if(gone<0 && !w.plates())gone=i;
    if(i==100)late=w.plates();
  }
  std::printf("a sheet of %u plates: %zu shown at once, dice from the last after %d steps, %u dice, at most %.0f from its plane, worst step %.2f ms\n",all,most,gone,dice,widest,worst);
  CHECK(most>all*3/4);CHECK(seen.empty());CHECK(gone>30);CHECK(gone<300);CHECK(late<all/20); // a clump or two stay up a while
  CHECK(dice>4200);CHECK(widest>30);CHECK(w.stats().live==0);
  // Bullets, a blow, a blast and a crate into one that comes down: its plates are nobody's pieces, whatever strikes them.
  info.seed=21;REQUIRE(w.sheet(info));w.set_interaction(true);
  for(int i=0;i<40;++i) {
    w.step(1.0/60);CHECK(w.poses().empty());CHECK(w.take_damage().empty());
    if(i==3)for(int k=0;k<6;++k)w.ray({-40.0f+k*15,-60,40.0f+k*8},{-40.0f+k*15,60,40.0f+k*8},900000,300);
    if(i==8)w.melee({20,-60,60},{20,60,60},400000,250,6);
    if(i==12)w.impulse({0,-20,60},200,900);
    if(i>=16)w.sync_bodies({{7,{-60.0f+(i-16)*8,-2,40},{},{12,12,12},{480,0,0},60}},1.0/60);
  }
  CHECK(w.poses().empty());w.set_interaction(false);w.clear();
  // Somebody runs into one that still stands: it goes at once. And more than there is room for is refused.
  info.blow.sharp=true;info.blow.count=0;info.seed=9;for(unsigned i=0;i<kMaxSheets;++i)CHECK(w.sheet(info));CHECK(!w.sheet(info));w.clear();CHECK(w.plates()==0);CHECK(w.stats().grains_lying==0);
  // A blast in a street: forty windows, one a step. All of them come down, and nothing of them is left hanging.
  double slow=0;unsigned up=0;info.blow.sharp=false;
  for(int i=0;i<400;++i) {
    if(i<40) { info.origin={0,(i-20)*7.0f,66};info.seed=100+i;CHECK(w.sheet(info)); }
    const auto from=std::chrono::steady_clock::now();w.step(1.0/60);
    slow=std::max(slow,std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-from).count());up=std::max(up,w.plates());
  }
  CHECK(w.plates()==0);CHECK(up<2048);CHECK(w.stats().grains_lying>8000);w.clear();
  std::printf("a street of forty windows: at most %u plates, worst step %.2f ms\n",up,slow);
}
