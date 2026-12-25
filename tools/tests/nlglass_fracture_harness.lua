-- MIT. Pure LuaJIT acceptance of the real shared fracture. No GMod globals are defined.
local F=dofile(arg[1].."/nlglass/fracture.lua")
local function check(v,msg) assert(v,msg) end
local function near(a,b,t,msg) assert(math.abs(a-b)<t,(msg or "near")..": "..a.." vs "..b) end
local function encode(t)
    if type(t)~="table" then return type(t)=="number" and string.format("%.12g",t) or tostring(t) end
    local keys={} for k in pairs(t) do keys[#keys+1]=k end
    table.sort(keys,function(a,b) return tostring(a)<tostring(b) end)
    local out={"{"} for _,k in ipairs(keys) do out[#out+1]=tostring(k).."="..encode(t[k]).."," end
    out[#out+1]="}" return table.concat(out)
end
local function definition(kind)
    return {outline={{-48,-32},{48,-32},{48,32},{-48,32}},thickness=1,strength=1,
        kind=kind or "annealed",piece_size=8,velocity_transfer=1}
end
local function hit(x,y,energy,seed)
    return {x=x or 0,y=y or 0,energy=energy or 180000,seed=seed or 171,kind="sharp",dx=0,dy=0,dz=1}
end
local function copy(s)
    return F.Restore(s.def,s.impacts,s.damage,s.revision,s.all,s.cells,s.pending,s.retiredEnergy,s.groups,s.nextCellID)
end
-- The cracks one sees (shape.lua, the client's): pairs of points.
local function cracks(s)
    local S=dofile(arg[1].."/nlglass/shape.lua")
    if #s.impacts==0 or #s.cells<2 then return {} end
    local px,py,list=S.Network(S.Field(1,s.def.outline,s.impacts),s.cells,S.Reach(s.impacts,s.def.piece_size),s.impacts)
    local out={} for i,c in ipairs(list) do out[i]={{px[c[1]],py[c[1]]},{px[c[2]],py[c[2]]}} end
    return out
end
local mode=arg[2]
if mode=="determinism" then
    math.random=function() error("global random used") end
    math.sin=function() error("libm sin used") end math.cos=math.sin math.sqrt=math.sin
    local a,b=F.New(definition()),F.New(definition())
    local pieces
    for i=1,3 do
        local h=hit(3,-2,180000,71+i)
        local p=F.Apply(a,h) pieces=F.Apply(b,h)
        check(encode(p)==encode(pieces),"same state produces identical pieces")
        check(encode(F.Remaining(a))==encode(F.Remaining(b)),"identical remaining collision")
    end
    local fresh=copy(a)
    check(encode(F.Remaining(a))==encode(F.Remaining(fresh)),"snapshot replay gives identical cells")
    print(encode({cells=a.cells,pieces=pieces}))
elseif mode=="strength" then
    local def=definition()
    near(F.Threshold(def),450000,1,"reference threshold")
    local s=F.New(def)
    local p,accepted=F.Apply(s,hit(0,0,100)) check(#cracks(s)==0 and #s.impacts==0,"sub-crack hit has no visible crack")
    p,accepted=F.Apply(s,hit()) check(accepted and #p==0,"pistol cracks without breaking")
    local initialCracks=cracks(s)
    local first=#initialCracks check(first>0,"first crack visible")
    F.Apply(s,hit()) check(#cracks(s)>first,"repeated hit grows cracks")
    p=F.Apply(s,hit()) check(#p>0 and #F.Remaining(s)>0,"third pistol hit makes a hole")
    local finalPolys=F.Remaining(s)
    for _,piece in ipairs(p) do finalPolys[#finalPolys+1]=piece.poly end
    for _,line in ipairs(initialCracks) do
        -- The first cracks are where the glass parts in the end: both ends and the middle lie on sides of the final cells.
        for _,t in ipairs({0,.5,1}) do
            local x,y=line[1][1]+(line[2][1]-line[1][1])*t,line[1][2]+(line[2][2]-line[1][2])*t
            local least=math.huge
            for _,poly in ipairs(finalPolys) do for i,a in ipairs(poly) do
                local b=poly[i%#poly+1]
                local dx,dy=b[1]-a[1],b[2]-a[2]
                local k=math.max(0,math.min(1,((x-a[1])*dx+(y-a[2])*dy)/(dx*dx+dy*dy)))
                least=math.min(least,(x-a[1]-dx*k)^2+(y-a[2]-dy*k)^2)
            end end
            check(least<.06^2,"visible crack survives as an actual final cell edge")
        end
    end
    def.thickness=2 near(F.Threshold(def),1800000,1,"thickness squared")
    def=definition("tempered") near(F.Threshold(def),1575000,1,"tempered strength")
elseif mode=="pattern" then
    local center,corner=F.New(definition()),F.New(definition())
    local pc=F.Apply(center,hit(0,0,600000))
    local pe=F.Apply(corner,hit(-46,-30,600000))
    local function average(pieces)
        local x,y=0,0 for _,p in ipairs(pieces) do local c=F.Center(p.poly) x=x+c[1] y=y+c[2] end
        return x/#pieces,y/#pieces
    end
    local x,y=average(pc) near(x,0,5) near(y,0,5)
    x,y=average(pe) check(x<-20 and y<-10,"corner breakout follows corner")
    local small,large,ns,nl=0,0,0,0
    local sized={} for _,c in ipairs(center.cells) do sized[#sized+1]=c end
    for _,p in ipairs(pc) do sized[#sized+1]={poly=p.poly,center=F.Center(p.poly)} end
    for _,c in ipairs(sized) do
        local d=c.center[1]^2+c.center[2]^2
        if d<64 then small=small+F.Area(c.poly) ns=ns+1 elseif d>900 then large=large+F.Area(c.poly) nl=nl+1 end
    end
    check(large/nl>small/ns*3,"piece area grows away from impact")
    local slow,fast=0,0
    for _,p in ipairs(pc) do
        local c=F.Center(p.poly) local d=c[1]^2+c[2]^2
        if d<64 then fast=math.max(fast,p.velocity[3]) elseif d>400 then slow=math.max(slow,p.velocity[3]) end
    end
    check(fast>slow*1.5 and slow>0,"velocity falls off with distance")
    local remaining=F.Remaining(center) check(#remaining>0,"frame remains")
    local before=#remaining
    local p=F.Apply(center,hit(36,20,800000,912))
    check(#p>0,"later hit breaks out retained cells")
    local area=0
    for _,poly in ipairs(F.Remaining(center)) do area=area+F.Area(poly) end
    for _,piece in ipairs(pc) do area=area+F.Area(piece.poly) end
    for _,piece in ipairs(p) do area=area+F.Area(piece.poly) end
    near(area,6144,2,"subdivision conserves remaining plus released area")
    check(encode(pc)~=encode(pe),"different impact has different cells")
elseif mode=="tempered" then
    local s=F.New(definition("tempered"))
    local p=F.Apply(s,hit(0,0,180000)) check(#p==0 and #s.impacts==1 and #cracks(s)==0,"tempered glass takes a mark, never a crack")
    p=F.Apply(s,hit(0,0,1600000)) check(#p>=60 and #p<=F.TEMPERED_CELLS and #F.Remaining(s)==0,"tempered shatters completely, into clumps")
    -- It stands a moment, then lets go from the hit outwards, all of it within a second.
    local first,last=math.huge,0
    for _,piece in ipairs(p) do
        check(piece.craze and piece.brittle and piece.delay and piece.delay<=.7,"every clump is a web of dice with a moment of its own")
        first,last=math.min(first,piece.delay),math.max(last,piece.delay)
    end
    check(first>=.1 and last-first>.05,"a bullet leaves it standing: "..first.." to "..last)
    local body=hit(0,0,8000000,99) body.kind,body.speed,body.parts="blunt",400,{{x=0,y=0,r=10}}
    local struck=0 for _,piece in ipairs(F.Apply(F.New(definition("tempered")),body)) do if piece.delay==0 then struck=struck+1 end end
    check(struck>=2,"what a body meets goes with it at once: "..struck)
    local lo,hi=math.huge,0
    for _,piece in ipairs(p) do local a=F.Area(piece.poly) lo=math.min(lo,a) hi=math.max(hi,a) end
    check(hi/lo>3,"tempered granules vary in area around a crushed impact region")
    local d=definition("tempered") d.outline={{-2048,-2048},{2048,-2048},{2048,2048},{-2048,2048}}
    check(#F.New(d).cells<=512,"large pane has bounded tessellation")
elseif mode=="bounded" then
    local s=F.New(definition())
    local acceptedEnergy=0
    for i=1,30 do
        local _,accepted=F.Apply(s,hit((i*37)%90-45,(i*19)%60-30,50000,900+i))
        if accepted then acceptedEnergy=acceptedEnergy+50000 end
        check(#s.impacts<=F.MAX_IMPACTS and #s.cells<=F.MAX_CELLS,"bounded impacts/cells")
        local restored=copy(s)
        check(encode(F.Remaining(s))==encode(F.Remaining(restored)),"bounded history replay")
    end
    local total=(s.retiredEnergy or 0)+(s.pending or 0) for _,h in ipairs(s.impacts) do total=total+h.energy end
    check(total==acceptedEnergy,"accepted impacts retain energy; fully released panes refuse later damage")
elseif mode=="connectivity" then
    local d=definition()
    local function cell(poly) return {poly=poly,tags={},bounds={-48,-32,48,32}} end
    local s={def=d,impacts={},all=false,cells={cell({{-48,-32},{-40,-32},{-40,32},{-48,32}}),
        cell({{-4,-4},{4,-4},{4,4},{-4,4}}),cell({{-40,0},{-30,0},{-30,8},{-40,8}}),
        cell({{10,-32},{10+1/1024,-32},{10,31}})}}
    check(#F.Remaining(s)==3,"unsupported island falls; subdivided and one-grid-width edges keep support")
elseif mode=="forced" then
    for _,kind in ipairs({"annealed","tempered"}) do
        local s=F.New(definition(kind))
        local p=F.Apply(s,hit(0,0,1),true)
        check(#p>0 and #F.Remaining(s)==0,"nominal forced break always produces pieces")
    end
elseif mode=="cap_local" then
    local d=definition() d.outline={{-128,-64},{128,-64},{128,64},{-128,64}}
    local s=F.New(d)
    local locations={{-110,-45},{-70,40},{-30,-40},{20,45},{60,-40},{110,40},{-100,20},{80,15},{0,0},{40,-15},{-40,10},{100,-40}}
    for i,p in ipairs(locations) do
        F.Apply(s,hit(p[1],p[2],180000,171+i),false,true)
        local found=false
        for _,h in ipairs(s.impacts) do if (h.x-p[1])^2+(h.y-p[2])^2<=1 then found=true end end
        check(found,"new impact keeps its own centre beyond the cell/history cap: "..i)
        check(#s.cells<=F.MAX_CELLS,"local refinement stays bounded")
    end
    local point=locations[#locations]
    local pieces=F.Apply(s,hit(point[1],point[2],1200000,800))
    local closest=math.huge
    for _,p in ipairs(pieces) do local c=F.Center(p.poly) closest=math.min(closest,(c[1]-point[1])^2+(c[2]-point[2])^2) end
    check(closest<64,"late breakout is at the actual hit, not an old centre")
    check(encode(F.Remaining(s))==encode(F.Remaining(copy(s))),"coarsened topology survives a snapshot")
elseif mode=="weak" then
    local s=F.New(definition())
    for i=1,8 do F.Apply(s,hit(0,0,4000,50+i)) check(#cracks(s)==0,"no crack before weak hits reach floor") end
    F.Apply(s,hit(0,0,4000,60))
    check(#cracks(s)>0 and s.damage==36000,"sub-floor energy accumulates into a crack")
    for _,size in ipairs({{256,128,1},{128,128,2}}) do
        local d=definition() d.outline={{0,0},{size[1],0},{size[1],size[2]},{0,size[2]}} d.thickness=size[3]
        local pane=F.New(d) F.Apply(pane,hit(20,20,60000,71))
        check(#cracks(pane)>0,"five-damage pistol round cracks ordinary large/thick glass")
    end
elseif mode=="incremental" then
    local s=F.New(definition()) F.Apply(s,hit())
    local clips,clip=0,F.Clip
    F.Clip=function(...) clips=clips+1 return clip(...) end
    F.Apply(s,hit())
    check(clips==0,"repeated hit reuses existing cells without whole-history clipping")
    check(F.Remaining(s)==F.Remaining(s),"remaining cached by revision")
elseif mode=="teeth" then
    -- A whole annealed pane gives way (a blast): most of it goes at once, some shards stay in the frame (ADR 0567), as cells of the
    -- pane, so that server and clients know them; without a word about them nothing does.
    local stay,frame=0,0
    for seed=1,40 do
        local h=hit(10,5,9000000,seed) h.left=34
        local s,t=F.New(definition()),F.New(definition()) local p=F.Apply(s,h,true) F.Apply(t,h,true)
        check(s.all or s.open and #s.cells<=16,"no more than sixteen")
        check(encode(s.cells)==encode(t.cells),"the same ones for everybody")
        local area=0
        for _,piece in ipairs(p) do
            check(not piece.craze and not piece.brittle and not piece.delay,"annealed glass is no dice, and what goes goes at once")
            area=area+F.Area(piece.poly) if math.abs(math.abs(F.Center(piece.poly)[1])-48)<12 then frame=frame+1 end
        end
        for _,c in ipairs(s.cells) do
            local touches=false area=area+F.Area(c.poly)
            for _,v in ipairs(c.poly) do if math.abs(math.abs(v[1])-48)<.01 or math.abs(math.abs(v[2])-32)<.01 then touches=true end end
            check(touches and F.Area(c.poly)<900 and F.Area(c.poly)>=4,"only a shard that sits in the frame can stay") stay=stay+1
        end
        near(area,96*64,2,"nothing is lost between them")
        h=hit(10,5,9000000,seed) s=F.New(definition()) F.Apply(s,h,true) check(s.all and #F.Remaining(s)==0,"told nothing of it, all of it goes")
        s=F.New(definition("tempered")) h.left=34 F.Apply(s,h,true) check(s.all,"tempered glass lets go of its frame")
    end
    check(stay>120 and frame>stay/2,"some, not all: "..stay.." of 40 panes stay, "..frame.." beside them went")
elseif mode=="loose" then
    -- What is left of a pane with a hole: how hard it must be struck goes by what still holds it; the pieces are the glass that went.
    local shots,gone,cracked=0,0,0
    for seed=1,30 do
        local s,t=F.New(definition()),F.New(definition())
        for _=1,3 do F.Apply(s,hit(0,0,180000,seed)) F.Apply(t,hit(0,0,180000,seed)) end
        check(s.open and not s.all,"a hole")
        local whole=0 for _,c in ipairs(s.cells) do whole=whole+F.Area(c.poly) end
        for k=1,60 do
            if s.all then break end
            local c=s.cells[1+(seed*31+k*17)%#s.cells]
            local h=hit(c.center[1],c.center[2],150000,seed*100+k)
            local touch=hit(c.center[1],c.center[2],3,seed*100+k) touch.kind="blunt" check(not F.Takes(s,touch),"a breath takes nothing out")
            local takes=F.Takes(s,h)
            local p,accepted=F.Apply(s,h) F.Apply(t,h) shots=shots+1
            check(accepted and encode(s.cells)==encode(t.cells) and s.open==t.open,"server and client agree")
            if #p>0 then gone=gone+1 else cracked=cracked+1 check(not takes,"it goes when it was said to") end
            local left=0 for _,q in ipairs(s.cells) do left=left+F.Area(q.poly) end
            for _,q in ipairs(p) do left=left+F.Area(q.poly) end
            near(left,whole,1,"what goes and what stands is what there was") whole=0 for _,q in ipairs(s.cells) do whole=whole+F.Area(q.poly) end
            for _,q in ipairs(s.cells) do local longest=0 for i,a in ipairs(q.poly) do local b=q.poly[i%#q.poly+1] longest=math.max(longest,math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2)) end end
        end
        local fresh=F.Restore(s.def,s.impacts,s.damage,s.revision,s.all,s.cells,s.pending,s.retiredEnergy,s.groups,s.nextCellID,s.open)
        check(fresh.open==s.open,"a snapshot keeps that it is open")
    end
    check(gone>cracked*2,"most shots take a piece out: "..gone.." of "..shots)
    -- The way through a gap is free.
    local s=F.New(definition()) for _=1,3 do F.Apply(s,hit()) end
    local revision=s.revision local p,accepted=F.Apply(s,hit(0,0,900000,7)) check(#p==0 and not accepted and s.revision==revision,"a shot through the hole meets nothing")
    local x,y,far=F.Nearest(s.cells,0,0) check(far>5 and F.Meets(s.cells,{x=x,y=y,kind="blunt"}),"the nearest glass is where it is said to be")
elseif mode=="tiny_edges" then
    local p=F.Clip({{0,0},{10,0},{10,10},{0,10}},{{0,0},{1/1024,0},{10,10},{0,10}})
    check(p,"clipped polygon remains usable")
    for i,a in ipairs(p) do local b=p[i%#p+1] check((a[1]-b[1])^2+(a[2]-b[2])^2>=(1/256)^2,"clip merges vertices closer than 1/256") end
    local tested=0
    for seed=1,180 do
        local s=F.New(definition()) F.Apply(s,hit((seed*37)%90-45,(seed*19)%60-30,180000,seed),false,true)
        for _,c in ipairs(s.cells) do for i,a in ipairs(c.poly) do
            local b=c.poly[i%#c.poly+1] tested=tested+1
            check((a[1]-b[1])^2+(a[2]-b[2])^2>=(1/256)^2,"generated piece has no short mesh-rejected edge")
        end end
    end
    print("generated_edges="..tested)
elseif mode=="coarsen" then
    local d=definition() d.outline={{-128,-64},{128,-64},{128,64},{-128,64}}
    local s=F.New(d) local peak=0
    for i=1,100 do
        F.Apply(s,hit((i*37)%240-120,(i*19)%112-56,80000,900+i),false,true)
        check(not s.all,"bounded unbroken history coarsens instead of losing the pane")
        check(#s.cells<=F.CellLimit(d),"coarsened cell budget") peak=math.max(peak,#s.cells)
        check(#s.groups<#s.cells,"subdivision history is bounded by live cells")
    end
    local area=0 for _,poly in ipairs(F.Remaining(s)) do area=area+F.Area(poly) end
    near(area,32768,4,"coarsening conserves unbroken area within clipping grid tolerance")
    check(peak>F.CellLimit(d)*0.9,"probe actually reaches the cell cap")
    check(encode(F.Remaining(s))==encode(F.Remaining(copy(s))),"near-cap coarsening snapshot")
    print("peak_cells="..peak.." area_error="..math.abs(area-32768))
    local dense=F.New(d)
    for i=1,200 do
        local pieces=F.Apply(dense,hit((i*37)%31-15,(i*19)%31-15,180000,1700+i),false,true)
        check(not dense.all and #pieces==0 and #dense.cells<=F.CellLimit(d),"dense visual cuts never shatter engine-owned glass")
    end
elseif mode=="hole_coarsen" then
    local d=definition() d.outline={{-128,-64},{128,-64},{128,64},{-128,64}}
    local s=F.New(d) local pieces=F.Apply(s,hit(0,0,1200000,88))
    check(#pieces>0,"probe starts with a real hole")
    for i=1,100 do F.Apply(s,hit((i*37)%240-120,(i*19)%112-56,80000,900+i),false,true) end
    check(not s.all and #s.cells<=F.CellLimit(d),"perforated pane remains bounded")
    for _,piece in ipairs(pieces) do
        local p=F.Center(piece.poly)
        for _,poly in ipairs(F.Remaining(s)) do
            local inside=true
            for i,a in ipairs(poly) do local b=poly[i%#poly+1]
                if (b[1]-a[1])*(p[2]-a[2])-(b[2]-a[2])*(p[1]-a[1])<=0 then inside=false break end
            end
            check(not inside,"coarsening never fills an old hole")
        end
    end
elseif mode=="border" then
    local s=F.New(definition()) F.Apply(s,hit(45,28,300000,901))
    for _,line in ipairs(cracks(s)) do
        local a,b=line[1],line[2]
        check(not (a[1]==b[1] and math.abs(a[1])==48) and not (a[2]==b[2] and math.abs(a[2])==32),"pane perimeter is not a crack")
    end
elseif mode=="timings" then
    local now=os.clock
    local ffi=require("ffi")
    if ffi.os=="Windows" then
        ffi.cdef("int QueryPerformanceCounter(int64_t*); int QueryPerformanceFrequency(int64_t*);")
        local tick,freq=ffi.new("int64_t[1]"),ffi.new("int64_t[1]")
        ffi.C.QueryPerformanceFrequency(freq) local frequency=tonumber(freq[0])
        now=function() ffi.C.QueryPerformanceCounter(tick) return tonumber(tick[0])/frequency end
    end
    local d=definition() d.outline={{-128,-64},{128,-64},{128,64},{-128,64}}
    local base=F.New(d)
    for i=1,100 do F.Apply(base,hit((i*37)%240-120,(i*19)%112-56,180000,900+i),false,true) end
    print("prepared_cells="..#base.cells)
    check(#base.cells>=F.CellLimit(d)*0.8,"timing probe actually measures near the cap")
    local hits,repeats,breaks={},{},{}
    for run=1,80 do
        local s=copy(base)
        local start=now() F.Apply(s,hit(0,0,180000,55),false,true) hits[#hits+1]=(now()-start)*1000
        start=now() F.Apply(s,hit(0,0,180000,55),false,true) repeats[#repeats+1]=(now()-start)*1000
        start=now() F.Apply(s,hit(0,0,600000,56)) breaks[#breaks+1]=(now()-start)*1000
    end
    local function report(name,values)
        table.sort(values) local sum=0 for _,v in ipairs(values) do sum=sum+v end
        print(string.format("%s n=%d mean_ms=%.4f p99_ms=%.4f",name,#values,sum/#values,values[math.ceil(#values*.99)]))
    end
    report("hit",hits) report("repeat",repeats) report("break",breaks)
elseif mode=="density" then
    for _,kind in ipairs({"annealed","tempered"}) do
        local limit=kind=="tempered" and 300 or 200
        for _,size in ipairs({{96,64},{256,128},{128,256},{8192,1},{1,8192},{8192,8192}}) do
            local d=definition(kind)
            d.outline={{0,0},{size[1],0},{size[1],size[2]},{0,size[2]}}
            for _,corner in ipairs({false,true}) do
                local x=corner and math.min(2,size[1]/4) or size[1]/2
                local y=corner and math.min(2,size[2]/4) or size[2]/2
                for _,spacing in ipairs({4,8,64}) do
                    d.piece_size=spacing
                    local s=F.New(d)
                    -- Native windows may collect many hits before the engine breaks them.
                    for i=1,24 do
                        F.Apply(s,hit(size[1]*((i*37)%97)/100,size[2]*((i*19)%97)/100,180000,900+i),false,true)
                        check(#s.cells<=limit,"live fracture stays inside its kind's piece budget")
                    end
                    local pieces=F.Apply(s,hit(x,y,2000000,171),true)
                    check(#pieces>0 and #pieces<=limit and #pieces<=F.MAX_CELLS,"break density bound for any pane aspect/hit/spacing")
                    local area=0 for _,p in ipairs(pieces) do area=area+F.Area(p.poly) end
                    near(area,size[1]*size[2],math.max(2,size[1]*size[2]*0.00002),"bounded pieces conserve pane area")
                    if spacing==8 and size[1]<=256 and size[2]<=256 then
                        local fresh=F.New(d) local first=F.Apply(fresh,hit(x,y,2000000,171),true)
                        print(string.format("%s %dx%d %s first=%d after_24=%d cap=%d",kind,size[1],size[2],corner and "corner" or "centre",#first,#pieces,limit))
                    end
                end
            end
        end
    end
elseif mode=="r9_shards" then
    for _,kind in ipairs({"annealed","tempered"})do
        local smallest,triangles,diagonals=math.huge,0,0
        for seed=1,40 do
            local def=definition(kind)
            local a,b=F.New(def),F.New(def)
            local h=hit(4,-3,2000000,seed*7919)
            local pieces=F.Apply(a,h,true);local again=F.Apply(b,h,true)
            check(encode(pieces)==encode(again),"independent states have identical seeded fracture")
            check(#pieces<=F.CellLimit(def),"initial piece ceiling unchanged")
            local area=0
            for _,p in ipairs(pieces)do
                local ar=F.Area(p.poly);smallest=math.min(smallest,ar);area=area+ar
                if #p.poly==3 then triangles=triangles+1 end
                for i,v in ipairs(p.poly)do local w=p.poly[i%#p.poly+1]
                    if math.abs(v[1]-w[1])>.01 and math.abs(v[2]-w[2])>.01 then diagonals=diagonals+1 end
                end
            end
            near(area,6144,.7,"irregular pieces cover the original pane")
        end
        check(diagonals>100,"cuts are oblique rather than a regular grid")
        if kind=="annealed" then check(smallest<1 and triangles>200,"small crushed core and tapered triangular shards")end
        print(string.format("R9 %s smallest_area=%.6f triangles=%d oblique_edges=%d",kind,smallest,triangles,diagonals))
    end
elseif mode=="irregular" then
    -- The user (2026-11-01): breaks were always an octagon. Ray count, spacing and the ring radius
    -- of every ray now vary by seed; pieces stay convex, the area is kept and a seed repeats exactly.
    local counts,uneven,whole={},0,96*64
    local function convex(poly)
        for i,a in ipairs(poly) do
            local b,c=poly[i%#poly+1],poly[(i+1)%#poly+1]
            if (b[1]-a[1])*(c[2]-b[2])-(b[2]-a[2])*(c[1]-b[1])<-1e-9 then return false end
        end
        return F.Area(poly)>0
    end
    for seed=1,24 do
        local s=F.New(definition())
        F.Apply(s,hit(0,0,180000,seed*7919)) -- cracks only: the first ring's triangles stay
        counts[s.impacts[1].rays]=true
        local low,high=math.huge,0
        for _,c in ipairs(s.cells) do if c.tags[1]==1 then for _,p in ipairs(c.poly) do
            local d=math.sqrt(p[1]^2+p[2]^2) if d>0.01 then low,high=math.min(low,d),math.max(high,d) end
        end end end
        if high/low>1.1 then uneven=uneven+1 end
        local broken,again=F.New(definition()),F.New(definition())
        local pieces=F.Apply(broken,hit(5,-3,600000,seed*7919))
        check(encode(pieces)==encode(F.Apply(again,hit(5,-3,600000,seed*7919))),"a seed repeats its break exactly")
        local area=0
        for _,p in ipairs(pieces) do check(convex(p.poly),"pieces stay convex") area=area+F.Area(p.poly) end
        for _,poly in ipairs(F.Remaining(broken)) do check(convex(poly),"remaining cells stay convex") area=area+F.Area(poly) end
        near(area,whole,0.5,"pieces and remaining glass keep the pane's area")
    end
    local n=0 for _ in pairs(counts) do n=n+1 end
    check(n>=4,"breaks use several ray counts, not always eight")
    check(uneven>=18,"rays carry their own ring radii: the first ring is not a regular polygon")
elseif mode=="solids" then
    -- The engine's collision gets as few polygons as the cuts allow, and just the glass that stands: nothing in a hole, no gap.
    local function inside(poly,x,y) for i,a in ipairs(poly) do local b=poly[i%#poly+1] if (b[1]-a[1])*(y-a[2])-(b[2]-a[2])*(x-a[1])<-1e-6 then return false end end return true end
    local many,few=0,0
    for seed=1,60 do
        local s=F.New(definition()) local random=F.Generator(seed*7919)
        for k=1,8 do -- cracks first, then holes among them
            F.Apply(s,hit(random(80)-40,random(50)-25,k<4 and 20000 or 40000+random(500000),random(100000)+1),false,k<4)
            if s.all then break end
            local solids=F.Solids(s) check(solids==F.Solids(s),"made once for each state")
            local area,want=0,0
            for _,p in ipairs(solids) do area=area+F.Area(p)
                for i,a in ipairs(p) do local b,c=p[i%#p+1],p[(i+1)%#p+1] check((b[1]-a[1])*(c[2]-b[2])-(b[2]-a[2])*(c[1]-b[1])>-0.02,"each is convex") end end
            for _,c in ipairs(s.cells) do want=want+F.Area(c.poly)
                local over=0 for _,p in ipairs(solids) do if inside(p,c.center[1],c.center[2]) then over=over+1 end end check(over==1,"each cell is covered once: "..over) end
            near(area,want,0.5,"no more and no less than what stands")
            if k<4 then check(#solids==1,"a pane that is only cracked is one body") end
            many,few=many+#s.cells,few+#solids
        end
    end
    check(few<many*0.6,"far fewer than there are cells: "..few.." of "..many) print("solids "..few.." of "..many)
else error("unknown fracture scenario "..tostring(mode)) end
print("fracture "..mode.." OK")
