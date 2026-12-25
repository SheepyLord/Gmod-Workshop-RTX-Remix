-- MIT. Local piece geometry and immutable settled meshes, as plain numbers. No entity is needed for drawing.
-- A piece has two surfaces: a closed body of glass, and white flakes along its broken edge. A chip smaller than a fingernail
-- (two square units) is all edge, one of a dozen shapes made once: nobody can tell that it does not fit its hole. A clump
-- of tempered glass is all web: hundreds of dice that still hold together, white, one surface.
local S,L=NLGlass.Shape,NLGlass.Look
-- WEB: units a repeat of the web's picture. FLAKED: from this size on a piece shows flakes along its edge.
local M={CHIP=2,CHIPS=12,WEB=24,FLAKED=3}
local points,scratch={},{}
local function bounded(v,limit) return isnumber(v) and v==v and math.abs(v)<=limit end
-- fine: false for what is far away: its corners are bent, the lines between them are not. craze: a clump of tempered glass.
function M.Geometry(poly,thickness,color,field,fine,craze)
    if type(poly)~="table" or #poly<3 or #poly>64 or not isnumber(thickness) or
        thickness~=thickness or thickness<.01 or thickness>64 then return nil end
    local cx,cy,area,count=0,0,0,#poly
    for i,p in ipairs(poly) do
        if type(p)~="table" then return nil end
        local x,y=p[1] or p.x,p[2] or p.y
        local q=poly[i%count+1]
        if type(q)~="table" or not bounded(x,8192) or not bounded(y,8192) then return nil end
        local nx,ny=q[1] or q.x,q[2] or q.y
        if not bounded(nx,8192) or not bounded(ny,8192) then return nil end
        local cross=x*ny-nx*y
        area,cx,cy=area+cross,cx+(x+nx)*cross,cy+(y+ny)*cross
    end
    if area<.0001 then return nil end -- counter-clockwise, nondegenerate
    cx,cy,area=cx/(3*area),cy/(3*area),area/2
    local half,radius2,hull=thickness/2,0,{}
    for i,p in ipairs(poly) do
        local x,y=(p[1] or p.x)-cx,(p[2] or p.y)-cy
        if math.abs(x)>1024 or math.abs(y)>1024 then return nil end
        local q,r=poly[i%count+1],poly[(i+1)%count+1]
        local ax,ay,bx,by=(q[1] or q.x)-cx-x,(q[2] or q.y)-cy-y,(r[1] or r.x)-cx-x,(r[2] or r.y)-cy-y
        if ax*ax+ay*ay<.000001 or ax*by-ay*bx<-.0001*math.sqrt(ax*ax+ay*ay) then return nil end
        radius2=math.max(radius2,x*x+y*y+half*half)
        hull[#hull+1],hull[#hull+2]=Vector(x,y,-half),Vector(x,y,half)
    end
    local g={hull=hull,center=Vector(cx,cy,0),radius=math.sqrt(radius2),mass=area*thickness*.0254^3*2500,area=area,color=color,
        glass={},rim={},glassCount=0,rimCount=0}
    craze=craze and L.Traced
    if L.Traced and area<M.CHIP and not craze then
        g.chip=math.floor(math.abs(cx*7.3+cy*3.1))%M.CHIPS+1 g.scale=math.sqrt(area)
        g.size=#M.Chips()[g.chip]/8
        return g
    end
    local n,mx,my,fill=0,0,0
    if field then
        field.dice=craze or nil
        n,mx,my,fill=S.Outline(field,poly,points,fine==false and 1e6 or craze and 1 or nil)
        field.dice=nil
        mx,my=mx-cx,my-cy
        for i=1,n,2 do points[i],points[i+1]=points[i]-cx,points[i+1]-cy end
        if fill then local x,y=fill[1],fill[2] for i=1,#x do x[i],y[i]=x[i]-cx,y[i]-cy end end
    else for i,p in ipairs(poly) do points[n+1],points[n+2]=(p[1] or p.x)-cx,(p[2] or p.y)-cy n=n+2 end end
    if craze then
        g.craze=true
        g.rimCount=S.Walls(g.rim,S.Faces(g.rim,0,points,n,mx,my,half,M.WEB,fill,cx,cy,true),points,n,half,true,cx+cy,nil,M.WEB,true)
        g.size=g.rimCount/8
        return g
    end
    -- A shard is a closed body of glass, sides too: the renderer draws them as threads that gather the light, and tells them
    -- from a face's long thin triangles by their normals, which must lean. Only the flakes along the edge are white.
    g.glassCount=S.Faces(g.glass,0,points,n,mx,my,half,nil,fill,nil,nil,true)
    g.faces=g.glassCount -- four corners of the one face, four of the other, and so on; its walls come behind them
    if L.Traced then
        g.glassCount=S.Walls(g.glass,g.glassCount,points,n,half,true,cx+cy,nil,nil,true) g.rimCount=0
        if area>=M.FLAKED and fine~=false then g.rimCount=S.Flakes(g.rim,g.rimCount,points,n,half,true,cx+cy) end
    else g.glassCount=S.Walls(g.glass,g.glassCount,points,n,half,true,0,0,nil,true) end
    g.size=(g.glassCount+g.rimCount)/8
    return g
end
-- Chips: flat, three to five corners, an area of one square unit. Their edge material needs no faces of glass.
local chips
function M.Chips()
    if chips then return chips end
    local made={}
    local random=NLGlass.Fracture.Generator(20261)
    for k=1,M.CHIPS do
        local corners,p,area=3+random(3),{},0
        for i=1,corners do
            local a=(i-1+random(700)/1000)/corners*2*math.pi local r=(650+random(700))/1000
            p[i*2-1],p[i*2]=math.cos(a)*r*(1+random(500)/1000),math.sin(a)*r
        end
        for i=1,corners do local j=i%corners+1 area=area+(p[i*2-1]*p[j*2]-p[j*2-1]*p[i*2])/2 end
        local s,cx,cy=1/math.sqrt(math.max(.2,math.abs(area))),0,0
        for i=1,corners*2 do p[i]=p[i]*s end
        for i=1,corners do cx=cx+p[i*2-1]/corners cy=cy+p[i*2]/corners end
        for i=1,corners do p[i*2-1],p[i*2]=p[i*2-1]-cx,p[i*2]-cy end
        local o={} local half=.13+random(100)/1000
        -- Quads, as every edge is: fans from the middle, two stretches of the outline each. The picture is broken glass there.
        local n=0
        local function corner(i,side)
            local x,y=0,0 if i>0 then i=(i-1)%corners+1 x,y=p[i*2-1],p[i*2] end
            n=S.Vertex(o,n,x,y,half*side,0,0,side,x/S.EDGE+k*.07,.25+y*.1)
        end
        for i=1,corners,2 do
            local last=math.min(i+2,corners+1)
            corner(0,1) corner(last,1) corner(i+1,1) corner(i,1)
            corner(0,-1) corner(i,-1) corner(i+1,-1) corner(last,-1)
        end
        S.Walls(o,n,p,corners*2,half,true,k,.2,nil,true)
        made[k]=o
    end
    chips=made
    return chips
end
local chipMeshes={}
function M.ChipMesh(index)
    local m=chipMeshes[index]
    if not m then local o=M.Chips()[index] m=L.Upload(o,#o,nil,true) chipMeshes[index]=m end
    return m
end
function M.Group(fragments,color)
    local parts,mass,cx,cy,area={},0,0,0,0
    for _,f in ipairs(fragments) do
        local g=M.Geometry(f.poly,f.drawn or f.thickness,color,f.field,false,f.craze)
        if not g then return end
        parts[#parts+1]=g;mass=mass+g.mass;area=area+g.area
        cx,cy=cx+g.center.x*g.mass,cy+g.center.y*g.mass
    end
    cx,cy=cx/mass,cy/mass
    local out={hulls={},center=Vector(cx,cy,0),radius=0,mass=mass,area=area,color=color,glass={},rim={},glassCount=0,rimCount=0,craze=parts[1].craze}
    local function add(from,count,to,at,dx,dy,scale,first)
        for i=first or 0,count-8,8 do
            to[at+1],to[at+2],to[at+3]=from[i+1]*scale+dx,from[i+2]*scale+dy,from[i+3]*scale
            to[at+4],to[at+5],to[at+6],to[at+7],to[at+8]=from[i+4],from[i+5],from[i+6],from[i+7],from[i+8] at=at+8
        end
        return at
    end
    for _,g in ipairs(parts) do
        local dx,dy=g.center.x-cx,g.center.y-cy
        out.radius=math.max(out.radius,math.sqrt(dx*dx+dy*dy)+g.radius)
        if g.chip then local o=M.Chips()[g.chip] out.rimCount=add(o,#o,out.rim,out.rimCount,dx,dy,g.scale)
        else
            out.glassCount=add(g.glass,g.faces or g.glassCount,out.glass,out.glassCount,dx,dy,1)
            out.rimCount=add(g.rim,g.rimCount,out.rim,out.rimCount,dx,dy,1)
        end
        for _,p in ipairs(g.hull) do p:SetUnpacked(p.x+dx,p.y+dy,p.z) end
        out.hulls[#out.hulls+1]=g.hull
    end
    out.faces=out.glassCount
    for _,g in ipairs(parts) do if g.faces then out.glassCount=add(g.glass,g.glassCount,out.glass,out.glassCount,g.center.x-cx,g.center.y-cy,1,g.faces) end end
    out.size=(out.glassCount+out.rimCount)/8
    return out
end
-- The meshes of a piece: its glass and its edge. A chip's mesh is everybody's and never destroyed with a piece. From the moment it leaves its frame a
-- shard is one thin sheet with its walls as an edge, in the air as in a pile (append below says why), so that nothing changes when it comes to rest.
local sheet,edge={},{}
function M.Build(g)
    if g.chip then return nil,M.ChipMesh(g.chip) end
    local glass,n,line,m=g.glass,g.glassCount,g.rim,g.rimCount
    if L.Traced and g.faces then
        glass,line,n,m=sheet,edge,0,0
        for i=0,g.faces-64,64 do for k=1,32 do sheet[n+k]=g.glass[i+k] end n=n+32 end
        for i=1,g.rimCount do edge[i]=g.rim[i] end m=g.rimCount
        for i=g.faces+1,g.glassCount do m=m+1 edge[m]=g.glass[i] end
    end
    local mesh=L.Upload(glass,n,g.color,true)
    local ok,rim=pcall(L.Upload,line,m,nil,true)
    if not ok then if mesh then mesh:Destroy() end error(rim,0) end
    return mesh,rim
end
-- A settled piece in the world: appends its glass and its edge to two arrays. One basis for the whole piece. What lies in a pile is one thin sheet
-- each, the face that looks up, with its walls as an edge: closed bodies of glass that touch one another hold on to a ray, which
-- goes to and fro in them until it is given up, and the pile was black.
local function append(from,first,count,to,at,o,scale,xx,xy,xz,yx,yy,yz,zx,zy,zz)
    local ox,oy,oz=o.x,o.y,o.z
    for i=first,count-8,8 do
        local px,py,pz,nx,ny,nz=from[i+1]*scale,from[i+2]*scale,from[i+3]*scale,from[i+4],from[i+5],from[i+6]
        to[at+1],to[at+2],to[at+3]=ox+xx*px+xy*py+xz*pz,oy+yx*px+yy*py+yz*pz,oz+zx*px+zy*py+zz*pz
        to[at+4],to[at+5],to[at+6]=xx*nx+xy*ny+xz*nz,yx*nx+yy*ny+yz*nz,zx*nx+zy*ny+zz*nz
        to[at+7],to[at+8]=from[i+7],from[i+8]
        at=at+8
    end
    return at
end
function M.Transformed(piece,glass,n,rim,m)
    local a,o,g=piece.angles,piece.position,piece.geometry
    local pitch,yaw,roll=math.rad(a.p),math.rad(a.y),math.rad(a.r)
    local cp,sp,cy,sy,cr,sr=math.cos(pitch),math.sin(pitch),math.cos(yaw),math.sin(yaw),math.cos(roll),math.sin(roll)
    local xx,xy,xz=cy*cp,cy*sp*sr-sy*cr,cy*sp*cr+sy*sr
    local yx,yy,yz=sy*cp,sy*sp*sr+cy*cr,sy*sp*cr-cy*sr
    local zx,zy,zz=-sp,cp*sr,cp*cr
    if g.chip then
        local c=M.Chips()[g.chip]
        return n,append(c,0,#c,rim,m,o,g.scale,xx,xy,xz,yx,yy,yz,zx,zy,zz)
    end
    m=append(g.rim,0,g.rimCount,rim,m,o,1,xx,xy,xz,yx,yy,yz,zx,zy,zz)
    if not L.Traced or not g.faces then return append(g.glass,0,g.glassCount,glass,n,o,1,xx,xy,xz,yx,yy,yz,zx,zy,zz),m end
    for i=zz>=0 and 0 or 32,g.faces-32,64 do n=append(g.glass,i,i+32,glass,n,o,1,xx,xy,xz,yx,yy,yz,zx,zy,zz) end
    return n,append(g.glass,g.faces,g.glassCount,rim,m,o,1,xx,xy,xz,yx,yy,yz,zx,zy,zz)
end
function M.Place(piece,scale)
    if piece.geometry.chip then scale=scale*piece.geometry.scale end
    local poseChanged=piece.poseDirty
    if poseChanged then
        piece.matrix:SetTranslation(piece.position)
        piece.matrix:SetAngles(piece.angles)
        piece.poseDirty=false
    end
    -- SetAngles may replace the rotation block, so reapply non-unit shrink after a new pose.
    if piece.drawScale~=scale or (poseChanged and scale~=1) then
        piece.scale:SetUnpacked(scale,scale,scale)
        piece.matrix:SetScale(piece.scale);piece.drawScale=scale
    end
    cam.PushModelMatrix(piece.matrix)
end
return M
