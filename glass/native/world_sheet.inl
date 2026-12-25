  // Part of World::Impl (world.cpp): sheets of tempered glass on their way down (ADR 0568). A plate stands, a body that does not move, until its
  // sheet lets it go: from the blow outwards. Then it hangs by the edges it shares with its neighbours, and in its frame, until those give way;
  // tumbles, loses its corners, and is dice when it meets something. All of it on the thread of the steps.
  struct Hanging {
    Plate shape;std::uint32_t id=0;           // of its body; 0 once it is dice
    std::uint64_t key=0;
    float comes=0,lets=0;                     // of its sheet's age: the web has reached it; nothing but its seams holds it
    float worn=0,tough=0,fuse=0,next=0;       // seconds it leaned on something and how many it bears; until it comes apart, and loses a corner, in the air
    unsigned losses=0;
    bool seen=false,changed=true,loose=false,free=false; // free: it hangs on nothing any more
    V3 was;                                   // how it moved before this step
  };
  struct Front {
    SheetInfo info;std::vector<Hanging> plates;JPH::Quat turn=JPH::Quat::sIdentity();
    V3 up;                                    // the world's up in the pane's own axes
    float age=0,each=0;                       // each: dice for a square unit
    unsigned alive=0;
  };
  void raise(SheetInfo info) {
    float area=0;for(std::size_t i=0;i<info.outline.size();++i) { const auto a=info.outline[i],b=info.outline[(i+1)%info.outline.size()];area+=(a.x*b.y-a.y*b.x)*.5f; }
    if(area<0) { std::reverse(info.outline.begin(),info.outline.end());area=-area; }
    unsigned there=0;for(const auto& f:fronts)there+=f->alive;
    const auto wanted=std::clamp(static_cast<unsigned>(area/68),6u,there<700?300u-there*2/5:there<1200?24u:10u);
    auto f=std::make_unique<Front>();f->turn=rotation(info.angles);f->up=vec(f->turn.Conjugated()*JPH::Vec3(0,0,1),1);
    auto plates=crack(info.outline,info.blow,wanted,info.seed);if(plates.empty())return;
    f->each=static_cast<float>(info.dice)/std::max(1.0f,area);
    const float stands=info.blow.sharp?.10f+.18f*share(info.seed,3):.02f+.05f*share(info.seed,3);
    auto& bi=physics->GetBodyInterfaceNoLock();f->plates.resize(plates.size());
    for(std::size_t i=0;i<plates.size();++i) {
      auto& h=f->plates[i];h.shape=std::move(plates[i]);h.key=next_plate++;const auto& p=h.shape;
      if(p.outline.size()<3 || p.area<.5f || free.empty() || ids.size()>=capacity)continue;
      const auto r=[&](unsigned salt) { return share(h.key,salt); };
      h.comes=p.gap/2300;h.lets=p.gap<=6 && !info.blow.sharp?0:std::max(h.comes,std::min(.7f,stands+p.gap*.0022f+r(4)*.07f));
      h.tough=.03f+r(5)*.24f;
      float x=0,y=0;for(const auto q:p.outline) { x=std::max(x,std::abs(q.x-p.middle.x));y=std::max(y,std::abs(q.y-p.middle.y)); }
      JPH::BoxShapeSettings box(JPH::Vec3(std::max(.3f,x*.8f)*kMetres,std::max(.3f,y*.8f)*kMetres,std::max(.1f,info.thickness*.5f)*kMetres),0);box.SetDensity(2500);
      const auto made=box.Create();if(made.HasError())continue;
      const auto at=info.origin+vec(f->turn*jvec({p.middle.x,p.middle.y,0}));
      h.id=create(made.Get(),at,info.angles,{},{},4);auto& piece=*find(h.id);
      unqueue(ids.at(h.id));piece.front=f.get();piece.plate=static_cast<unsigned>(i);piece.splittable=false;
      bi.SetMotionType(piece.body,JPH::EMotionType::Static,JPH::EActivation::DontActivate);
      bi.SetObjectLayer(piece.body,2); // the plates of a sheet pass through one another: their seams keep them apart
      ++f->alive;
    }
    f->info=std::move(info);if(f->alive)fronts.push_back(std::move(f));
  }
  void seam(Front& f,Hanging& h,std::size_t edge) {
    if(joints.size()>=kMaxSeams)return;
    const auto a=h.shape.outline[edge],b=h.shape.outline[(edge+1)%h.shape.outline.size()];const int other=h.shape.beside[edge];
    const P2 half{(a.x+b.x)*.5f,(a.y+b.y)*.5f};const float l=std::hypot(b.x-a.x,b.y-a.y);if(l<1)return;
    Hanging* n=other>=0?&f.plates[static_cast<std::size_t>(other)]:nullptr;
    if(n && (!n->id || n->loose))return; // it is gone, or made this seam when it was let go
    const auto r=[&](unsigned salt) { return share(h.key*31+edge,salt); };
    float seconds=.16f+r(1)*r(1)*.95f,force=(160+r(2)*560)*std::min(1.5f,l/7);
    if(!n) { // it hangs by its upper edge longest; the lower one stands on the sill and bears nothing
      const float high=(half.x-h.shape.middle.x)*f.up.x+(half.y-h.shape.middle.y)*f.up.y;
      if(high<-1)return;
      seconds=high<1?.04f+r(1)*.28f:.08f+r(1)*.5f;force=250+r(2)*700;
      if(high>1 && r(3)<.14f) { seconds=1.1f+r(1)*2.8f;force=4000; } // a clump that stays up there, swings, and comes down when all is quiet
    }
    const auto& locks=physics->GetBodyLockInterfaceNoLock();
    auto* first=locks.TryGetBody(find(h.id)->body);auto* second=n?locks.TryGetBody(find(n->id)->body):&JPH::Body::sFixedToWorld;
    JPH::HingeConstraintSettings s;s.mSpace=JPH::EConstraintSpace::LocalToBodyCOM;
    const JPH::Vec3 axis=JPH::Vec3(b.x-a.x,b.y-a.y,0).Normalized(),side(0,0,1);
    s.mPoint1=jvec({half.x-h.shape.middle.x,half.y-h.shape.middle.y,0});s.mHingeAxis1=axis;s.mNormalAxis1=side;
    if(n) { s.mPoint2=jvec({half.x-n->shape.middle.x,half.y-n->shape.middle.y,0});s.mHingeAxis2=axis;s.mNormalAxis2=side; }
    else { s.mPoint2=jvec(f.info.origin)+f.turn*jvec({half.x,half.y,0});s.mHingeAxis2=f.turn*axis;s.mNormalAxis2=f.turn*side; }
    s.mMaxFrictionTorque=.5f;s.mNumVelocityStepsOverride=4;s.mNumPositionStepsOverride=1;
    JPH::Ref<JPH::HingeConstraint> hinge=static_cast<JPH::HingeConstraint*>(s.Create(*first,*second));
    physics->AddConstraint(hinge);
    joints.push_back({hinge,h.id,n?n->id:0,seconds,force,{a.x-h.shape.middle.x,a.y-h.shape.middle.y,0},{b.x-h.shape.middle.x,b.y-h.shape.middle.y,0}});
  }
  void let_go(Front& f,Hanging& h) {
    const auto& blow=f.info.blow;const auto r=[&](unsigned salt) { return share(h.key,salt)*2-1; };
    // What came through takes the plates it met with it, fanned out; the sheet bulges after it; the rest leans out and comes down.
    const float near=std::max(0.0f,1-h.shape.gap/(blow.sharp?24.0f:blow.count?32.0f:64.0f)),forward=blow.speed*near*near*(1+.15f*r(20));
    P2 away{h.shape.middle.x-blow.at.x,h.shape.middle.y-blow.at.y};
    for(unsigned i=0;i<blow.count;++i)if(const P2 d{h.shape.middle.x-blow.parts[i][0],h.shape.middle.y-blow.parts[i][1]};std::hypot(d.x,d.y)-blow.parts[i][2]<=h.shape.gap+.1f)away=d;
    const float l=std::max(1.0f,std::hypot(away.x,away.y)),aside=forward*(.35f+.1f*r(21));
    const float bulge=(blow.sharp?18.0f:75.0f)*std::exp(-h.shape.gap*h.shape.gap/1500)+13+8*r(22);
    const V3 v=blow.push*forward+V3{away.x/l*aside,away.y/l*aside,(blow.push.z<0?-1.0f:1.0f)*bulge};
    auto& piece=*find(h.id);auto& bi=physics->GetBodyInterfaceNoLock();
    bi.SetMotionType(piece.body,JPH::EMotionType::Dynamic,JPH::EActivation::Activate);piece.asleep=false;
    bi.SetLinearAndAngularVelocity(piece.body,f.turn*jvec(v),f.turn*JPH::Vec3(r(23),r(24),r(25)*.6f)*(.7f+7*near));
    h.loose=true;
    if(h.shape.gap<=6 && !blow.sharp) { h.free=true;h.next=.05f+share(h.key,26)*.2f;if(share(h.key,27)<.45f)h.fuse=.12f+share(h.key,28)*.4f; } // struck out of its sheet
    else for(std::size_t i=0;i<h.shape.outline.size();++i)seam(f,h,i);
  }
  // Nothing holds a plate any more: it tumbles, and many come apart before they are down.
  void tumble(std::uint32_t id) {
    auto* p=find(id);if(!p || !p->front)return;
    auto& h=p->front->plates[p->plate];if(!h.loose || h.free)return;
    for(const auto& j:joints)if(j.a==id || j.b==id)return;
    const auto r=[&](unsigned salt) { return share(h.key,salt)*2-1; };h.free=true;
    physics->GetBodyInterfaceNoLock().AddLinearAndAngularVelocity(p->body,jvec({r(1)*22,r(2)*22,r(3)*14}),JPH::Vec3(r(4),r(5),r(6))*3.4f);
    h.next=.03f+share(h.key,7)*.2f;if(share(h.key,8)<.4f)h.fuse=.05f+share(h.key,9)*.45f;
  }
  void spill(const Front& f,std::span<const P2> poly,const Hanging& h,V3 v,V3 spin,float apart) { // that much of a plate is dice from here on
    float area=0;Hull local;local.reserve(poly.size());
    for(std::size_t i=0;i<poly.size();++i) { const auto a=poly[i],b=poly[(i+1)%poly.size()];area+=(a.x*b.y-a.y*b.x)*.5f;local.push_back({a.x-h.shape.middle.x,a.y-h.shape.middle.y,0}); }
    const auto* body=physics->GetBodyLockInterfaceNoLock().TryGetBody(find(h.id)->body);const auto q=body->GetRotation();
    const auto count=static_cast<unsigned>(area*f.each+share(h.key,30+h.losses));
    if(count)grains.shatter(local,vec(body->GetPosition()),{q.GetX(),q.GetY(),q.GetZ(),q.GetW()},v,spin,count,apart,f.info.swell);
  }
  void hang(float dt) {
    for(auto& info:coming)raise(std::move(info));
    coming.clear();if(fronts.empty())return;
    const auto& locks=physics->GetBodyLockInterfaceNoLock();
    for(auto& f:fronts) {
      f->age+=dt;
      for(auto& h:f->plates)if(h.id) {
        auto& p=*find(h.id);
        if(p.burst.load(std::memory_order_relaxed) && !h.loose)h.lets=0; // somebody ran into what still stood
        if(!h.loose) { if(f->age<h.lets)continue;let_go(*f,h); }
        h.was=vec(locks.TryGetBody(p.body)->GetLinearVelocity());
        if(p.touched.exchange(false,std::memory_order_relaxed) && (h.worn+=dt)>h.tough)p.burst=true;
        if((h.free && h.fuse>0 && (h.fuse-=dt)<=0) || f->age>12)p.burst=true; // (or it fell out of the map)
        if(h.free && !p.burst && (h.next-=dt)<=0 && grains.awake()<kMostAwake*3/4) { // a corner of it is loose
          h.next=.04f+share(h.key,40+h.losses)*.11f;const auto* body=locks.TryGetBody(p.body);const Plate before=h.shape;
          auto off=crumble(h.shape,static_cast<std::uint32_t>(h.key)*7+h.losses);
          if(off.empty())p.burst=true;
          else {
            const P2 to=h.shape.middle;h.shape.middle=before.middle; // its body stays about the place it had
            spill(*f,off,h,h.was,vec(body->GetAngularVelocity(),1),14);h.changed=true;++h.losses;
            if(std::hypot(to.x-before.middle.x,to.y-before.middle.y)>6 || h.shape.area<16)p.burst=true;
          }
        }
      }
    }
    for(std::size_t i=joints.size();i-->0;) { // seams give way by their time or their load
      auto& j=joints[i];j.left-=dt;
      if(j.left>0 && j.hinge->GetTotalLambdaPosition().Length()<=j.force*dt)continue;
      if(const auto* p=find(j.a);p && grains.awake()<kMostAwake/2) { // where a sheet tears a few dice drop out
        const auto* b=locks.TryGetBody(p->body);const auto drift=vec(b->GetLinearVelocity());
        const auto n=static_cast<unsigned>((j.to-j.from).length()*.45f);
        for(unsigned k=0;k<n;++k) {
          const auto r=[&](unsigned salt) { return share(j.a*17ull+k,salt); };Grain g;
          g.position=vec(b->GetWorldTransform()*jvec(j.from+(j.to-j.from)*r(1)));g.velocity=drift*.8f+V3{r(2)*40-20,r(3)*40-20,r(4)*30};g.size=(.14f+.12f*r(5))*p->front->info.swell;grains.add(g);
        }
      }
      const auto a=j.a,b=j.b;unhinge(i);tumble(a);if(b)tumble(b);
    }
  }
  std::vector<std::uint32_t> beside; // reused
  // After a step: which are dice now, and where the others are.
  void show_plates() {
    const auto& locks=physics->GetBodyLockInterfaceNoLock();const auto alpha=static_cast<float>(accumulator*60);
    for(std::size_t i=fronts.size();i-->0;) {
      auto& f=*fronts[i];
      for(auto& h:f.plates)if(h.id) {
        const auto slot=ids.at(h.id);auto& p=pieces[slot];
        if(h.loose && (p.burst.load(std::memory_order_relaxed) || p.asleep)) {
          const auto* body=locks.TryGetBody(p.body);const auto now=vec(body->GetLinearVelocity());
          const auto v=h.was.length()>now.length()?h.was:now; // the speed it came down with, not the one the floor left it
          spill(f,h.shape.outline,h,v*.92f,vec(body->GetAngularVelocity(),1),16+v.length()*.10f);
          if(f.age>1.2f && v.length()>90)grains.tell(vec(body->GetPosition()),h.shape.area*f.each); // heard by itself: the crash is over
          beside.clear();for(const auto& j:joints)if(j.a==h.id || j.b==h.id)beside.push_back(j.a==h.id?j.b:j.a);
          h.id=0;--f.alive;drop(slot);
          for(const auto n:beside)if(n)tumble(n);
          if(h.seen)shown.push_back({h.key,f.info.tint,true});
          continue;
        }
        if(!h.seen && f.age<h.comes)continue;
        if(h.seen && !h.loose && !h.changed)continue;
        PlateShown out;out.key=h.key;out.tint=f.info.tint;out.changed=h.changed || !h.seen;
        if(out.changed)draw_plate(h.shape,f.info.drawn,static_cast<std::uint32_t>(h.key),out.faces,out.edge);
        const auto at=vec(h.loose?p.previous+(p.current-p.previous)*alpha:p.current);const auto m=JPH::Mat44::sRotation(h.loose?p.before.SLERP(p.after,alpha):p.after);
        for(unsigned r=0;r<3;++r) { for(unsigned c=0;c<3;++c)out.place[r*4+c]=m(r,c);out.place[r*4+3]=r==0?at.x:r==1?at.y:at.z; }
        h.seen=true;h.changed=false;shown.push_back(std::move(out));
      }
      if(!f.alive)fronts.erase(fronts.begin()+static_cast<std::ptrdiff_t>(i));
    }
    if(grains_drawn) { view.show(shown);shown.clear(); }
  }
