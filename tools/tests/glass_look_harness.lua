-- MIT. What broken glass looks like (shape.lua), checked without the game against the fractures of fracture.lua.
local root=assert(arg[1]).."/nlglass/"
local F,S=dofile(root.."fracture.lua"),dofile(root.."shape.lua")
local function def(w,h,kind,size) return {outline={{-w/2,-h/2},{w/2,-h/2},{w/2,h/2},{-w/2,h/2}},thickness=1,strength=1,kind=kind or "annealed",piece_size=size or 8,velocity_transfer=1} end
local HALF=.14
-- The upper faces' area, and the promise of every triangle: finite, a unit normal, corners clockwise seen from outside.
local function faces(o,n,what)
    assert(n%24==0,what..": whole triangles")
    local area=0
    for i=0,n-24,24 do
        for k=1,24 do assert(o[i+k]==o[i+k] and math.abs(o[i+k])<1e5,what..": finite") end
        for k=0,16,8 do local x,y,z=o[i+k+4],o[i+k+5],o[i+k+6] assert(math.abs(x*x+y*y+z*z-1)<1e-6,what..": unit normal") end
        local ax,ay,az,bx,by,bz=o[i+9]-o[i+1],o[i+10]-o[i+2],o[i+11]-o[i+3],o[i+17]-o[i+1],o[i+18]-o[i+2],o[i+19]-o[i+3]
        local x,y,z=ay*bz-az*by,az*bx-ax*bz,ax*by-ay*bx
        local nx,ny,nz=o[i+4]+o[i+12]+o[i+20],o[i+5]+o[i+13]+o[i+21],o[i+6]+o[i+14]+o[i+22]
        assert(x*nx+y*ny+z*nz<=1e-6,what..": the front is where the light meets it")
        if o[i+6]==1 then area=area+math.sqrt(x*x+y*y+z*z)/2 end
    end
    return area
end
local function halves(o,n) -- quads as the engine cuts them
    local t,k={},0
    for i=0,n-32,32 do for _,c in ipairs({0,1,2,0,2,3}) do for j=1,8 do t[k+j]=o[i+c*8+j] end k=k+8 end end
    return t,k
end
local rnd=F.Generator(5)
local states,cellwise,most,shards,odd=0,0,0,0,0
for run=1,120 do
    local w,h=40+rnd(160),30+rnd(140)
    local st=F.New(def(w,h,nil,({4,8,8,12,16})[rnd(5)+1]))
    for i=1,1+rnd(7) do
        local x,y=(rnd(1000)/1000-.5)*w,(rnd(1000)/1000-.5)*h
        local parts if rnd(4)==0 then parts={} for k=1,1+rnd(7) do parts[k]={x=x+rnd(30)-15,y=y+rnd(50)-25,r=4+rnd(9)} end end
        local pieces=F.Apply(st,{x=x,y=y,energy=100000+rnd(500)*(parts and 8000 or 800),kind=parts and "blunt" or "sharp",parts=parts,dx=0,dy=0,dz=1,seed=1+rnd(2000000000)})
        if st.all then break end
        states=states+1
        local f=S.Field(run*13+7,st.def.outline,st.impacts)
        -- What stands is drawn whole: nothing missing, nothing doubled, whatever the hits left of it.
        local area,round=0,0
        for _,c in ipairs(st.cells) do area=area+F.Area(c.poly) for k,a in ipairs(c.poly) do local b=c.poly[k%#c.poly+1] round=round+math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2) end end
        local px,py,cracks,rims,borders=S.Network(f,st.cells,S.Reach(st.impacts,st.def.piece_size),st.impacts)
        local lines={} for _,loop in ipairs(S.Loops(px,py,rims,borders)) do lines[#lines+1]={S.LoopLine(f,px,py,loop)} end
        local o,rim={},{}
        local n,r,cells=S.Sheet(f,o,0,rim,0,lines,HALF,{cells=st.cells,px=px,py=py,rims=rims,borders=borders})
        local drawn=faces(o,n,"pane") assert(r%32==0,"rims are quads") do local t,k=halves(rim,r) faces(t,k,"rim") end
        -- An edge is drawn bent, by a third of a unit: of a lone dagger that is a good part.
        assert(math.abs(drawn-area)<=math.max(8,area*.05,round*.2),"what stands is drawn, run "..run.." hit "..i..": "..drawn.." of "..area)
        if cells then cellwise=cellwise+1 end
        most=math.max(most,(n+r)/8)
        -- Every crack hangs together with a hit or a hole: none begins in the middle of nowhere.
        local function on(p,c) -- does the point lie on the stretch?
            local ax,ay,bx,by=px[c[1]],py[c[1]],px[c[2]],py[c[2]]
            local dx,dy=bx-ax,by-ay local l=math.sqrt(dx*dx+dy*dy)
            local t=((px[p]-ax)*dx+(py[p]-ay)*dy)/l
            return t>-.25 and t<l+.25 and math.abs((px[p]-ax)*dy-(py[p]-ay)*dx)/l<.25 -- a crack is drawn wider than that
        end
        local function side(c,p) return (px[c[2]]-px[c[1]])*(py[p]-py[c[1]])-(py[c[2]]-py[c[1]])*(px[p]-px[c[1]]) end
        local function touch(c,d) -- an end of one on the other, or the two cross
            return on(c[1],d) or on(c[2],d) or on(d[1],c) or on(d[2],c) or side(c,d[1])*side(c,d[2])<0 and side(d,c[1])*side(d,c[2])<0
        end
        local held,open={},{}
        for i,c in ipairs(cracks) do
            local at=false
            for _,hit in ipairs(st.impacts) do
                local ax,ay,bx,by=px[c[1]],py[c[1]],px[c[2]],py[c[2]]
                local dx,dy=bx-ax,by-ay local l=dx*dx+dy*dy
                local t=math.max(0,math.min(1,((hit.x-ax)*dx+(hit.y-ay)*dy)/l))
                if (ax+dx*t-hit.x)^2+(ay+dy*t-hit.y)^2<4.1 then at=true end
            end
            for _,e in ipairs(rims) do if touch(c,e) then at=true end end
            if at then held[i]=true open[#open+1]=i end
        end
        while #open>0 do
            local c=cracks[table.remove(open)]
            for i,d in ipairs(cracks) do if not held[i] and touch(c,d) then held[i]=true open[#open+1]=i end end
        end
        for i in ipairs(cracks) do assert(held[i],"a crack begins nowhere, run "..run.." hit "..#st.impacts) end
        -- Shards: the bent outline has the piece's size, and its faces cover it.
        for _,piece in ipairs(pieces) do if piece.area>=4 then
            local points={} local count,cx,cy,fill=S.Outline(f,piece.poly,points)
            local out={} local k=S.Faces(out,0,points,count,cx,cy,HALF,nil,fill)
            local got=faces(out,k,"shard")
            assert(math.abs(got-S.AreaOf(points,count))<=.021*got+.01,"a shard's faces fill its outline")
            shards=shards+1 if piece.area>=8 and (got<piece.area*.6 or got>piece.area*1.5) then odd=odd+1 end
            faces(out,S.Walls(out,0,points,count,HALF,true,0),"shard's edge")
        end end
    end
end
assert(cellwise<states*.06,"most panes are one body of glass: "..cellwise.." of "..states)
assert(odd<shards*.01,"a shard is about as large as its piece: "..odd.." of "..shards)
assert(most<24000,"no pane is more than two uploads: "..most)
-- A hole's rim and the shard that left it are bent alike.
local f=S.Field(9,{{-50,-40},{50,-40},{50,40},{-50,40}},{{x=0,y=0}})
local a,b={},{}
local n=S.Outline(f,{{-20,-20},{20,-25},{15,20}},a) local m=S.Outline(f,{{20,-25},{-20,-20},{0,-39}},b)
local shared=0
for i=1,n,2 do for k=1,m,2 do if math.abs(a[i]-b[k])+math.abs(a[i+1]-b[k+1])<1e-9 then shared=shared+1 end end end
assert(shared>=10,"neighbours share the bent line between them: "..shared)
for i=1,40 do
    local x,y=S.Bend(f,-50+i*2.4,-40) assert(y==-40,"nothing moves on the frame")
end
-- What is laid on a face lies just outside it, looks away from the glass and keeps to its place in the picture: quads, their
-- corners clockwise seen from their own side.
local function laid(o,n,side,what)
    assert(n>0 and n%32==0,what..": whole quads")
    for i=0,n-32,32 do
        local x,y={},{} for k=0,3 do
            x[k],y[k]=o[i+k*8+1],o[i+k*8+2]
            assert(o[i+k*8+3]*side>HALF and o[i+k*8+6]==side,what..": outside its face")
            assert(o[i+k*8+8]>=-1e-9 and o[i+k*8+8]<=1+1e-9,what..": inside the picture")
        end
        for _,t in ipairs({{0,1,2},{0,2,3}}) do
            local a,b,c=t[1],t[2],t[3]
            assert(((x[b]-x[a])*(y[c]-y[a])-(y[b]-y[a])*(x[c]-x[a]))*side<=1e-9,what..": clockwise from its side")
        end
    end
end
for _,side in ipairs({1,-1}) do
    local h={x=3,y=4,seed=77,kind="sharp"}
    local o={} laid(o,S.Star(o,0,h,HALF+.02,1,side),side,"star") o={} laid(o,S.Heart(o,0,h,HALF+.03,1,side),side,"heart")
    for v=0,7 do
        o={} local k=S.Ribbon(o,0,{-10,0,0,1,10,0},6,HALF+.01,0,v,true,false,1,side)
        laid(o,k,side,"ribbon")
        for i=0,k-8,8 do local row=v<4 and v or v+8 assert(o[i+8]>=row/16-1e-9 and o[i+8]<=(row+1)/16+1e-9,"each crack keeps to its row") end
    end
end
print(string.format("glass look OK: %d states, %d drawn cell by cell, at most %d vertices; %d shards",states,cellwise,most,shards))
