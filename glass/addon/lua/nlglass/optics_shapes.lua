-- MIT. The bodies of the tool "Glass & Optics" as plain numbers: prisms, lenses, a ball, a cut gem and others. No engine names: server, client and tests
-- get the same ones. What the renderer needs of a body that bends light: it is closed (every edge belongs to exactly two triangles, at the same places), its
-- corners run clockwise seen from outside (Source's front), a flat face has flat normals, a round one the true surface's own at each corner, and the edges
-- between faces are sharp. Round faces are fine, for a coarse one shows its facets in the light it throws.
-- Lengths are units; the origin is the middle of the body. A lens has its axis along z, a prism its length along x and its edge on top.
-- GAP: how far a body stands off what it is put on, or two faces in one place would flicker.
local O={STRIDE=8,STEP=.25,AROUND=96,RINGS=24,ROUND=128,GAP=.1}
local sin,cos,tan,asin,sqrt,rad,pi=math.sin,math.cos,math.tan,math.asin,math.sqrt,math.rad,math.pi
local floor,min,max,abs=math.floor,math.min,math.max,math.abs

-- What can be made. sizes: key, default, least, most, step (none: a quarter of a unit), name, and what one sees of it. A lens is told by how much its faces are
-- curved, in percent of half a ball, so that a larger one keeps its form; how thick it gets follows (O.Lens). (N marks words for the translations.)
local function N(text) return text end
local CURVED=N("5: nearly flat. 100: half a ball. The rounder it is, the nearer the light meets.")
O.Shapes={
    {id="prism",name=N("Triangular prism"),sizes={{"length",90,4,512,nil,N("Length")},{"side",44,4,256,nil,N("Side")},
        {"angle",60,20,120,1,N("Angle at its edge (degrees)"),N("60 fans the colours out best. Wider: more and more light is thrown back inside.")}}},
    {id="biconvex",name=N("Magnifying lens (bulges on both sides)"),sizes={{"diameter",64,8,256,nil,N("Diameter")},{"curvature",33,5,100,1,N("Curvature (%)"),CURVED},
        {"rim",2,.5,64,nil,N("Thickness at the rim")}}},
    {id="biconcave",name=N("Spreading lens (curves inwards on both sides)"),sizes={{"diameter",64,8,256,nil,N("Diameter")},
        {"curvature",33,5,90,1,N("Curvature (%)"),N("The rounder it is, the wider it spreads the light.")},{"middle",4,.5,64,nil,N("Thickness in the middle")}}},
    {id="planoconvex",name=N("Lens with a flat side"),sizes={{"diameter",64,8,256,nil,N("Diameter")},{"curvature",55,5,100,1,N("Curvature (%)"),CURVED},
        {"rim",2,.5,64,nil,N("Thickness at the rim")}}},
    {id="sphere",name=N("Ball"),sizes={{"diameter",40,4,256,nil,N("Diameter")}}},
    {id="box",name=N("Cube or block"),sizes={{"length",40,1,512,nil,N("Length")},{"width",40,1,512,nil,N("Width")},{"height",40,1,512,nil,N("Height")}}},
    {id="pyramid",name=N("Pyramid"),sizes={{"side",56,4,512,nil,N("Side")},{"height",60,4,512,nil,N("Height")}}},
    {id="cone",name=N("Cone"),sizes={{"diameter",56,4,256,nil,N("Diameter")},{"height",72,4,512,nil,N("Height")}}},
    {id="cylinder",name=N("Cylinder"),sizes={{"diameter",32,4,256,nil,N("Diameter")},{"length",72,1,512,nil,N("Length")}}},
    {id="gem",name=N("Cut gem"),sizes={{"diameter",48,8,256,nil,N("Diameter")}}},
    {id="magnifier",name=N("Magnifying glass"),sizes={{"diameter",40,8,128,nil,N("Diameter")},{"curvature",25,5,60,1,N("Curvature (%)"),CURVED},
        {"handle",56,8,256,nil,N("Length of the handle")}}},
}
O.ById={}
for _,shape in ipairs(O.Shapes) do O.ById[shape.id]=shape end
function O.Defaults(id)
    local out={} for i,d in ipairs(O.ById[id].sizes) do out[i]=d[2] end
    return out
end
-- Sizes that somebody else named, as we take them: rounded to a quarter of a unit (or a whole degree or percent) and within what is allowed. Nothing for a
-- shape that is not there or for what is no number.
function O.Clean(id,sizes)
    local shape=O.ById[id] if not shape or type(sizes)~="table" then return end
    local out={}
    for i,d in ipairs(shape.sizes) do
        local v=sizes[i]
        if type(v)~="number" or v~=v or abs(v)>1e9 then return end
        local step=d[5] or O.STEP
        out[i]=min(d[4],max(d[3],floor(v/step+.5)*step))
    end
    return out
end
-- A lens by its numbers: half its width, the radius of its faces, how deep each of them is, and how thick it is in the middle.
function O.Lens(id,s)
    if id=="magnifier" then
        local a=s[1]/2 local c=s[2]/100 local radius=a/c local depth=radius-sqrt(max(0,radius*radius-a*a))
        local edge=max(.5,s[1]*.03)
        return a,radius,depth,edge+2*depth,edge
    end
    if id~="biconvex" and id~="biconcave" and id~="planoconvex" then return end
    local a=s[1]/2 local radius=a/(s[2]/100) local depth=radius-sqrt(max(0,radius*radius-a*a))
    return a,radius,depth,id=="biconvex" and s[3]+2*depth or id=="planoconvex" and s[3]+depth or s[3],id=="biconcave" and s[3]+2*depth or s[3]
end

-- Eight numbers a corner: place, normal, u, v (as in shape.lua).
local function vertex(o,n,x,y,z,nx,ny,nz,u,v)
    o[n+1],o[n+2],o[n+3],o[n+4],o[n+5],o[n+6],o[n+7],o[n+8]=x,y,z,nx,ny,nz,u,v
    return n+8
end
-- detail: 1 is what light needs. A ghost, and what only weighs a body, takes less.
local function count(whole,detail) return max(16,floor(whole*(detail or 1)/8+.5)*8) end
local function rings(whole,detail) return max(3,floor(whole*(detail or 1)+.5)) end

-- A body turned about its z axis. faces: each a list of places {r, z, nr, nz} along the outline; it runs from the axis at the bottom out and up to the axis at the
-- top (a ring: once round, against the clock), so that outside is on its right. Where r is 0 a fan closes it; the normal there is that of the triangle's middle, for the
-- tip of a cone has none of its own. Every other square is cut along its other diagonal: what the cut does to the light is the same to both sides then.
local function turn(o,n,faces,around)
    local c,s,mc,ms={},{},{},{}
    for i=0,around-1 do local a=2*pi*i/around c[i],s[i]=cos(a),sin(a) a=2*pi*(i+.5)/around mc[i],ms[i]=cos(a),sin(a) end
    for _,face in ipairs(faces) do
        local length,walked=0,0
        for k=1,#face-1 do length=length+sqrt((face[k+1][1]-face[k][1])^2+(face[k+1][2]-face[k][2])^2) end
        for k=1,#face-1 do
            local a,b=face[k],face[k+1]
            local ar,az,anr,anz,br,bz,bnr,bnz=a[1],a[2],a[3],a[4],b[1],b[2],b[3],b[4]
            local va=walked/length walked=walked+sqrt((br-ar)^2+(bz-az)^2) local vb=walked/length
            for i=0,around-1 do
                local j=(i+1)%around
                local ci,si,cj,sj=c[i],s[i],c[j],s[j]
                local u,w=i/around*4,(i+1)/around*4
                if ar==0 then
                    n=vertex(o,n,0,0,az,anr*mc[i],anr*ms[i],anz,(u+w)/2,va)
                    n=vertex(o,n,br*ci,br*si,bz,bnr*ci,bnr*si,bnz,u,vb) n=vertex(o,n,br*cj,br*sj,bz,bnr*cj,bnr*sj,bnz,w,vb)
                elseif br==0 then
                    n=vertex(o,n,ar*ci,ar*si,az,anr*ci,anr*si,anz,u,va) n=vertex(o,n,0,0,bz,bnr*mc[i],bnr*ms[i],bnz,(u+w)/2,vb)
                    n=vertex(o,n,ar*cj,ar*sj,az,anr*cj,anr*sj,anz,w,va)
                elseif i%2==0 then
                    n=vertex(o,n,ar*ci,ar*si,az,anr*ci,anr*si,anz,u,va) n=vertex(o,n,br*ci,br*si,bz,bnr*ci,bnr*si,bnz,u,vb)
                    n=vertex(o,n,br*cj,br*sj,bz,bnr*cj,bnr*sj,bnz,w,vb)
                    n=vertex(o,n,ar*ci,ar*si,az,anr*ci,anr*si,anz,u,va) n=vertex(o,n,br*cj,br*sj,bz,bnr*cj,bnr*sj,bnz,w,vb)
                    n=vertex(o,n,ar*cj,ar*sj,az,anr*cj,anr*sj,anz,w,va)
                else
                    n=vertex(o,n,ar*ci,ar*si,az,anr*ci,anr*si,anz,u,va) n=vertex(o,n,br*ci,br*si,bz,bnr*ci,bnr*si,bnz,u,vb)
                    n=vertex(o,n,ar*cj,ar*sj,az,anr*cj,anr*sj,anz,w,va)
                    n=vertex(o,n,br*ci,br*si,bz,bnr*ci,bnr*si,bnz,u,vb) n=vertex(o,n,br*cj,br*sj,bz,bnr*cj,bnr*sj,bnz,w,vb)
                    n=vertex(o,n,ar*cj,ar*sj,az,anr*cj,anr*sj,anz,w,va)
                end
            end
        end
    end
    return n
end
-- One face of a lens, from the axis to the rim or back, its rings evenly spaced in angle. at: where it meets the axis; way: 1 for a face that looks up, -1 for one
-- that looks down; bulge: 1 when it stands out, -1 when it is hollow; rim: the height of its edge.
local function dome(a,radius,at,rim,way,bulge,steps)
    local face,most={},asin(min(1,a/radius))
    for i=0,steps do
        local t=most*i/steps
        local r,z=radius*sin(t),at-way*bulge*radius*(1-cos(t))
        if i==0 then r,z=0,at elseif i==steps then r,z=a,rim end -- (the very numbers that the next face has)
        face[i+1]={r,z,bulge*sin(t),way*cos(t)}
    end
    if way>0 then for i=1,floor(#face/2) do face[i],face[#face+1-i]=face[#face+1-i],face[i] end end -- it runs back to the axis
    return face
end
local function wall(a,from,to) return {{a,from,1,0},{a,to,1,0}} end
local function floorOf(a,z) return {{0,z,0,-1},{a,z,0,-1}} end
local function lid(a,z) return {{a,z,0,1},{0,z,0,1}} end
local function lens(id,s,detail)
    local a,radius,depth,thick,edge=O.Lens(id,s)
    local steps=rings(O.RINGS,detail)
    if id=="planoconvex" then
        local low=-thick/2
        return {floorOf(a,low),wall(a,low,low+edge),dome(a,radius,thick/2,low+edge,1,1,steps)}
    end
    local bulge=id=="biconcave" and -1 or 1
    return {dome(a,radius,-thick/2,-edge/2,-1,bulge,steps),wall(a,-edge/2,edge/2),dome(a,radius,thick/2,edge/2,1,bulge,steps)}
end
local function ball(radius,rows)
    local face={}
    for i=0,rows do
        local t=pi*i/rows
        face[i+1]={radius*sin(t),-radius*cos(t),sin(t),-cos(t)}
    end
    face[1],face[rows+1]={0,-radius,0,-1},{0,radius,0,1}
    return {face}
end
-- Each ring of a cone has four fifths of the width of the one below: in one long triangle the normals of its edges would run together towards the tip, and the light
-- of a cone would show as many stripes as it has triangles.
local function cone(a,h,steps)
    local l=sqrt(a*a+h*h) local nr,nz=h/l,a/l
    local face,shrink={},.8^(20/steps)
    for i=0,steps do local k=shrink^i face[i+1]={a*k,h/2-h*k,nr,nz} end
    face[steps+2]={0,h/2,nr,nz}
    return {floorOf(a,-h/2),face}
end

-- A body with flat faces: what all planes leave. planes: nx, ny, nz, d with a unit normal that looks outwards and the origin inside; round: this face is a stretch of
-- a cylinder about z, and its corners have the cylinder's normals. Returns places (flat numbers) and faces: plane, and the numbers of its corners against the clock.
function O.Solid(planes,reach)
    local points,total,faces={},0,{}
    local near=reach*1e-6
    local function id(x,y,z) -- faces that meet in a corner each work it out for themselves: they get the same one
        for p=1,total*3,3 do
            if abs(points[p]-x)<near and abs(points[p+1]-y)<near and abs(points[p+2]-z)<near then return (p+2)/3 end
        end
        total=total+1 points[total*3-2],points[total*3-1],points[total*3]=x,y,z
        return total
    end
    for index,p in ipairs(planes) do
        local nx,ny,nz,d=p[1],p[2],p[3],p[4]
        -- Two directions along the plane; u, v and the normal are right-handed.
        local ux,uy,uz
        if abs(nz)<.9 then local l=sqrt(nx*nx+ny*ny) ux,uy,uz=-ny/l,nx/l,0 else local l=sqrt(nx*nx+nz*nz) ux,uy,uz=nz/l,0,-nx/l end
        local vx,vy,vz=ny*uz-nz*uy,nz*ux-nx*uz,nx*uy-ny*ux
        local r=reach*4
        local poly={{-r,-r},{r,-r},{r,r},{-r,r}}
        for other,q in ipairs(planes) do if other~=index and #poly>0 then
            local a,b=q[1]*ux+q[2]*uy+q[3]*uz,q[1]*vx+q[2]*vy+q[3]*vz
            local c=q[4]-d*(q[1]*nx+q[2]*ny+q[3]*nz)
            local kept={}
            for i=1,#poly do
                local s,e=poly[i],poly[i%#poly+1]
                local ds,de=a*s[1]+b*s[2]-c,a*e[1]+b*e[2]-c
                if ds<=0 then kept[#kept+1]=s end
                if ds<0 and de>0 or ds>0 and de<0 then local t=ds/(ds-de) kept[#kept+1]={s[1]+(e[1]-s[1])*t,s[2]+(e[2]-s[2])*t} end
            end
            poly=kept
        end end
        local face={plane=p,u={ux,uy,uz},v={vx,vy,vz}}
        for _,c in ipairs(poly) do
            local at=id(nx*d+ux*c[1]+vx*c[2],ny*d+uy*c[1]+vy*c[2],nz*d+uz*c[1]+vz*c[2])
            if at~=face[#face] and at~=face[1] then face[#face+1]=at end
        end
        if #face>=3 then faces[#faces+1]=face end
    end
    return points,faces
end
local function flat(o,n,points,faces)
    for _,face in ipairs(faces) do
        local p,u,v=face.plane,face.u,face.v
        local function corner(id)
            local x,y,z=points[id*3-2],points[id*3-1],points[id*3]
            local nx,ny,nz=p[1],p[2],p[3]
            if p.round then local l=sqrt(x*x+y*y) nx,ny,nz=x/l,y/l,0 end
            n=vertex(o,n,x,y,z,nx,ny,nz,(x*u[1]+y*u[2]+z*u[3])/64,(x*v[1]+y*v[2]+z*v[3])/64)
        end
        for i=2,#face-1 do corner(face[1]) corner(face[i+1]) corner(face[i]) end
    end
    return n
end
local function prismPlanes(s)
    local half=rad(s[3])/2
    local h=s[2]*cos(half) local c,k=cos(half),sin(half)
    return {{0,0,-1,h/2},{0,c,k,k*h/2},{0,-c,k,k*h/2},{1,0,0,s[1]/2},{-1,0,0,s[1]/2}},max(s[1],s[2])
end
local function boxPlanes(s)
    return {{1,0,0,s[1]/2},{-1,0,0,s[1]/2},{0,1,0,s[2]/2},{0,-1,0,s[2]/2},{0,0,1,s[3]/2},{0,0,-1,s[3]/2}},max(s[1],s[2],s[3])
end
local function pyramidPlanes(s)
    local l=sqrt(s[2]^2+s[1]^2/4) local n,z=s[2]/l,s[1]/2/l
    return {{0,0,-1,s[2]/2},{n,0,z,z*s[2]/2},{-n,0,z,z*s[2]/2},{0,n,z,z*s[2]/2},{0,-n,z,z*s[2]/2}},max(s[1],s[2])
end
-- The round brilliant, the cut that throws back most of the light: a table of 57 % of the width, the crown at 34.5 degrees, the pavilion at 40.75, stars halfway
-- down the crown and the lower halves 77 % of the way to the point. Its girdle is round and 3.5 % thick at the corners.
local CUT={table=.57,crown=34.5,pavilion=40.75,star=.5,lower=.77,girdle=.07,around=64}
function O.Brilliant(width)
    local k=width/2
    local planes={}
    local function at(r,turned,z) local a=rad(turned) return {r*k*cos(a),r*k*sin(a),z*k} end
    local function plane(p,q,r) -- through three places; it looks away from the middle
        local ax,ay,az,bx,by,bz=q[1]-p[1],q[2]-p[2],q[3]-p[3],r[1]-p[1],r[2]-p[2],r[3]-p[3]
        local x,y,z=ay*bz-az*by,az*bx-ax*bz,ax*by-ay*bx
        local l=sqrt(x*x+y*y+z*z) local d=(x*p[1]+y*p[2]+z*p[3])/l
        if d<0 then l,d=-l,-d end
        planes[#planes+1]={x/l,y/l,z/l,d}
    end
    local half,up,down=CUT.girdle/2,tan(rad(CUT.crown)),tan(rad(CUT.pavilion))
    local eighth=cos(rad(22.5))
    local top=half+(1-CUT.table)*up
    local inner=CUT.table*eighth local star=inner+CUT.star*(1-inner)
    local starZ=half+up*(1-star*eighth)
    local ridge=1-CUT.lower local ridgeZ=-half-down*(1-ridge*eighth)
    planes[1]={0,0,1,top*k}
    for i=0,7 do
        local a=i*45
        local s,l,g,h,e=at(star,a+22.5,starZ),at(ridge,a+22.5,ridgeZ),at(1,a,half),at(1,a+22.5,half),at(1,a+45,half)
        local function under(p) return {p[1],p[2],-p[3]} end
        plane(at(CUT.table,a,top),at(CUT.table,a+45,top),s) -- a star
        local c,z=sin(rad(CUT.crown)),cos(rad(CUT.crown))
        planes[#planes+1]={c*cos(rad(a)),c*sin(rad(a)),z,(c+z*half)*k} -- the kite below a corner of the table
        plane(s,g,h) plane(s,h,e) -- the upper halves
        c,z=sin(rad(CUT.pavilion)),cos(rad(CUT.pavilion))
        planes[#planes+1]={c*cos(rad(a)),c*sin(rad(a)),-z,(c+z*half)*k}
        plane(l,under(g),under(h)) plane(l,under(h),under(e)) -- and the lower ones
    end
    for i=0,CUT.around-1 do
        local a=2*pi*(i+.5)/CUT.around
        planes[#planes+1]={cos(a),sin(a),0,k*cos(pi/CUT.around),round=true}
    end
    return planes,width
end
local SOLIDS={prism=prismPlanes,box=boxPlanes,pyramid=pyramidPlanes,gem=function(s) return O.Brilliant(s[1]) end}
-- The gem stands with its point on z = 0 less this: the middle between point and table.
local function centred(id,points)
    if id~="gem" then return end
    local low,high=math.huge,-math.huge
    for i=3,#points,3 do low,high=min(low,points[i]),max(high,points[i]) end
    for i=3,#points,3 do points[i]=points[i]-(low+high)/2 end
end

-- The magnifying glass: the rim's middle, half its width and height; from where to where the neck and the grip of the handle go, and how thick they are.
local function holder(s)
    local a,_,_,_,edge=O.Lens("magnifier",s)
    local w=max(.6,s[1]*.045) local h=max(edge*.9,w*1.15)
    local ring=a+w*.45
    local from=ring+w*.5
    return {ring=ring,w=w,h=h,from=from,grip=from+max(1.5,s[1]*.09),to=from+max(1.5,s[1]*.09)+s[3],neck=h*.62,thick=h*1.12+s[3]*.012}
end
-- What was turned about z, laid along x: a quarter turn about y, so that nothing is mirrored.
local function along(o,from,to)
    for i=from,to-8,8 do
        local x,z,nx,nz=o[i+1],o[i+3],o[i+4],o[i+6]
        o[i+1],o[i+3],o[i+4],o[i+6]=z,-x,nz,-nx
    end
end
-- A handle's grip: a gentle swelling between two round ends.
local function grip(m,steps)
    local face,l,r={},m.to-m.grip,m.thick
    local round=min(r*.9,l*.25)
    local function radius(t) return r*(.80+.20*sin(pi*min(1,max(0,t*1.15)))) end -- t: from 0 at the neck to 1 at the end
    local function slope(t) return t*1.15<1 and r*.20*cos(pi*t*1.15)*pi*1.15/l or 0 end
    local function put(x,y,nx,ny) face[#face+1]={y,m.grip+x,nx,ny} end
    local first,last=radius(round/l),radius(1-round/l)
    local quarter=max(4,floor(steps/3))
    for i=0,quarter do local t=pi/2*i/quarter put(round*(1-cos(t)),i==0 and 0 or first*sin(t),i==0 and 0 or sin(t)/first,-cos(t)/round) end
    for i=1,steps-1 do
        local x=round+(l-2*round)*i/steps
        put(x,radius(x/l),1,-slope(x/l))
    end
    for i=quarter,0,-1 do local t=pi/2*i/quarter put(l-round*(1-cos(t)),i==0 and 0 or last*sin(t),i==0 and 0 or sin(t)/last,cos(t)/round) end
    for _,p in ipairs(face) do local q=sqrt(p[3]^2+p[4]^2) p[3],p[4]=p[3]/q,p[4]/q end
    return {face}
end
local function ringOf(m,steps)
    local face={}
    for i=0,steps do
        local t=2*pi*(i%steps)/steps
        local x,z=cos(t)/m.w,sin(t)/m.h local l=sqrt(x*x+z*z)
        face[i+1]={m.ring+m.w*cos(t),m.h*sin(t),x/l,z/l}
    end
    return {face}
end

-- The body as triangles: a list of parts {kind, numbers, how many numbers}. kind: "glass", or what holds it: "brass" or "grip". detail: see count.
function O.Build(id,s,detail)
    local o,n={},0
    local planes=SOLIDS[id]
    if planes then
        local points,faces=O.Solid(planes(s)) centred(id,points)
        return {{"glass",o,flat(o,0,points,faces)}}
    end
    if id=="sphere" then return {{"glass",o,turn(o,0,ball(s[1]/2,count(O.AROUND,detail)/2),count(O.AROUND,detail))}} end
    if id=="cone" then return {{"glass",o,turn(o,0,cone(s[1]/2,s[2],rings(20,detail)),count(O.ROUND,detail))}} end
    if id=="cylinder" then
        local a,h=s[1]/2,s[2]/2
        return {{"glass",o,turn(o,0,{floorOf(a,-h),wall(a,-h,h),lid(a,h)},count(O.ROUND,detail))}}
    end
    n=turn(o,0,lens(id,s,detail),count(O.AROUND,detail))
    local parts={{"glass",o,n}}
    if id=="magnifier" then
        local m,brass,dark=holder(s),{},{}
        local k=turn(brass,0,ringOf(m,rings(10,detail)*2),count(O.AROUND,detail))
        local from=k
        k=turn(brass,k,{floorOf(m.neck,m.from),wall(m.neck,m.from,m.grip+m.thick*.5),lid(m.neck,m.grip+m.thick*.5)},count(32,detail)) along(brass,from,k)
        local d=turn(dark,0,grip(m,rings(24,detail)),count(32,detail)) along(dark,0,d)
        parts[2],parts[3]={"brass",brass,k},{"grip",dark,d}
    end
    return parts
end

-- What the engine's physics take: convex parts, each a flat list of places on or inside the body.
local function add(out,x,y,z) local n=#out out[n+1],out[n+2],out[n+3]=x,y,z end
local function hoop(out,r,z,around) for i=0,around-1 do local a=2*pi*i/around add(out,r*cos(a),r*sin(a),z) end end
-- A ball: the corners of an icosahedron and three more on each of its edges and in each of its faces, 162 in all.
local function geodesic(out,radius,cut)
    local g=(1+sqrt(5))/2
    local corners={{-1,g,0},{1,g,0},{-1,-g,0},{1,-g,0},{0,-1,g},{0,1,g},{0,-1,-g},{0,1,-g},{g,0,-1},{g,0,1},{-g,0,-1},{-g,0,1}}
    local faces={{1,12,6},{1,6,2},{1,2,8},{1,8,11},{1,11,12},{2,6,10},{6,12,5},{12,11,3},{11,8,7},{8,2,9},{4,10,5},{4,5,3},{4,3,7},{4,7,9},{4,9,10},{5,10,6},{3,5,12},{7,3,11},{9,7,8},{10,9,2}}
    local seen={}
    for _,f in ipairs(faces) do
        local a,b,c=corners[f[1]],corners[f[2]],corners[f[3]]
        for i=0,cut do for j=0,cut-i do
            local k=cut-i-j
            local x,y,z=a[1]*i+b[1]*j+c[1]*k,a[2]*i+b[2]*j+c[2]*k,a[3]*i+b[3]*j+c[3]*k
            local l=radius/sqrt(x*x+y*y+z*z) x,y,z=x*l,y*l,z*l
            local key=floor(x/radius*1e4+.5)..":"..floor(y/radius*1e4+.5)..":"..floor(z/radius*1e4+.5)
            if not seen[key] then seen[key]=true add(out,x,y,z) end
        end end
    end
    return out
end
-- One stretch of a ring: between two directions, two radii and, at each of them, two heights.
local function wedge(a0,a1,r0,h0,r1,h1)
    local out={}
    for _,a in ipairs({a0,a1}) do for _,side in ipairs({-1,1}) do
        add(out,r0*cos(a),r0*sin(a),side*h0) add(out,r1*cos(a),r1*sin(a),side*h1)
    end end
    return out
end
local function bulged(id,s,around)
    local out={}
    local a,radius,_,thick,edge=O.Lens(id,s)
    local most=asin(min(1,a/radius))
    local low=id=="planoconvex" and -thick/2 or -edge/2 local high=low+edge
    hoop(out,a,low,around) hoop(out,a,high,around)
    local steep=most>.8
    for i,k in ipairs(steep and {3/4,1/2,1/4} or {2/3,1/3}) do
        local r,z,corners=radius*sin(most*k),high+radius*(cos(most*k)-cos(most)),steep and around*(4-i)/3 or around/2
        hoop(out,r,z,corners) if id~="planoconvex" then hoop(out,r,-z,corners) end
    end
    add(out,0,0,thick/2) if id~="planoconvex" then add(out,0,0,-thick/2) end
    return out
end
function O.Physics(id,s)
    local out={}
    local planes=SOLIDS[id]
    if planes then
        local points=O.Solid(planes(s)) centred(id,points)
        if id~="gem" then return {points} end
        for i=1,#points,3 do -- of the round girdle every fourth corner
            local x,y,z=points[i],points[i+1],points[i+2]
            local r=sqrt(x*x+y*y)/(s[1]/2)
            local turned=math.atan2(y,x)*16/(2*pi)
            if r<.999 or abs(turned-floor(turned+.5))<.01 then add(out,x,y,z) end
        end
        return {out}
    end
    if id=="sphere" then return {geodesic(out,s[1]/2,4)} end
    if id=="cone" then hoop(out,s[1]/2,-s[2]/2,32) add(out,0,0,s[2]/2) return {out} end
    if id=="cylinder" then hoop(out,s[1]/2,-s[2]/2,32) hoop(out,s[1]/2,s[2]/2,32) return {out} end
    if id=="biconvex" or id=="planoconvex" then return {bulged(id,s,24)} end
    if id=="biconcave" then
        -- Hollow on both sides: a plate in the middle and two rings of blocks round it. A block's faces touch the glass's from within: those of the inner ring halfway
        -- out, those of the outer one near the rim, for on that the lens lies.
        local a,radius,_,thick=O.Lens(id,s)
        local function line(r0,r1,at)
            local m=r0+(r1-r0)*at local fall=sqrt(radius*radius-m*m) local h,rise=thick/2+radius-fall,m/fall
            return h+rise*(r0-m),h+rise*(r1-m)
        end
        local inner,outer=a*.36,a*.8 -- (the corners of a block that is turned about the axis lie farther in than its middle: these leave room for that)
        hoop(out,inner,-thick/2,16) hoop(out,inner,thick/2,16)
        local parts={out}
        for _,ring in ipairs({{inner,outer,8,.5},{outer,a,16,.75}}) do
            local h0,h1=line(ring[1],ring[2],ring[4])
            for i=0,ring[3]-1 do parts[#parts+1]=wedge(2*pi*i/ring[3],2*pi*(i+1)/ring[3],ring[1],h0,ring[2],h1) end
        end
        return parts
    end
    -- The magnifying glass: lens, rim and handle. It lies on its rim and on its grip: both are as high as one sees them.
    local m=holder(s) local parts,around={bulged(id,s,24)},16
    for i=0,around-1 do
        local b={}
        for j=i,i+1 do
            local x,y=cos(2*pi*j/around),sin(2*pi*j/around)
            for k=0,7 do local a=2*pi*k/8 local r=m.ring+m.w*cos(a) add(b,r*x,r*y,m.h*sin(a)) end
        end
        parts[#parts+1]=b
    end
    local function rod(rings) local b={} for _,p in ipairs(rings) do for i=0,7 do local a=2*pi*i/8 add(b,p[1],p[2]*cos(a),p[2]*sin(a)) end end parts[#parts+1]=b end
    local t,l=m.thick,m.to-m.grip local round=min(t*.9,l*.25) -- (the outline of `grip`)
    rod({{m.from,m.neck},{m.grip+t*.5,m.neck}})
    rod({{m.grip+round*.29,t*.56},{m.grip+round,t*.8},{m.grip+l*.43,t},{m.to-round,t*.8},{m.to-round*.29,t*.56}})
    return parts
end

-- What a body holds: its volume and its outside, in units; those of the glass alone and, for the magnifying glass, those of what holds it. From a coarse body: it is
-- a matter of weight.
function O.Measure(id,s)
    local volume,area,rest=0,0,0
    for _,part in ipairs(O.Build(id,s,.34)) do
        local o,v,a=part[2],0,0
        for i=0,part[3]-24,24 do
            local ax,ay,az,bx,by,bz,cx,cy,cz=o[i+1],o[i+2],o[i+3],o[i+9],o[i+10],o[i+11],o[i+17],o[i+18],o[i+19]
            v=v-(ax*(by*cz-bz*cy)+ay*(bz*cx-bx*cz)+az*(bx*cy-by*cx))/6 -- (clockwise)
            local ux,uy,uz,wx,wy,wz=bx-ax,by-ay,bz-az,cx-ax,cy-ay,cz-az
            local x,y,z=uy*wz-uz*wy,uz*wx-ux*wz,ux*wy-uy*wx a=a+sqrt(x*x+y*y+z*z)/2
        end
        if part[1]=="glass" then volume,area=volume+v,area+a else rest=rest+v end
    end
    return volume,area,rest
end

-- Where the light meets. A thick lens (or a ball, or a rod, which draws a line): how far behind its last face, and its focal length. Less than nothing: it spreads, as if it
-- came from there. Nothing for what is no lens. index: how strongly the glass bends light.
function O.Focus(id,s,index)
    local r1,r2,d -- the faces' radii, one that bulges against the light counting as more than nothing; and how thick it is
    if id=="sphere" or id=="cylinder" then r1,r2,d=s[1]/2,-s[1]/2,s[1]
    else
        local _,radius,_,thick=O.Lens(id,s)
        if not radius then return end
        d=thick
        if id=="planoconvex" then r1,r2=radius,math.huge elseif id=="biconcave" then r1,r2=-radius,radius else r1,r2=radius,-radius end
    end
    if index<1.0005 then return math.huge,math.huge end
    local power=(index-1)*(1/r1-1/r2+(index-1)*d/(index*r1*r2))
    if abs(power)<1e-9 then return math.huge,math.huge end
    return (1-(index-1)*d/(index*r1))/power,1/power
end
-- By how much a prism turns light that goes through it evenly, in degrees: the least it can. Nothing when no light gets out on the other side.
function O.Turned(angle,index)
    local k=index*sin(rad(angle)/2)
    if k>=1 then return end
    return math.deg(2*asin(k))-angle
end

-- How a body may stand. up: which way of its own looks away from what it stands on; ahead: which one looks at whoever puts it there. The first is the usual one.
local PX,PY,PZ,NX,NZ={1,0,0},{0,1,0},{0,0,1},{-1,0,0},{0,0,-1}
local POSES={
    prism={{PZ,PY,N("Lying on a side")},{PX,PZ,N("Standing on its end")}},
    biconvex={{PY,PZ,N("Standing on its rim")},{PZ,PX,N("Lying flat")}},
    sphere={{PZ,PX}},box={{PZ,PX}},
    pyramid={{PZ,PX,N("Point up")},{NZ,PX,N("Point down")}},
    cylinder={{PZ,PX,N("Standing on its end")},{PY,PX,N("Lying on a side")}},
    gem={{PZ,PX,N("Point down")},{NZ,PX,N("Point up")}},
    magnifier={{NX,PZ,N("Held up by its handle")},{PZ,PX,N("Lying flat")}},
}
POSES.biconcave,POSES.planoconvex,POSES.cone=POSES.biconvex,POSES.biconvex,POSES.pyramid
function O.Poses(id) return POSES[id] end
-- How far a body reaches in a direction of its own.
function O.Reach(id,s,x,y,z)
    local most=-math.huge
    for _,part in ipairs(O.Build(id,s,.34)) do
        local o=part[2]
        for i=0,part[3]-8,8 do most=max(most,o[i+1]*x+o[i+2]*y+o[i+3]*z) end
    end
    return most
end
-- Where a body goes that somebody puts on a surface. at: the place on it, normal: which way it looks, eye: where the eyes of whoever puts it there are (each with x, y
-- and z). It turns to them; on a wall, where that would turn it about with each small step, upwards. Returns its origin, and which way its own x and z axes look.
local asked={}
function O.Place(id,s,pose,at,normal,eye)
    local p=POSES[id][pose] or POSES[id][1]
    local up,ahead=p[1],p[2]
    local nx,ny,nz=normal.x,normal.y,normal.z
    local ax,ay,az=0,0,1
    if abs(nz)>.7 then ax,ay,az=eye.x-at.x,eye.y-at.y,eye.z-at.z end
    local k=ax*nx+ay*ny+az*nz ax,ay,az=ax-nx*k,ay-ny*k,az-nz*k
    local l=sqrt(ax*ax+ay*ay+az*az)
    if l<1e-3 then ax,ay,az=1-nx*nx,-nx*ny,-nx*nz l=sqrt(ax*ax+ay*ay+az*az) end -- (right below the eyes)
    ax,ay,az=ax/l,ay/l,az/l
    local wx,wy,wz=ny*az-nz*ay,nz*ax-nx*az,nx*ay-ny*ax
    local tx,ty,tz=up[2]*ahead[3]-up[3]*ahead[2],up[3]*ahead[1]-up[1]*ahead[3],up[1]*ahead[2]-up[2]*ahead[1]
    local function world(i) -- one of its own axes
        local a,b,c=up[i],ahead[i],i==1 and tx or i==2 and ty or tz
        return nx*a+ax*b+wx*c,ny*a+ay*b+wy*c,nz*a+az*b+wz*c
    end
    local key=id.." "..table.concat(s," ").." "..(pose or 1)
    if asked.key~=key then asked.key,asked.reach=key,O.Reach(id,s,-up[1],-up[2],-up[3]) end
    local off=asked.reach+O.GAP
    local fx,fy,fz=world(1) local ux,uy,uz=world(3)
    return at.x+nx*off,at.y+ny*off,at.z+nz*off,fx,fy,fz,ux,uy,uz
end
return O
