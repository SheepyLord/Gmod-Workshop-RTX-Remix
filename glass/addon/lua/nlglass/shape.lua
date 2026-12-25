-- MIT. What broken glass looks like (ADR 0550): bent cracks, rims, ribbons and shards as plain numbers. No engine names; client only.
-- The cells of fracture.lua have straight edges, and collision, server and messages keep them. For the eye every edge that
-- is a crack is bent by one smooth field of the pane, so a hole's rim and the shard that left it still fit together.
-- EDGE: units a repeat of the edge's picture. BAND: how wide the band is on which the flakes along a broken edge lie.
local S={STRIDE=8,STEP=3,RIBBON=0.75,EDGE=16,BAND=0.46}
local floor,abs,sqrt,min,max=math.floor,math.abs,math.sqrt,math.min,math.max

-- Smooth noise from one table of 4,096 numbers between -1 and 1 (the shared generator's), the same on every machine.
local random={}
do local seed=48271 for i=0,4095 do seed=(seed*16807)%2147483647 random[i]=seed%4001/2000-1 end end
local function noise(x,y)
    local ix,iy=floor(x),floor(y)
    local fx,fy=x-ix,y-iy
    fx,fy=fx*fx*(3-2*fx),fy*fy*(3-2*fy)
    local a,b=ix%64+iy%64*64,(ix+1)%64+iy%64*64
    local c,d=ix%64+(iy+1)%64*64,(ix+1)%64+(iy+1)%64*64
    local top,bottom=random[a]+(random[b]-random[a])*fx,random[c]+(random[d]-random[c])*fx
    return top+(bottom-top)*fy
end
S.Noise=noise

-- A pane's field: seed, outline, and the impacts near which cracks start out straight.
function S.Field(seed,outline,impacts)
    local f={ox=seed*7.31%64,oy=seed*3.77%64,outline=outline,n=#outline,hits=impacts or {}}
    return f
end
-- How far a point may move: not at all on the pane's border (it sits in the frame), little beside an impact.
local function freedom(f,x,y)
    local outline,n,least=f.outline,f.n,2
    for i=1,n do
        local a,b=outline[i],outline[i%n+1]
        local dx,dy=b[1]-a[1],b[2]-a[2]
        local d=((y-a[2])*dx-(x-a[1])*dy)/sqrt(dx*dx+dy*dy)
        if d<least then least=d end
    end
    if least<=0 then return 0 end
    local k=least*0.5
    for i=1,#f.hits do
        local h=f.hits[i]
        local d=sqrt((x-h.x)^2+(y-h.y)^2)/14
        if d<k then k=max(0.08,d) end
    end
    return k
end
local function bend(f,x,y)
    local k=freedom(f,x,y)
    if k<=0 then return x,y end
    if f.dice then -- tempered glass parts between its dice, half a unit each
        return x+0.55*noise((x+f.ox)*1.9,(y+f.oy)*1.9),y+0.55*noise((x+f.ox)*1.9+37,(y+f.oy)*1.9+19)
    end
    local u,v=x+f.ox,y+f.oy
    local dx=1.5*noise(u/17,v/17)+0.42*noise(u/6+11,v/6+5)+0.13*noise(u/1.9+23,v/1.9+41)
    local dy=1.5*noise(u/17+31,v/17+17)+0.42*noise(u/6+47,v/6+29)+0.13*noise(u/1.9+7,v/1.9+53)
    return x+dx*k,y+dy*k
end
S.Bend=bend

-- Does the segment lie on the pane's border?
local function onBorder(f,ax,ay,bx,by)
    local outline,n=f.outline,f.n
    for i=1,n do
        local a,b=outline[i],outline[i%n+1]
        local dx,dy=b[1]-a[1],b[2]-a[2]
        local l=sqrt(dx*dx+dy*dy)
        if abs((ay-a[2])*dx-(ax-a[1])*dy)<0.02*l and abs((by-a[2])*dx-(bx-a[1])*dy)<0.02*l then return true end
    end
    return false
end
S.OnBorder=onBorder
-- Appends the bent points of an edge from its first point up to, not including, its last. The places in between lie on a
-- lattice of the pane, so that two cells that share a stretch of the line bend it at the same places.
local function run(f,out,n,ax,ay,bx,by,step)
    out[n+1],out[n+2]=bend(f,ax,ay) n=n+2
    if onBorder(f,ax,ay,bx,by) then return n end
    local dx,dy=bx-ax,by-ay
    local flat=abs(dx)>=abs(dy)
    local from,to=flat and ax or ay,flat and bx or by
    local sign=to>from and 1 or -1
    local k=sign>0 and floor(from/step+0.25)+1 or -floor(-from/step+0.25)-1
    local rest=step*0.25
    while (to-k*step)*sign>rest do
        local t=(k*step-from)/(to-from)
        out[n+1],out[n+2]=bend(f,ax+dx*t,ay+dy*t) n=n+2
        k=k+sign
    end
    return n
end
-- The bent outline of a cell, x and y in turn; the number of values, its middle, and, when it cannot be drawn as a fan from
-- its middle (a long shard that bends), its triangles for S.Faces.
function S.Outline(f,poly,out,step)
    local n,count=0,#poly
    for i=1,count do local a,b=poly[i],poly[i%count+1] n=run(f,out,n,a[1],a[2],b[1],b[2],step or S.STEP) end
    local cx,cy=0,0
    for i=1,n,2 do cx=cx+out[i] cy=cy+out[i+1] end
    cx,cy=cx/(n/2),cy/(n/2)
    for i=1,n,2 do
        local j=i%n+2 if j>n then j=1 end
        if (out[i]-cx)*(out[j+1]-cy)-(out[i+1]-cy)*(out[j]-cx)<=0.0005 then
            local x,y,t,k=S.Triangulate(out,n,{})
            local drawn,area=0,S.AreaOf(out,n)
            for m=1,k,3 do local p,q,r=t[m],t[m+1],t[m+2] drawn=drawn+((x[q]-x[p])*(y[r]-y[p])-(y[q]-y[p])*(x[r]-x[p]))/2 end
            if area>0 and abs(drawn-area)<area*0.02 then return n,cx,cy,{x,y,t,k} end
            n=0 cx,cy=0,0 -- it folds over itself: straight, then
            for k=1,count do out[n+1],out[n+2]=bend(f,poly[k][1],poly[k][2]) n=n+2 cx=cx+out[n-1] cy=cy+out[n] end
            cx,cy=cx/count,cy/count
            break
        end
    end
    return n,cx,cy
end

-- Vertices are written as eight numbers: place, normal, u, v. Triangles run clockwise seen from outside, Source's front.
local function vertex(o,n,x,y,z,nx,ny,nz,u,v)
    o[n+1],o[n+2],o[n+3],o[n+4],o[n+5],o[n+6],o[n+7],o[n+8]=x,y,z,nx,ny,nz,u,v
    return n+8
end
S.Vertex=vertex
-- Both faces of an outline as fans from (cx, cy), or by the triangles S.Outline gave. half: half the thickness. scale: units
-- a repeat of the picture (64); u0, v0: added to its place, for points that are not in the pane's own frame.
-- quads: for a mesh of quads, two stretches of the outline each: a third fewer vertices.
function S.Faces(o,n,points,count,cx,cy,half,scale,fill,u0,v0,quads)
    local s=1/(scale or 64)
    local first=n
    if fill and quads then
        local x,y,t=fill[1],fill[2],fill[3]
        for i=1,fill[4],3 do
            local a,b,c=t[i],t[i+1],t[i+2]
            local ax,ay,bx,by,dx,dy=x[a],y[a],x[b],y[b],x[c],y[c]
            n=vertex(o,n,ax,ay,half,0,0,1,ax*s,ay*s) n=vertex(o,n,dx,dy,half,0,0,1,dx*s,dy*s)
            n=vertex(o,n,bx,by,half,0,0,1,bx*s,by*s) n=vertex(o,n,bx,by,half,0,0,1,bx*s,by*s)
            n=vertex(o,n,ax,ay,-half,0,0,-1,ax*s,ay*s) n=vertex(o,n,bx,by,-half,0,0,-1,bx*s,by*s)
            n=vertex(o,n,dx,dy,-half,0,0,-1,dx*s,dy*s) n=vertex(o,n,dx,dy,-half,0,0,-1,dx*s,dy*s)
        end
    elseif quads then
        for i=1,count,4 do
            local j=i+2 if j>count then j=1 end
            local k=j==1 and 1 or j+2 if k>count then k=1 end
            local ax,ay,bx,by,dx,dy=points[i],points[i+1],points[j],points[j+1],points[k],points[k+1]
            n=vertex(o,n,cx,cy,half,0,0,1,cx*s,cy*s) n=vertex(o,n,dx,dy,half,0,0,1,dx*s,dy*s)
            n=vertex(o,n,bx,by,half,0,0,1,bx*s,by*s) n=vertex(o,n,ax,ay,half,0,0,1,ax*s,ay*s)
            n=vertex(o,n,cx,cy,-half,0,0,-1,cx*s,cy*s) n=vertex(o,n,ax,ay,-half,0,0,-1,ax*s,ay*s)
            n=vertex(o,n,bx,by,-half,0,0,-1,bx*s,by*s) n=vertex(o,n,dx,dy,-half,0,0,-1,dx*s,dy*s)
        end
    elseif fill then
        local x,y,t=fill[1],fill[2],fill[3]
        for i=1,fill[4],3 do
            local a,b,c=t[i],t[i+1],t[i+2]
            local ax,ay,bx,by,dx,dy=x[a],y[a],x[b],y[b],x[c],y[c]
            n=vertex(o,n,ax,ay,half,0,0,1,ax*s,ay*s) n=vertex(o,n,dx,dy,half,0,0,1,dx*s,dy*s) n=vertex(o,n,bx,by,half,0,0,1,bx*s,by*s)
            n=vertex(o,n,ax,ay,-half,0,0,-1,ax*s,ay*s) n=vertex(o,n,bx,by,-half,0,0,-1,bx*s,by*s) n=vertex(o,n,dx,dy,-half,0,0,-1,dx*s,dy*s)
        end
    else for i=1,count,2 do
        local j=i+2 if j>count then j=1 end
        local ax,ay,bx,by=points[i],points[i+1],points[j],points[j+1]
        n=vertex(o,n,cx,cy,half,0,0,1,cx*s,cy*s) n=vertex(o,n,bx,by,half,0,0,1,bx*s,by*s) n=vertex(o,n,ax,ay,half,0,0,1,ax*s,ay*s)
        n=vertex(o,n,cx,cy,-half,0,0,-1,cx*s,cy*s) n=vertex(o,n,ax,ay,-half,0,0,-1,ax*s,ay*s) n=vertex(o,n,bx,by,-half,0,0,-1,bx*s,by*s)
    end end
    if u0 then for i=first,n-8,8 do o[i+7],o[i+8]=o[i+7]+u0*s,o[i+8]+v0*s end end
    return n
end
-- Side walls along a line of points. along: where its pattern starts (units); closed: the last point joins the first.
-- The normals lean outward a little at both faces: a broken edge is round to the light. scale: units a repeat of the picture
-- in both directions; without it the picture is a broken edge's own, four units long and as high as the edge.
-- quads: four corners a stretch, for a mesh of quads, instead of two triangles.
function S.Walls(o,n,points,count,half,closed,along,lean,scale,quads)
    lean=lean or 0.35
    along=along or 0
    local s,top=1/S.EDGE,0.5 -- the upper half of the edge's picture
    if scale then s,top=1/scale,2*half/scale end
    for i=1,closed and count or count-2,2 do
        local j=i+2 if j>count then j=1 end
        local ax,ay,bx,by=points[i],points[i+1],points[j],points[j+1]
        local dx,dy=bx-ax,by-ay
        local l=sqrt(dx*dx+dy*dy)
        if l>1e-6 then
            local nx,ny=dy/l,-dx/l
            local k=1/sqrt(1+lean*lean)
            local px,py,pz=nx*k,ny*k,lean*k
            local u0,u1=along*s,(along+l)*s
            n=vertex(o,n,ax,ay,-half,px,py,-pz,u0,top) n=vertex(o,n,ax,ay,half,px,py,pz,u0,0) n=vertex(o,n,bx,by,half,px,py,pz,u1,0)
            if not quads then n=vertex(o,n,ax,ay,-half,px,py,-pz,u0,top) n=vertex(o,n,bx,by,half,px,py,pz,u1,0) end
            n=vertex(o,n,bx,by,-half,px,py,-pz,u1,top)
            along=along+l
        end
    end
    return n,along
end
-- A crack's ribbon on one face (side 1 or -1): 1.5 units wide, half as wide at a loose end; quads, four corners each.
-- variant: which of the picture's eight rows (textures.py: 64 of its 1,024 lines each, four at the top and four at the
-- bottom, the stars between them).
function S.Ribbon(o,n,points,count,height,along,variant,loose0,loose1,wide,side)
    local half=(wide or 1)*S.RIBBON
    local v0=variant%8/16 if variant%8>3 then v0=v0+0.5 end
    local v1=v0+1/16
    local total=0
    for i=1,count-2,2 do total=total+sqrt((points[i+2]-points[i])^2+(points[i+3]-points[i+1])^2) end
    local walked,pnx,pny=0
    for i=1,count-2,2 do
        local ax,ay,bx,by=points[i],points[i+1],points[i+2],points[i+3]
        local dx,dy=bx-ax,by-ay
        local l=sqrt(dx*dx+dy*dy)
        if l>1e-6 then
            local nx,ny=-dy/l,dx/l
            -- The joint's normal is the mean of both stretches', so the ribbon has no notch where it bends.
            local mx,my=nx,ny
            if i+4<count then
                local ex,ey=points[i+4]-bx,points[i+5]-by
                local m=sqrt(ex*ex+ey*ey)
                if m>1e-6 then mx,my=nx-ey/m,ny+ex/m local q=sqrt(mx*mx+my*my) if q>0.3 then mx,my=mx/q,my/q else mx,my=nx,ny end end
            end
            pnx,pny=pnx or nx,pny or ny
            local w0=half*(loose0 and min(1,0.15+walked/4) or 1)*(loose1 and min(1,0.15+(total-walked)/4) or 1)
            walked=walked+l
            local w1=half*(loose0 and min(1,0.15+walked/4) or 1)*(loose1 and min(1,0.15+(total-walked)/4) or 1)
            local u0,u1=(along+walked-l)/64,(along+walked)/64
            local c0,c1=(1-w0/half)/32,(1-w1/half)/32 -- a narrower ribbon shows the middle of the row, not a squeezed one
            local alx,aly,arx,ary=ax+pnx*w0,ay+pny*w0,ax-pnx*w0,ay-pny*w0
            local blx,bly,brx,bry=bx+mx*w1,by+my*w1,bx-mx*w1,by-my*w1
            local z=height*side
            if side>0 then
                n=vertex(o,n,alx,aly,z,0,0,1,u0,v0+c0) n=vertex(o,n,blx,bly,z,0,0,1,u1,v0+c1)
                n=vertex(o,n,brx,bry,z,0,0,1,u1,v1-c1) n=vertex(o,n,arx,ary,z,0,0,1,u0,v1-c0)
            else
                n=vertex(o,n,alx,aly,z,0,0,-1,u0,v0+c0) n=vertex(o,n,arx,ary,z,0,0,-1,u0,v1-c0)
                n=vertex(o,n,brx,bry,z,0,0,-1,u1,v1-c1) n=vertex(o,n,blx,bly,z,0,0,-1,u1,v0+c1)
            end
            pnx,pny=mx,my
        end
    end
    return n,along+walked
end
-- One of a picture's sprites as a square on one face, turned by an angle given as cosine and sine; a quad. (u0, v0): its
-- corner in the picture, w and h how much of the picture it takes.
-- Glass breaks in shells: along a broken edge both faces have lost flakes, white and curved, wider here than there. It is
-- what makes a splinter visible when one looks straight through it. A band of quads inwards from the edge, for some way on one
-- face, then on the other, never on both: the far one would keep the light from the near one, and against the sun flakes
-- glow. The picture cuts the flakes out of it. For a mesh of quads. rims: which stretches (all of them when nil or true); wide: a width for each point,
-- or one for all.
local ix,iy={},{}
function S.Flakes(o,n,points,count,half,closed,along,wide,rims)
    along=along or 0
    local m=count/2
    for i=1,m do
        local h,j=i>1 and i-1 or closed and m or nil,i<m and i+1 or closed and 1 or nil
        local x,y=points[i*2-1],points[i*2]
        local ax,ay,bx,by=0,0,0,0
        if h then ax,ay=x-points[h*2-1],y-points[h*2] local l=sqrt(ax*ax+ay*ay) if l>1e-6 then ax,ay=ax/l,ay/l end end
        if j then bx,by=points[j*2-1]-x,points[j*2]-y local l=sqrt(bx*bx+by*by) if l>1e-6 then bx,by=bx/l,by/l end end
        -- Inwards, between both stretches; farther in a corner, but never out at the other side of a dagger's tip.
        local nx,ny=-(ay+by),ax+bx
        local l=sqrt(nx*nx+ny*ny)
        local w=type(wide)=="table" and wide[i] or wide or S.BAND
        if l>1e-3 then w=w*min(2/l,1.6)/l else w=0 end
        ix[i],iy[i]=x+nx*w,y+ny*w
    end
    local s,z=1/S.EDGE,half+0.006
    for i=1,closed and m or m-1 do
        local j=i%m+1
        local ax,ay,bx,by=points[i*2-1],points[i*2],points[j*2-1],points[j*2]
        local dx,dy=bx-ax,by-ay
        local l=sqrt(dx*dx+dy*dy)
        if l>1e-6 then
            if not rims or rims==true or rims[i] then
                local px,py,pz=dy/l*0.5,-dx/l*0.5,0.8660254 -- it falls away towards the edge
                local cx,cy,ex,ey=ix[i],iy[i],ix[j],iy[j]
                -- Where the edge turns within less than the band's width the quad would fold over: a point in its middle then.
                if (cx-ax)*(ey-ay)-(cy-ay)*(ex-ax)>0 or (ex-ax)*dy-(ey-ay)*dx>0 then
                    local w=min(S.BAND,l)/l cx,cy=(ax+bx)/2-dy*w,(ay+by)/2+dx*w ex,ey=cx,cy
                end
                local u0,u1=along*s,(along+l)*s
                if noise(along/9,2.5)>0 then
                    n=vertex(o,n,ax,ay,z,px,py,pz,u0,0.51) n=vertex(o,n,cx,cy,z,px,py,pz,u0,0.99)
                    n=vertex(o,n,ex,ey,z,px,py,pz,u1,0.99) n=vertex(o,n,bx,by,z,px,py,pz,u1,0.51)
                else
                    n=vertex(o,n,ax,ay,-z,px,py,-pz,u0,0.51) n=vertex(o,n,bx,by,-z,px,py,-pz,u1,0.51)
                    n=vertex(o,n,ex,ey,-z,px,py,-pz,u1,0.99) n=vertex(o,n,cx,cy,-z,px,py,-pz,u0,0.99)
                end
            end
            along=along+l
        end
    end
    return n,along
end
function S.Sprite(o,n,x,y,half,height,u0,v0,w,h,c,s,side)
    local z=height*side
    for i=1,4 do
        local k=side>0 and 5-i or i -- clockwise seen from its side
        local a,b=(k==2 or k==3) and 1 or -1,k>2 and 1 or -1
        n=vertex(o,n,x+(a*c-b*s)*half,y+(a*s+b*c)*half,z,0,0,side,u0+(a+1)*0.5*w,v0+(b+1)*0.5*h)
    end
    return n
end
-- What a hit leaves on glass that stands: the star, laid on a face (one of four in the crack picture), and the crushed
-- heart, white grains (one of four in their own picture; the first two have a bullet's hole).
function S.Star(o,n,h,height,scale,side)
    local a=h.seed%628/100
    return S.Sprite(o,n,h.x,h.y,9*(scale or 1),height,h.seed%4*0.25,0.25,0.25,0.5,math.cos(a),math.sin(a),side)
end
function S.Heart(o,n,h,height,scale,side)
    local a=h.seed%571/91
    return S.Sprite(o,n,h.x,h.y,(h.kind=="sharp" and 2.3 or 3.1)*(scale or 1),height,h.seed%2*0.5,h.kind=="sharp" and 0 or 0.5,0.5,0.5,math.cos(a),math.sin(a),side)
end
-- The bent points of a crack edge, both ends included.
function S.Line(f,ax,ay,bx,by,out,step)
    -- Always from the same end, so that the two cells beside it, and the piece that leaves, get the same points.
    if ax>bx or (ax==bx and ay>by) then ax,ay,bx,by=bx,by,ax,ay end
    local n=run(f,out,0,ax,ay,bx,by,step or S.STEP)
    out[n+1],out[n+2]=bend(f,bx,by)
    return n+2
end
-- Which stretches of the network show as cracks: a blow opens them as far as it had the force, those that run outward
-- farther than those that cross them, and in no two directions equally far. growth: a crack that creeps on afterwards.
function S.Reach(impacts,size,growth)
    local reach,count={},#impacts
    for i=1,count do reach[i]=size*(1+sqrt(impacts[i].energy/1500)/3)*(growth or 1) end
    return function(x,y,dx,dy)
        for i=1,count do
            local h=impacts[i]
            local ox,oy=x-h.x,y-h.y
            local d=sqrt(ox*ox+oy*oy)
            if d<1 then return true end
            local outward=(ox*dx+oy*dy)/d
            local own=0.95+0.35*noise(math.atan2(oy,ox)*2.4+40+h.seed%61,h.seed%53+0.5)
            if d<reach[i]*(0.60+0.55*outward*outward)*own then return true end
        end
        return false
    end
end
-- Whether glass still stands at a place of the pane.
function S.Stands(cells,x,y)
    for i=1,#cells do
        local poly=cells[i].poly or cells[i]
        local inside=true
        for k=1,#poly do
            local a,b=poly[k],poly[k%#poly+1]
            if (b[1]-a[1])*(y-a[2])-(b[2]-a[2])*(x-a[1])<0 then inside=false break end
        end
        if inside then return true end
    end
    return false
end
-- What a bullet leaves in glass that stands: a hole a finger wide, uneven, its line running clockwise (glass outside).
function S.Hole(h,scale)
    local points,corners={},9
    local start=h.seed%628/100
    for i=0,corners-1 do
        local a=start-i*2*math.pi/corners
        local r=(scale or 1)*(0.36+0.09*noise(i*1.7+h.seed%47,h.seed%31+0.5))
        points[i*2+1],points[i*2+2]=h.x+math.cos(a)*r,h.y+math.sin(a)*r
    end
    return {points,corners*2,true}
end

-- The network of a pane's edges ------------------------------------------------------------------------------------
-- Cells are convex and share lines, not whole edges: one long side may lie against three short ones. Every side is cut at
-- the corners that lie on it, so that each stretch ("atom") has one cell or two beside it: two is a crack, one is the rim
-- of a hole. Rims run with the glass on their left; stretches of one straight crack are one line again.
-- Returns points (x and y arrays), cracks {a, b, looseA, looseB} and rims {a, b} as point numbers, borders {a, b}.
-- wanted(x, y, dx, dy, length): whether a stretch with this middle and direction shows a crack. roots: the impacts; a
-- stretch that hangs together with none of them, nor with a hole, stays invisible: no crack begins in the middle of nowhere.
function S.Network(f,cells,wanted,roots)
    -- Two cells cut by different cracks round the same corner each their own way: points a hundredth apart are one.
    local px,py,known,count={},{},{},0
    local function id(p)
        local x,y=p[1],p[2]
        local gx,gy=floor(x*32),floor(y*32)
        for ix=gx-1,gx+1 do for iy=gy-1,gy+1 do
            local i=known[ix*1048576+iy]
            while i do
                if abs(px[i]-x)<0.012 and abs(py[i]-y)<0.012 then return i end
                i=known[-i]
            end
        end end
        count=count+1 px[count],py[count]=x,y
        local k=gx*1048576+gy
        known[-count]=known[k] known[k]=count
        return count
    end
    local sides,m={},0
    for _,c in ipairs(cells) do
        local poly=c.poly or c local n=#poly
        local before=id(poly[1]) local first=before
        for i=1,n do
            local now=i<n and id(poly[i+1]) or first
            if now~=before then sides[m+1],sides[m+2]=before,now m=m+2 end
            before=now
        end
    end
    -- Which points lie on a side: asked of the points in order of x or of y, whichever the side runs across.
    local byX,byY,xs,ys={},{},{},{}
    for i=1,count do byX[i],byY[i]=i,i end
    table.sort(byX,function(a,b) return px[a]<px[b] end) table.sort(byY,function(a,b) return py[a]<py[b] end)
    for i=1,count do xs[i],ys[i]=px[byX[i]],py[byY[i]] end
    local atoms,list,on,at={},{},{},{}
    for s=1,m,2 do
        local a,b=sides[s],sides[s+1]
        local ax,ay,dx,dy=px[a],py[a],px[b]-px[a],py[b]-py[a]
        local l=sqrt(dx*dx+dy*dy) dx,dy=dx/l,dy/l
        local lx,hx,ly,hy=min(ax,px[b])-0.02,max(ax,px[b])+0.02,min(ay,py[b])-0.02,max(ay,py[b])+0.02
        local k=0
        local order,values,low,high=byX,xs,lx,hx
        if hy-ly<hx-lx then order,values,low,high=byY,ys,ly,hy end
        local first,last=1,count+1
        while first<last do local mid=floor((first+last)/2) if values[mid]<low then first=mid+1 else last=mid end end
        for q=first,count do
            if values[q]>high then break end
            local i=order[q]
            local x,y=px[i],py[i]
            if x>=lx and x<=hx and y>=ly and y<=hy then
                local u,v=x-ax,y-ay
                local t=u*dx+v*dy
                if i~=a and i~=b and t>0.004 and t<l-0.004 and abs(v*dx-u*dy)<0.016 then -- by distance from the side's start
                    local j=k k=k+1
                    while j>0 and at[j]>t do on[j+1],at[j+1]=on[j],at[j] j=j-1 end
                    on[j+1],at[j+1]=i,t
                end
            end
        end
        on[k+1]=b
        local from=a
        for j=1,k+1 do
            local to=on[j]
            local lo,hi=min(from,to),max(from,to)
            local q=lo*65536+hi local atom=atoms[q]
            if atom then atom[3]=atom[3]+1 else atom={from,to,1} atoms[q]=atom list[#list+1]=atom end
            from=to
        end
    end
    local rims,borders,visible,ends={},{},{},{}
    for i=1,#list do
        local atom=list[i] local a,b=atom[1],atom[2]
        if atom[3]==1 then
            if onBorder(f,px[a],py[a],px[b],py[b]) then borders[#borders+1]=atom else rims[#rims+1]=atom end
        else
            local dx,dy=px[b]-px[a],py[b]-py[a] local l=sqrt(dx*dx+dy*dy)
            if not wanted or wanted((px[a]+px[b])/2,(py[a]+py[b])/2,dx/l,dy/l,l) then
                visible[#visible+1]=atom atom.dx,atom.dy=dx/l,dy/l
                ends[a]=ends[a] or {} ends[b]=ends[b] or {}
                ends[a][#ends[a]+1]=atom ends[b][#ends[b]+1]=atom
            end
        end
    end
    if roots then
        local open,seen,n={},{},0
        for i=1,#visible do for k=1,2 do
            local p=visible[i][k]
            if not seen[p] then for j=1,#roots do
                if (px[p]-roots[j].x)^2+(py[p]-roots[j].y)^2<4 then seen[p]=true n=n+1 open[n]=p break end
            end end
        end end
        for i=1,#rims do for k=1,2 do local p=rims[i][k] if ends[p] and not seen[p] then seen[p]=true n=n+1 open[n]=p end end end
        while n>0 do
            local p=open[n] n=n-1
            for _,atom in ipairs(ends[p]) do
                atom.held=true
                local q=atom[1]==p and atom[2] or atom[1]
                if not seen[q] then seen[q]=true n=n+1 open[n]=q end
            end
        end
        local kept={}
        for i=1,#visible do if visible[i].held then kept[#kept+1]=visible[i] end end
        visible,ends=kept,{}
        for i=1,#kept do for k=1,2 do local p=kept[i][k] ends[p]=ends[p] or {} ends[p][#ends[p]+1]=kept[i] end end
    end
    -- Join what runs on in a straight line. An end is loose where no other crack and no rim meets it.
    local rimmed={}
    for i=1,#rims do rimmed[rims[i][1]]=true rimmed[rims[i][2]]=true end
    for i=1,#borders do rimmed[borders[i][1]]=true rimmed[borders[i][2]]=true end
    local function onward(atom,point,dx,dy) -- the visible stretch that goes on from this end in direction (dx, dy)
        local best,least
        for _,other in ipairs(ends[point]) do
            if other~=atom and not other.done then
                local s=other[1]==point and 1 or -1
                local c=(other.dx*dx+other.dy*dy)*s
                if c>0.9992 and (not least or c>least) then best,least=other,c end
            end
        end
        return best
    end
    local cracks,between={},{}
    local function straight(a,b,n) -- what lies between keeps to the line, or the cracks that end there would hang beside it
        local x,y,dx,dy=px[a],py[a],px[b]-px[a],py[b]-py[a]
        local l=sqrt(dx*dx+dy*dy)
        for j=1,n do local p=between[j] if abs((py[p]-y)*dx-(px[p]-x)*dy)>0.03*l then return false end end
        return true
    end
    for i=1,#visible do
        local atom=visible[i]
        if not atom.done then
            atom.done=true
            local a,b,n=atom[1],atom[2],0
            local last=atom
            while true do
                local more=onward(last,b,atom.dx,atom.dy) if not more then break end
                local to=more[1]==b and more[2] or more[1]
                between[n+1]=b if not straight(a,to,n+1) then break end
                n=n+1 more.done=true last=more b=to
            end
            last=atom
            while true do
                local more=onward(last,a,-atom.dx,-atom.dy) if not more then break end
                local to=more[1]==a and more[2] or more[1]
                between[n+1]=a if not straight(to,b,n+1) then break end
                n=n+1 more.done=true last=more a=to
            end
            cracks[#cracks+1]={a,b,#ends[a]<2 and not rimmed[a],#ends[b]<2 and not rimmed[b]}
        end
    end
    return px,py,cracks,rims,borders
end
-- Walks the edge of what still stands: closed lines of point numbers with the glass on the left, and for each stretch
-- whether it is a rim. Where two pieces of glass touch in one point, each keeps its own line.
function S.Loops(px,py,rims,borders)
    local out,from={},{}
    local function add(atom,rim)
        local e={atom[1],atom[2],rim} out[#out+1]=e
        from[e[1]]=from[e[1]] or {} from[e[1]][#from[e[1]]+1]=e
    end
    for i=1,#rims do add(rims[i],true) end
    for i=1,#borders do add(borders[i],false) end
    local loops={}
    for i=1,#out do
        local e=out[i]
        if not e.used then
            local loop,start={},e[1]
            for _=1,#out+1 do
                e.used=true loop[#loop+1]=e
                if e[2]==start then break end
                local ax,ay=px[e[2]]-px[e[1]],py[e[2]]-py[e[1]]
                local best,least
                for _,n in ipairs(from[e[2]] or {}) do if not n.used then
                    -- The sharpest turn to the left keeps the same piece of glass on the left.
                    local bx,by=px[n[2]]-px[n[1]],py[n[2]]-py[n[1]]
                    local turn=math.atan2(ax*by-ay*bx,ax*bx+ay*by)
                    if not least or turn>least then best,least=n,turn end
                end end
                if not best then loop=nil break end
                e=best
            end
            if loop and #loop>2 then loops[#loops+1]=loop end
        end
    end
    return loops
end
-- The bent line of a loop: x and y in turn, and for each point whether the stretch that begins there is a rim.
function S.LoopLine(f,px,py,loop,step)
    local points,rim,n={},{},0
    for i=1,#loop do
        local e=loop[i]
        local ax,ay,bx,by=px[e[1]],py[e[1]],px[e[2]],py[e[2]]
        local before=n
        if e[3] then
            -- As S.Line has it, whichever way the edge is walked: the lattice is the same from both ends.
            n=run(f,points,n,ax,ay,bx,by,step or S.STEP)
        else points[n+1],points[n+2]=ax,ay n=n+2 end
        for j=before+1,n,2 do rim[(j+1)/2]=e[3] end
    end
    return points,n,rim
end
local function areaOf(p,n)
    local a=0
    for i=1,n,2 do local j=i+2 if j>n then j=1 end a=a+p[i]*p[j+1]-p[j]*p[i+1] end
    return a/2
end
S.AreaOf=areaOf
local function within(p,n,x,y)
    local inside=false
    local j=n-1
    for i=1,n,2 do
        local xi,yi,xj,yj=p[i],p[i+1],p[j],p[j+1]
        if (yi>y)~=(yj>y) and x<(xj-xi)*(y-yi)/(yj-yi)+xi then inside=not inside end
        j=i
    end
    return inside
end
-- Cuts a line with holes into triangles by clipping ears: outer runs with the glass on its left, holes the other way.
-- Returns point values and triples of indices into them (one index a point, from 1). At most 2,048 points.
function S.Triangulate(outer,outerCount,holes)
    local x,y,count={},{},0
    for i=1,outerCount,2 do count=count+1 x[count],y[count]=outer[i],outer[i+1] end
    -- Each hole is tied to the line before it by a cut from its rightmost point to the nearest point one can see.
    table.sort(holes,function(a,b) return a.right>b.right end)
    for _,h in ipairs(holes) do
        if count+h.count/2+2>2048 then break end
        local hx,hy=h.points[h.at],h.points[h.at+1]
        local best,least
        for i=1,count do
            local dx,dy=x[i]-hx,y[i]-hy
            local d=dx*dx+dy*dy
            if (not least or d<least) and dx>=-1e-6 then
                -- The corner must open towards the hole, and nothing may lie across the cut.
                local a,b=i>1 and i-1 or count,i<count and i+1 or 1
                local convex=(x[i]-x[a])*(y[b]-y[i])-(y[i]-y[a])*(x[b]-x[i])>=0
                local left=(x[i]-x[a])*(hy-y[a])-(y[i]-y[a])*(hx-x[a])>-1e-9
                local right=(x[b]-x[i])*(hy-y[i])-(y[b]-y[i])*(hx-x[i])>-1e-9
                local open if convex then open=left and right else open=left or right end
                if open then
                    local free=true
                    for j=1,count do
                        local k=j<count and j+1 or 1
                        if j~=i and k~=i then
                            local d1=(x[k]-x[j])*(hy-y[j])-(y[k]-y[j])*(hx-x[j])
                            local d2=(x[k]-x[j])*(y[i]-y[j])-(y[k]-y[j])*(x[i]-x[j])
                            local d3=(x[i]-hx)*(y[j]-hy)-(y[i]-hy)*(x[j]-hx)
                            local d4=(x[i]-hx)*(y[k]-hy)-(y[i]-hy)*(x[k]-hx)
                            if d1*d2<-1e-12 and d3*d4<-1e-12 then free=false break end
                        end
                    end
                    if free then best,least=i,d end
                end
            end
        end
        if best then
            local nx,ny,n={},{},0
            local function put(a,b) n=n+1 nx[n],ny[n]=a,b end
            for i=1,best do put(x[i],y[i]) end
            local p,c=h.points,h.count
            local j=h.at
            for _=1,c/2 do put(p[j],p[j+1]) j=j+2 if j>c then j=1 end end
            put(hx,hy)
            for i=best,count do put(x[i],y[i]) end
            x,y,count=nx,ny,n
        end
    end
    local after,before={},{}
    for i=1,count do after[i]=i<count and i+1 or 1 before[i]=i>1 and i-1 or count end
    local reflex={}
    local function cross(a,b,c) return (x[b]-x[a])*(y[c]-y[a])-(y[b]-y[a])*(x[c]-x[a]) end
    for i=1,count do reflex[i]=cross(before[i],i,after[i])<=0 end
    local triangles,t,left,i,misses={},0,count,1,0
    while left>2 do
        local a,c=before[i],after[i]
        local ear=not reflex[i]
        if ear then
            local ax,ay,bx,by,cx,cy=x[a],y[a],x[i],y[i],x[c],y[c]
            local j=after[c]
            while j~=a do
                if reflex[j] then
                    local px,py=x[j],y[j]
                    if (bx-ax)*(py-ay)-(by-ay)*(px-ax)>1e-9 and (cx-bx)*(py-by)-(cy-by)*(px-bx)>1e-9 and (ax-cx)*(py-cy)-(ay-cy)*(px-cx)>1e-9 then ear=false break end
                end
                j=after[j]
            end
        end
        if ear or misses>left then -- a line that folds over itself has no ear left: take the corner anyway, it is all but flat
            if ear or not reflex[i] then triangles[t+1],triangles[t+2],triangles[t+3]=a,i,c t=t+3 end
            after[a],before[c]=c,a left=left-1 misses=0
            reflex[a]=cross(before[a],a,c)<=0 reflex[c]=cross(a,c,after[c])<=0
            i=after[c]
        else i=c misses=misses+1 end
    end
    return x,y,triangles,t
end
-- Everything that still stands of a pane, as one body of glass: both faces with their holes, and the walls of every rim.
-- lines: {points, count, rims} each, closed: glass on the left; rims says for each stretch whether it is a rim (true: all).
-- rim, r: where the rims' walls go, when they are drawn apart. check: {cells, px, py, rims, borders}, to compare the result
-- with: corners that all but touch can leave a line open (one state in thirty of a pane shot to pieces), and then every cell
-- is drawn by itself.
-- Returns the new length of o and of rim.
-- How crushed the glass is at a place, 0 to 1: all of it where something struck, nothing a hand's breadth away.
local function crushed(f,x,y)
    local k=0
    for _,h in ipairs(f.hits) do
        local parts=h.parts
        for i=1,parts and #parts or 1 do
            local p=parts and parts[i] or h
            local d=sqrt((x-p.x)^2+(y-p.y)^2)-(parts and p.r or 2)
            if d<9 then k=max(k,1-max(0,d)/9) end
        end
    end
    return k
end
local wides={}
-- The flakes along the rim of a line: milky and up to three times as wide where it was struck.
local function flakes(f,rim,r,points,count,half,closed,along,rims)
    for i=1,count,2 do wides[(i+1)/2]=S.BAND*(1+2.2*crushed(f,points[i],points[i+1])) end
    return (S.Flakes(rim,r,points,count,half,closed,along,wides,rims))
end
function S.Sheet(f,o,n,rim,r,lines,half,check)
    local outers,holes={},{}
    local n0,r0=n,r
    for _,line in ipairs(lines) do
        local points,count,rims=line[1],line[2],line[3]
        local area=areaOf(points,count)
        if count>=6 and abs(area)>=0.02 then
            if area>0 then outers[#outers+1]={points=points,count=count,area=area,holes={}}
            else
                local at,right=1,-math.huge
                for i=1,count,2 do if points[i]>right then at,right=i,points[i] end end
                holes[#holes+1]={points=points,count=count,at=at,right=right}
            end
            -- The walls: rims have their own look; the pane's edge gets one of glass (a pane that stands free shows it).
            local along,two=0,{}
            for i=1,count,2 do
                local j=i+2 if j>count then j=1 end
                two[1],two[2],two[3],two[4]=points[i],points[i+1],points[j],points[j+1]
                if rims==true or rims[(i+1)/2] then
                    n,along=S.Walls(o,n,two,4,half,false,along)
                else n=S.Walls(o,n,two,4,half,false,0,0) end
            end
            if rim and (rims==true or next(rims)) then r=flakes(f,rim,r,points,count,half,true,0,rims) end
        end
    end
    for _,h in ipairs(holes) do
        local owner
        for _,p in ipairs(outers) do if within(p.points,p.count,h.points[h.at],h.points[h.at+1]) and (not owner or p.area<owner.area) then owner=p end end
        if owner then owner.holes[#owner.holes+1]=h end
    end
    local s,drawn=1/64,0
    for _,p in ipairs(outers) do
        local x,y,t,count=S.Triangulate(p.points,p.count,p.holes)
        for i=1,count,3 do
            local a,b,c=t[i],t[i+1],t[i+2]
            local ax,ay,bx,by,cx,cy=x[a],y[a],x[b],y[b],x[c],y[c]
            drawn=drawn+abs((bx-ax)*(cy-ay)-(by-ay)*(cx-ax))/2
            n=vertex(o,n,ax,ay,half,0,0,1,ax*s,ay*s) n=vertex(o,n,cx,cy,half,0,0,1,cx*s,cy*s) n=vertex(o,n,bx,by,half,0,0,1,bx*s,by*s)
            n=vertex(o,n,ax,ay,-half,0,0,-1,ax*s,ay*s) n=vertex(o,n,bx,by,-half,0,0,-1,bx*s,by*s) n=vertex(o,n,cx,cy,-half,0,0,-1,cx*s,cy*s)
        end
    end
    if not check then return n,r end
    local cells,area=check.cells,0
    for i=1,#cells do
        local poly=cells[i].poly or cells[i]
        for k=1,#poly do local a,b=poly[k],poly[k%#poly+1] area=area+(a[1]*b[2]-a[2]*b[1])/2 end
    end
    if abs(drawn-area)<=max(4,area*0.04) then return n,r end
    n,r=n0,r0
    local p,px,py,rims,borders={},check.px,check.py,check.rims,check.borders
    for i=1,#cells do local count,cx,cy,fill=S.Outline(f,cells[i].poly or cells[i],p,12) n=S.Faces(o,n,p,count,cx,cy,half,nil,fill) end
    for i=1,#rims+#borders do
        local e,rimmed=rims[i],true if not e then e,rimmed=borders[i-#rims],false end
        local count=4
        if rimmed then
            count=S.Line(f,px[e[1]],py[e[1]],px[e[2]],py[e[2]],p)
            if abs(p[1]-px[e[1]])+abs(p[2]-py[e[1]])>abs(p[1]-px[e[2]])+abs(p[2]-py[e[2]]) then -- walked from its other end
                for k=1,count/2-1,2 do p[k],p[k+1],p[count-k],p[count-k+1]=p[count-k],p[count-k+1],p[k],p[k+1] end
            end
        else p[1],p[2],p[3],p[4]=px[e[1]],py[e[1]],px[e[2]],py[e[2]] end
        if rim and rimmed then n=S.Walls(o,n,p,count,half,false,i*3) r=flakes(f,rim,r,p,count,half,false,i*3)
        else n=S.Walls(o,n,p,count,half,false,i*3) end
    end
    return n,r,true
end
-- All of it runs when glass breaks, not every frame: LuaJIT stays out of it (fracture.lua says why). The crumbs in flight are
-- written by vertex.
if jit and jit.off then jit.off(true,true) jit.on(vertex) end
return S
