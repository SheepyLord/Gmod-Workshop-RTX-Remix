#include "sheet.h"

namespace nl::glass {
namespace {
float hashed(std::uint32_t x,std::uint32_t salt) { // 0 to 1
  std::uint32_t h=x*2654435761u+salt*2246822519u;h^=h>>15;h*=3266489917u;h^=h>>13;h*=668265263u;h^=h>>16;return static_cast<float>(h&0xffffff)/16777216;
}
float lattice(int x,int y,std::uint32_t salt) { return hashed(static_cast<std::uint32_t>(x)*73856093u^static_cast<std::uint32_t>(y)*19349663u,salt)*2-1; }
float noise(float x,float y,std::uint32_t salt) { // smooth, -1 to 1
  const float fx=std::floor(x),fy=std::floor(y);const int ix=static_cast<int>(fx),iy=static_cast<int>(fy);
  float u=x-fx,v=y-fy;u=u*u*(3-2*u);v=v*v*(3-2*v);
  const float a=lattice(ix,iy,salt),b=lattice(ix+1,iy,salt),c=lattice(ix,iy+1,salt),d=lattice(ix+1,iy+1,salt);
  return a+(b-a)*u+(c-a)*v+(a-b-c+d)*u*v;
}
float area_of(std::span<const P2> p) { float a=0;for(std::size_t i=0;i<p.size();++i) { const auto q=p[(i+1)%p.size()];a+=p[i].x*q.y-p[i].y*q.x; }return a*.5f; }
void measure(Plate& p) {
  float a=0,x=0,y=0;const P2 o=p.outline.front();
  for(std::size_t i=0;i<p.outline.size();++i) {
    const auto q=p.outline[i],r=p.outline[(i+1)%p.outline.size()];
    const float w=(q.x-o.x)*(r.y-o.y)-(q.y-o.y)*(r.x-o.x);a+=w;x+=(q.x+r.x+o.x)*w;y+=(q.y+r.y+o.y)*w;
  }
  p.area=a*.5f;p.middle=a>1e-6f?P2{x/(3*a),y/(3*a)}:o;
}
// Keeps what lies where nx*x+ny*y<=d; the new edge gets the name given.
void cut(Plate& p,float nx,float ny,float d,int name) {
  std::vector<P2> out;std::vector<int> beside;const auto n=p.outline.size();
  for(std::size_t i=0;i<n;++i) {
    const auto a=p.outline[i],b=p.outline[(i+1)%n];const float s=nx*a.x+ny*a.y-d,t=nx*b.x+ny*b.y-d;
    if(s<=0) { out.push_back(a);beside.push_back(p.beside[i]); }
    if((s<0 && t>0) || (s>0 && t<0)) {
      const float k=s/(s-t);out.push_back({a.x+(b.x-a.x)*k,a.y+(b.y-a.y)*k});beside.push_back(s<0?name:p.beside[i]);
    } else if(s==0 && t>0 && !beside.empty())beside.back()=name;
  }
  p.outline.swap(out);p.beside.swap(beside);
}
float from_blow(const Blow& blow,P2 at) {
  float gap=std::hypot(at.x-blow.at.x,at.y-blow.at.y);
  for(unsigned i=0;i<blow.count;++i)gap=std::min(gap,std::max(0.0f,std::hypot(at.x-blow.parts[i][0],at.y-blow.parts[i][1])-blow.parts[i][2]));
  return gap;
}
}
std::vector<Plate> crack(std::span<const P2> outline,const Blow& blow,unsigned wanted,std::uint32_t seed) {
  std::vector<Plate> plates;const auto n=outline.size();
  if(n<3 || n>64)return plates;
  for(std::size_t i=0;i<n;++i) {
    const auto a=outline[i],b=outline[(i+1)%n],c=outline[(i+2)%n];
    if(!(std::abs(a.x)<=2048 && std::abs(a.y)<=2048) || (b.x-a.x)*(c.y-b.y)-(b.y-a.y)*(c.x-b.x)<-1e-2f)return plates;
  }
  const float area=area_of(outline);if(!(area>4))return plates;
  float x0=1e9f,y0=1e9f,x1=-1e9f,y1=-1e9f;
  for(const auto p:outline) { x0=std::min(x0,p.x);y0=std::min(y0,p.y);x1=std::max(x1,p.x);y1=std::max(y1,p.y); }
  wanted=std::clamp(wanted,1u,kMostPlates);
  auto inside=[&](P2 p) { for(std::size_t i=0;i<n;++i) { const auto a=outline[i],b=outline[(i+1)%n];if((b.x-a.x)*(p.y-a.y)-(b.y-a.y)*(p.x-a.x)<0)return false; }return true; };
  // Places as far from one another as that many ask for, closer by the blow; each takes what is nearest to it.
  std::vector<P2> sites;const float apart=std::sqrt(area/static_cast<float>(wanted))*.86f;
  const float fine=std::min(apart*.62f,6.6f),coarse=apart*1.24f,reach=std::max(45.0f,std::sqrt(area)*.35f); // the front of a shop: clumps by the blow all the same
  for(unsigned i=0;i<wanted*24 && sites.size()<wanted;++i) {
    const P2 p{x0+(x1-x0)*hashed(i+1,seed),y0+(y1-y0)*hashed(i+1,seed+77)};if(!inside(p))continue;
    const float room=(fine+(coarse-fine)*std::min(1.0f,from_blow(blow,p)/reach))*(i<wanted*12?1:.75f);bool free=true;
    for(const auto q:sites)if(std::hypot(p.x-q.x,p.y-q.y)<room) { free=false;break; }
    if(free)sites.push_back(p);
  }
  if(sites.empty())sites.push_back(outline[0]);
  for(std::size_t i=0;i<sites.size();++i) {
    Plate p;p.outline.assign(outline.begin(),outline.end());p.beside.assign(n,kFrame);const P2 s=sites[i];
    float far=1e9f;
    for(std::size_t j=0;j<sites.size() && p.outline.size()>=3;++j) {
      const float dx=sites[j].x-s.x,dy=sites[j].y-s.y,l=std::hypot(dx,dy);if(i==j || l>2*far)continue;
      cut(p,dx/l,dy/l,(dx*(s.x+sites[j].x)+dy*(s.y+sites[j].y))*.5f/l,static_cast<int>(j));
      far=0;for(const auto q:p.outline)far=std::max(far,std::hypot(q.x-s.x,q.y-s.y));
    }
    if(p.outline.size()>=3)measure(p);
    p.gap=from_blow(blow,p.middle);plates.push_back(std::move(p)); // kept even when it is nothing: its neighbours know it by its number
  }
  return plates;
}
std::vector<P2> crumble(Plate& plate,std::uint32_t seed) {
  if(plate.area<14 || plate.outline.size()<3)return {};
  const float turn=hashed(seed,1)*6.2832f,nx=std::cos(turn),ny=std::sin(turn);float lo=1e9f,hi=-1e9f;
  for(const auto p:plate.outline) { const float v=p.x*nx+p.y*ny;lo=std::min(lo,v);hi=std::max(hi,v); }
  const float at=hi-(hi-lo)*(.24f+.2f*hashed(seed,2));
  Plate off=plate;cut(off,-nx,-ny,-at,kFrame);cut(plate,nx,ny,at,kFrame);
  if(plate.outline.size()>=3)measure(plate);
  return off.outline.size()>=3?std::move(off.outline):std::vector<P2>{};
}
void draw_plate(const Plate& plate,float half,std::uint32_t seed,GrainMesh& faces,GrainMesh& edge) {
  faces.clear();edge.clear();const auto n=plate.outline.size();if(n<3)return;
  std::vector<P2> line;line.reserve(64);
  for(std::size_t i=0;i<n;++i) {
    const auto a=plate.outline[i],b=plate.outline[(i+1)%n];const float l=std::hypot(b.x-a.x,b.y-a.y);
    const auto parts=std::max(1u,static_cast<unsigned>(l/.8f+.5f));
    for(unsigned k=0;k<parts;++k) {
      const float t=static_cast<float>(k)/parts,x=a.x+(b.x-a.x)*t,y=a.y+(b.y-a.y)*t;
      line.push_back({x+noise(x*1.7f,y*1.7f,11)*.36f,y+noise(x*1.7f,y*1.7f,12)*.36f});
    }
  }
  auto put=[](GrainMesh& m,V3 p,V3 normal,float u,float v) {
    GrainVertex g;g.position[0]=g.previous[0]=p.x;g.position[1]=g.previous[1]=p.y;g.position[2]=g.previous[2]=p.z;
    g.normal[0]=normal.x;g.normal[1]=normal.y;g.normal[2]=normal.z;g.texcoord[0]=u;g.texcoord[1]=v;m.vertices.push_back(g);
  };
  const auto count=static_cast<std::uint32_t>(line.size());
  const float turn=hashed(seed,21)*6.2832f,co=std::cos(turn)/24,si=std::sin(turn)/24,u0=hashed(seed,22),v0=hashed(seed,23);
  for(const float side:{1.0f,-1.0f}) {
    const auto first=static_cast<std::uint32_t>(faces.vertices.size());
    auto corner=[&](P2 p) { put(faces,{p.x-plate.middle.x,p.y-plate.middle.y,half*side},{0,0,side},u0+p.x*co-p.y*si,v0+(p.x*si+p.y*co)*side); };
    corner(plate.middle);for(const auto p:line)corner(p);
    for(std::uint32_t i=0;i<count;++i) {
      const auto a=first+1+i,b=first+1+(i+1)%count;
      faces.indices.insert(faces.indices.end(),{first,side>0?b:a,side>0?a:b}); // clockwise seen from outside, as the path tracer wants a front
    }
  }
  for(std::uint32_t i=0;i<count;++i) { // a die looks out of it every eight tenths of a unit
    const auto a=line[i],b=line[(i+1)%count];const float l=std::max(1e-4f,std::hypot(b.x-a.x,b.y-a.y));const V3 out{(b.y-a.y)/l,(a.x-b.x)/l,0};
    const auto own=static_cast<std::uint32_t>(static_cast<int>(std::floor(a.x*8))*7919+static_cast<int>(std::floor(a.y*8))*104729);
    const float left=std::floor(hashed(own,3)*4)*.25f+.06f,row=hashed(own,4)<.35f?.5f:hashed(own,5)<.5f?.125f:.875f;
    const auto first=static_cast<std::uint32_t>(edge.vertices.size());
    put(edge,{a.x-plate.middle.x,a.y-plate.middle.y,-half},out,left,row-.05f);put(edge,{b.x-plate.middle.x,b.y-plate.middle.y,-half},out,left+.13f,row-.05f);
    put(edge,{b.x-plate.middle.x,b.y-plate.middle.y,half},out,left+.13f,row+.05f);put(edge,{a.x-plate.middle.x,a.y-plate.middle.y,half},out,left,row+.05f);
    for(auto k:{0u,2u,1u,0u,3u,2u})edge.indices.push_back(first+k);
  }
}
}
