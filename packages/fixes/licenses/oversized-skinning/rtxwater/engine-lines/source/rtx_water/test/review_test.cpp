// SPDX-License-Identifier: GPL-2.0-only
#include "../matrix_input.h"
#include "../queue_arena.h"
#include <array>
#include <cassert>
#include <cstdio>
#include <limits>

int main() {
    using namespace WaterArena;
    std::array<Node,6> nodes{};
    const uintptr_t first = reinterpret_cast<uintptr_t>(nodes.data());
    auto validate = [&](const Header* h){ return Inspect(*h, first, sizeof(nodes)); };
    Header live{nullptr,nullptr,nodes.data()};
    int moves = 0;
    auto job = [&]() -> void* { ++moves; return &moves; };
    assert(Append(&live,validate,job) && moves==1 && live.head==&nodes[0] && live.tail==&nodes[0]);
    assert(Append(&live,validate,job) && moves==2 && live.head->next==&nodes[1]);
    auto reject = [&](Header h) {
        const auto snapshot=h;const auto data=nodes;
        assert(!Append(&h,validate,job) && moves==2);
        assert(!std::memcmp(&snapshot,&h,sizeof(h)) && !std::memcmp(data.data(),nodes.data(),sizeof(nodes)));
    };
    reject({nullptr,nullptr,live.cursor});reject({nullptr,live.tail,live.cursor});reject({live.head,nullptr,live.cursor});
    reject({live.head,nodes.data()+5,live.cursor});reject({live.tail,live.head,live.cursor});
    reject({live.head,live.tail,reinterpret_cast<Node*>(first+1)});
    reject({reinterpret_cast<Node*>(first+1),live.tail,live.cursor});
    nodes[1].next=&nodes[0];reject(live);nodes[1].next=nullptr;
    nodes[0].next=nullptr;reject(live);nodes[0].next=&nodes[1];
    Header full{live.head,live.tail,nodes.data()+nodes.size()};
    assert(Append(&full,validate,job) && moves==2);

    size_t visits=1; SurfaceLimits::Bounds bounds{};
    assert(SurfaceLimits::TileBounds(-64,0,0,64,bounds,visits) && !visits && bounds.x0==-1 && bounds.x1==-1);
    assert(!SurfaceLimits::TileBounds(0,0,64,64,bounds,visits));
    visits=5;
    assert(!SurfaceLimits::TileBounds(65537,0,65538,1,bounds,visits) && visits==5);
    assert(!SurfaceLimits::InRange(std::numeric_limits<double>::quiet_NaN(),-1,1));
    assert(!SurfaceLimits::InRange(std::numeric_limits<double>::infinity(),-1,1));
    assert(!SurfaceLimits::Spend(visits,6) && visits==5);

    struct Wrapper { float* pointer; unsigned char tag; unsigned char pad[7]; float data[16]; };
    Wrapper u{nullptr,29,{}, {1,2,3,19, 4,5,6,-11, 7,8,10,13, 0,0,0,1}};
    u.pointer=u.data;
    struct M {float m[3][4];} m{};
    assert(WaterMatrix::Read(&u,sizeof(u),m));
    const float expected[3]={33,21,66}; // M * (1,2,3,1)
    for(int i=0;i<3;++i) assert(m.m[i][0]+2*m.m[i][1]+3*m.m[i][2]+m.m[i][3]==expected[i]);
    assert(!WaterMatrix::Read(&u,64,m));u.tag=0;assert(!WaterMatrix::Read(&u,sizeof(u),m));
    u.tag=29;u.pointer=nullptr;assert(!WaterMatrix::Read(&u,sizeof(u),m));
    std::puts("PASS Water surface, queue and matrix");
}

