-- MIT. The bodies of the tool "Glass & Optics" (nlglass/optics_shapes.lua), checked without the game.
-- luajit nlglass_optics_harness.lua <glass/addon/lua> shapes                      every body at its least, usual and largest numbers
-- luajit nlglass_optics_harness.lua <glass/addon/lua> physics                     their collision: convex parts, inside and thick enough
-- luajit nlglass_optics_harness.lua <glass/addon/lua> looks                       the text, nature's numbers, focal lengths, weights, slots, where a body stands
-- luajit nlglass_optics_harness.lua <glass/addon/lua> engine                      tool, entity, server and a player's computer on a game of paper
-- luajit nlglass_optics_harness.lua <glass/addon/lua> page                        the tool's page and the group on the settings page
-- luajit nlglass_optics_harness.lua <glass/addon/lua> dump <shape> [numbers...]   its glass as text, a line a triangle: nine places, nine normals
local root,mode=assert(arg[1],"the add-on's lua folder").."/nlglass/",assert(arg[2],"what to do")
local O=dofile(root.."optics_shapes.lua")
local ffi=require("ffi")
local abs,sqrt,pi,sin,cos,asin,rad=math.abs,math.sqrt,math.pi,math.sin,math.cos,math.asin,math.rad
if mode=="dump" then
    local id,s=assert(arg[3],"which shape"),{}
    for i=4,#arg do s[#s+1]=assert(tonumber(arg[i]),"a number") end
    s=assert(O.Clean(id,#s>0 and s or O.Defaults(id)),"no such shape, or its numbers are wrong")
    for _,part in ipairs(O.Build(id,s)) do if part[1]=="glass" then
        local o=part[2]
        for i=0,part[3]-24,24 do
            local p,q={},{}
            for k=0,16,8 do for j=1,3 do p[#p+1]=string.format("%.9g",o[i+k+j]) q[#q+1]=string.format("%.9g",o[i+k+j+3]) end end
            io.write(table.concat(p," ")," ",table.concat(q," "),"\n")
        end
    end end
    return
end
local single=ffi.new("float[1]")
local function float(v) single[0]=v return single[0] end -- as the mesh keeps it
-- Closed, wound clockwise seen from outside, no triangle without a face, unit normals that look where the triangle looks. Returns volume, area, triangles.
local function sound(o,n,what)
    assert(n%24==0 and n>0,what..": whole triangles")
    local edges,volume,area={},0,0
    local names,count={},0
    local function name(x,y,z)
        local key=string.format("%.9g %.9g %.9g",float(x)+0,float(y)+0,float(z)+0)
        if not names[key] then count=count+1 names[key]=count end
        return names[key]
    end
    for i=0,n-24,24 do
        for k=1,24 do assert(o[i+k]==o[i+k] and abs(o[i+k])<4096,what..": finite") end
        local ax,ay,az,bx,by,bz,cx,cy,cz=o[i+1],o[i+2],o[i+3],o[i+9],o[i+10],o[i+11],o[i+17],o[i+18],o[i+19]
        local ux,uy,uz,wx,wy,wz=bx-ax,by-ay,bz-az,cx-ax,cy-ay,cz-az
        local x,y,z=uy*wz-uz*wy,uz*wx-ux*wz,ux*wy-uy*wx
        local l=sqrt(x*x+y*y+z*z) assert(l>1e-7,what..": a triangle without a face: "..l)
        for k=0,16,8 do
            local nx,ny,nz=o[i+k+4],o[i+k+5],o[i+k+6]
            assert(abs(nx*nx+ny*ny+nz*nz-1)<1e-9,what..": unit normal")
            assert((x*nx+y*ny+z*nz)/l<-.7,what..": clockwise seen from outside, normal and face agree: "..(x*nx+y*ny+z*nz)/l)
        end
        volume=volume-(ax*(by*cz-bz*cy)+ay*(bz*cx-bx*cz)+az*(bx*cy-by*cx))/6 area=area+l/2
        local a,b,c=name(ax,ay,az),name(bx,by,bz),name(cx,cy,cz)
        assert(a~=b and b~=c and a~=c,what..": three places")
        for _,e in ipairs({{a,b},{b,c},{c,a}}) do
            local key=e[1]*1048576+e[2] assert(not edges[key],what..": an edge twice in one direction") edges[key]=true
        end
    end
    for key in pairs(edges) do local b=key%1048576 local a=(key-b)/1048576 assert(edges[b*1048576+a],what..": every edge has the other triangle") end
    return volume,area,n/24
end
-- The true surface: what its normal is at a place, and by how much the place misses it. nil: this face is flat.
local function normalOf(id,s,x,y,z,nz)
    local r=sqrt(x*x+y*y)
    if id=="sphere" then local a=s[1]/2 return x/a,y/a,z/a,sqrt(x*x+y*y+z*z)-a end
    if id=="cylinder" then if abs(nz)>.5 then return end return x/r,y/r,0,r-s[1]/2 end
    if id=="cone" then
        if nz<-.5 then return end
        local a,h=s[1]/2,s[2] local l=sqrt(a*a+h*h)
        return r>0 and h/l*x/r,r>0 and h/l*y/r,a/l,r-a*(h/2-z)/h
    end
    local a,radius,depth,thick,edge=O.Lens(id,s)
    if a then
        if abs(nz)<1e-12 and abs(r-a)<1e-9 then return x/r,y/r,0,r-a end -- the rim (and the edge of half a ball, which looks the same way)
        if id=="planoconvex" then
            if nz<0 then return end
            local c=thick/2-radius return x/radius,y/radius,(z-c)/radius,sqrt(r*r+(z-c)^2)-radius
        end
        local way=nz>0 and 1 or -1
        if id=="biconcave" then local c=way*(thick/2+radius) return -x/radius,-y/radius,(c-z)/radius,sqrt(r*r+(z-c)^2)-radius end
        local c=way*(thick/2-radius) return x/radius,y/radius,(z-c)/radius,sqrt(r*r+(z-c)^2)-radius
    end
end
-- What it holds by the book. (nil: only sound.)
local function volumeOf(id,s)
    local function cap(radius,depth) return pi*depth*depth*(3*radius-depth)/3 end
    if id=="prism" then return s[1]*s[2]*s[2]*sin(rad(s[3]))/2 end
    if id=="box" then return s[1]*s[2]*s[3] end
    if id=="pyramid" then return s[1]^2*s[2]/3 end
    if id=="sphere" then return pi*s[1]^3/6 end
    if id=="cone" then return pi*(s[1]/2)^2*s[2]/3 end
    if id=="cylinder" then return pi*(s[1]/2)^2*s[2] end
    if id=="gem" then return end
    local a,radius,depth,thick,edge=O.Lens(id,s)
    if id=="planoconvex" then return pi*a*a*edge+cap(radius,depth) end
    if id=="biconcave" then return pi*a*a*edge-2*cap(radius,depth) end
    return pi*a*a*edge+2*cap(radius,depth)
end
local ROUND={sphere=true,cone=true,cylinder=true,biconvex=true,biconcave=true,planoconvex=true,magnifier=true}
local function check(id,s,what)
    local parts=O.Build(id,s)
    local triangles=0
    for index,part in ipairs(parts) do
        local volume,_,n=sound(part[2],part[3],what.." "..part[1]) triangles=triangles+n
        assert(n*3<=30000,what..": one mesh object holds "..part[1]..": "..n*3)
        if index==1 then
            assert(part[1]=="glass")
            local true_=volumeOf(id,s)
            if true_ then assert(abs(volume/true_-1)<.004,what..": holds "..volume.." of "..true_) end
            if ROUND[id] then
                local o,worst,off=part[2],0,0
                for i=0,part[3]-8,8 do
                    local x,y,z,nx,ny,nz=o[i+1],o[i+2],o[i+3],o[i+4],o[i+5],o[i+6]
                    local tx,ty,tz,miss=normalOf(id,s,x,y,z,nz)
                    if tx==nil then assert(abs(nz)==1 and nx==0 and ny==0,what..": a flat face has flat normals")
                    elseif tx then worst=math.max(worst,abs(tx-nx),abs(ty-ny),abs(tz-nz)) off=math.max(off,abs(miss)) end
                end
                assert(worst<1e-6 and off<1e-6*s[1]+1e-9,what..": the true surface's normals and places: "..worst.." "..off)
            end
        end
    end
    return triangles
end
if mode=="shapes" then
    for _,shape in ipairs(O.Shapes) do
        local id,cases=shape.id,{{}}
        for _,d in ipairs(shape.sizes) do -- every size at its least, usual and largest, with all others at each of theirs
            local more={}
            for _,c in ipairs(cases) do for _,v in ipairs({d[2],d[3],d[4]}) do local t={unpack(c)} t[#t+1]=v more[#more+1]=t end end
            cases=more
        end
        local most=0
        for _,s in ipairs(cases) do
            local clean=O.Clean(id,s) for i,v in ipairs(s) do assert(clean[i]==v,id..": its own limits are allowed") end
            most=math.max(most,check(id,s,id.." "..table.concat(s," ")))
        end
        print(string.format("%-12s %3d cases, %5d triangles",id,#cases,most))
    end
    print("shapes OK") return
end
-- Convex: no place of a part lies beyond a plane through three others that has all the rest on one side. Asked the other way round: every corner is an outermost place in
-- some direction, and no part reaches out of the body. (Directions: to the corner from the part's middle, and four thousand more, evenly spread.)
local function reaches(points,x,y,z) local most=-1e9 for i=1,#points,3 do most=math.max(most,points[i]*x+points[i+1]*y+points[i+2]*z) end return most end
if mode=="physics" then
    local ways={} for i=0,3999 do local z=1-(2*i+1)/4000 local r,a=sqrt(1-z*z),i*2.39996323 ways[i+1]={r*cos(a),r*sin(a),z} end
    for _,shape in ipairs(O.Shapes) do
        -- The defaults, and every mixture of the smallest and the largest of each size, as Clean lets it through
        local id,sets=shape.id,{O.Defaults(shape.id)}
        for mix=0,2^#shape.sizes-1 do
            local set={} for i,d in ipairs(shape.sizes) do set[i]=math.floor(mix/2^(i-1))%2==0 and d[3] or d[4] end
            sets[#sets+1]=assert(O.Clean(id,set),id)
        end
        for _,s in ipairs(sets) do
            local what,parts=id.." "..table.concat(s," "),O.Physics(id,s)
            assert(#parts<=32,what..": few parts")
            local hull,all={},{}
            for _,p in ipairs(O.Build(id,s)) do for i=0,p[3]-8,8 do for k=1,3 do hull[#hull+1]=p[2][i+k] end end end
            for _,part in ipairs(parts) do
                assert(#part%3==0 and #part>=12 and #part<=3*200,what..": 4 to 200 corners")
                local least=1e9
                for i=1,#ways,16 do local w=ways[i] local wide=reaches(part,w[1],w[2],w[3])+reaches(part,-w[1],-w[2],-w[3]) least=math.min(least,wide) end
                assert(least>=.33,what..": the engine refuses what is thinner than a third of a unit: "..least)
                for _,v in ipairs(part) do assert(v==v and abs(v)<1e4) all[#all+1]=v end
            end
            -- Together they reach as far as the body does, but for what a coarse round is short of, and nowhere beyond it.
            for i=1,#ways,8 do
                local w=ways[i] local seen,felt=reaches(hull,w[1],w[2],w[3]),reaches(all,w[1],w[2],w[3])
                assert(felt<=seen+.02+seen*.001 and felt>=seen*.95-.15,what..": reaches "..felt.." of "..seen)
            end
            -- A hollow lens is hollow for things, too: a small ball on its axis touches the glass, not a lid.
            if id=="biconcave" then
                local a,radius,_,thick=O.Lens(id,s)
                for _,part in ipairs(parts) do for i=1,#part,3 do
                    local r=sqrt(part[i]^2+part[i+1]^2) if r<=a+1e-9 then assert(abs(part[i+2])<=thick/2+radius-sqrt(radius*radius-math.min(r,a)^2)+1e-6,what..": inside the glass") end
                end end
            end
        end
    end
    print("physics OK") return
end
NLGlass={OpticShapes=O}
local X=dofile(root.."optics.lua") NLGlass.Optics=X
local function near(a,b,by,what) assert(a and abs(a-b)<=by,(what or "").." "..tostring(a).." is not "..b) end
if mode=="looks" then
    -- The text: there and back, rounded and within limits, and nothing of what we did not write.
    for _,p in ipairs(X.Looks) do
        local look=X.Look(p.id)
        if p.quiet then assert(X.CleanLook(look)==nil,"nobody chooses what holds a lens")
        else
            local text=X.Encode(look) local back,shape=X.Decode(text) assert(back and not shape and X.Encode(back)==text,text)
            for _,s in ipairs(O.Shapes) do
                local whole=X.Encode(look,s.id,O.Defaults(s.id)) local a,b,c=X.Decode(whole)
                assert(#whole<=80 and b==s.id and X.Encode(a,b,c)==whole,whole)
            end
        end
    end
    local look,shape,sizes=X.Decode("1 crown 9 999 010203 1 100 0.3 prism 90.13 100000 7")
    assert(look.index==3 and look.rainbow==500 and look.density==10 and look.r==1 and look.g==2 and look.b==3 and look.wall==.25 and shape=="prism")
    assert(sizes[1]==90.25 and sizes[2]==256 and sizes[3]==20,"brought within the limits")
    local good="1 crown 1.517 100 e8faf0 100 0 0"
    assert(X.Decode(good) and X.Decode(good.." sphere 40"))
    for _,bad in ipairs({"","1","2 crown 1.517 100 e8faf0 100 0 0","1 brass 1.5 100 ffffff 100 0 0","1 nothing 1.5 100 ffffff 100 0 0","1 crown nan 100 e8faf0 100 0 0","1 crown 1e3 100 e8faf0 100 0 0",
        "1 crown -1 100 e8faf0 100 0 0","1 crown 0x2 100 e8faf0 100 0 0","1 crown 1.517 100 e8faf 100 0 0","1 crown 1.517 100 e8faf0 100 0",good.." sphere",good.." sphere 40 40",good.." nothing 1",
        good.." prism 90 44",good.." sphere 1.2.3",good..";quit",good.."\n",good.." "..("9"):rep(200),good.." box 1 2 "..("9"):rep(13)}) do assert(X.Decode(bad)==nil,"refused: "..bad) end
    for _,bad in ipairs({42,{},true}) do assert(X.Decode(bad)==nil) end assert(X.Decode(nil)==nil)
    -- What the renderer is told: nature's numbers.
    local flags,index,dispersion,r,_,_,distance,rough,wall=X.Numbers(X.Look("flint")) assert(flags==0 and index==1.755 and dispersion==.0274 and r==1 and distance==300 and rough==0 and wall==0)
    look=X.Look("flint") look.rainbow,look.density=500,300 _,_,dispersion,_,_,_,distance=X.Numbers(look) near(dispersion,.137,1e-9) assert(distance==100,"three times as dense")
    flags,_,dispersion,r,_,b=X.Numbers(X.Look("gold")) assert(flags==1 and dispersion==0 and r==1) near(b,((1.055*.344^(1/2.4)-.055)),.003,"sRGB of the linear .344")
    assert(X.Numbers(X.Look("brass"))==3,"what holds a lens throws no light of its own")
    -- Where the light meets, by the lensmaker's formula with thickness (worked by hand) and by following rays close to the axis.
    local function traced(id,s,n) -- a ray that comes along the axis, a thousandth of the radius off it
        local r1,r2,d if id=="sphere" then r1,r2,d=s[1]/2,-s[1]/2,s[1] else local _,radius,_,t=O.Lens(id,s) d=t r1=id=="biconcave" and -radius or radius r2=id=="biconcave" and radius or id=="planoconvex" and 1e12 or -radius end
        local y,u=1e-3,0 u=(u-y*(n-1)/r1)/n y=y+u*d u=n*u-y*(1-n)/r2 return -y/u
    end
    for _,id in ipairs({"biconvex","biconcave","planoconvex","sphere"}) do for _,n in ipairs({1.309,1.517,1.755,2.417}) do near(O.Focus(id,O.Defaults(id),n),traced(id,O.Defaults(id),n),.02,id.." "..n) end end
    local behind,focal=O.Focus("sphere",{40},1.5) near(focal,30,1e-9,"a ball: nR/2(n-1)") near(behind,10,1e-9)
    behind,focal=O.Focus("biconvex",{64,32/96*100,2},1.517) near(focal,1/(.517*(2/96-.517*(2+2*(96-sqrt(96^2-32^2)))/(1.517*96*96))),.01)
    assert(O.Focus("prism",{90,44,60},1.5)==nil and O.Focus("sphere",{40},1)==math.huge)
    near(O.Turned(60,1.517),2*math.deg(asin(1.517/2))-60,1e-9) assert(O.Turned(60,2.417)==nil,"a diamond prism lets nothing out")
    -- Weights: a glass ball a metre wide is 1.3 tons; hollow and metal ones are shells; nothing is lighter than a kilogram or heavier than the engine likes.
    near(X.Weight(X.Look("crown"),pi*40^3/6,pi*40^2),2510*pi*40^3/6*.0254^3,1e-6) look=X.Look("crown") look.wall=.25 near(X.Weight(look,pi*40^3/6,pi*40^2),2510*pi*1600*.25*.0254^3,1e-6)
    assert(X.Weight(X.Look("gold"),1e9,1e9)==5000 and X.Weight(X.Look("ice"),1,6)==1)
    -- Slots: the same look the same one; a new one the one that has waited longest; never one that somebody sees; when all are seen, the nearest look.
    local S=X.Slots(4)
    local function one(id,now) return S.Take(id,X.Look(id),now) end
    local a,new=one("crown",0) assert(new and a.number==0) S.changed=false local again,known=one("crown",1) assert(again==a and not known and not S.changed)
    local red,green,mirror=one("red",1),one("green",2),one("mirror",3) assert(red.number==1 and green.number==2 and mirror.number==3)
    local c,d=one("ice",2.9) assert(not d and c==a and a.look.id=="crown","all are in use: the nearest, whose meaning stays") assert(a.seen==2.9)
    for t=4,9 do one("crown",t) one("green",t) end
    c,d=one("water",9) assert(d and c==red and c.look.id=="water" and S.byKey.red==nil,"the one nobody has seen for longest") c,d=one("gold",9) assert(d and c==mirror)
    c,d=one("blue",9.5) assert(not d and c.look.id~="gold","never glass for metal")
    S.Clear() assert(select(2,one("crown",10)) and S.all[1].key=="crown")
    -- Standing: the lowest place of each body is just above what it is put on, whichever way that looks, and its axes stay square to one another.
    local function v(x,y,z) return {x=x,y=y,z=z} end
    for _,s in ipairs(O.Shapes) do for pose=1,#O.Poses(s.id) do for _,n in ipairs({v(0,0,1),v(1,0,0),v(0,0,-1),v(.6,0,.8),v(0,-1,0)}) do for _,eye in ipairs({v(100,40,64),v(3,-2,900)}) do
        local size=O.Defaults(s.id)
        local x,y,z,fx,fy,fz,ux,uy,uz=O.Place(s.id,size,pose,v(5,6,7),n,eye)
        near(fx*ux+fy*uy+fz*uz,0,1e-9) near(fx*fx+fy*fy+fz*fz,1,1e-9) near(ux*ux+uy*uy+uz*uz,1,1e-9)
        local lx,ly,lz=uy*fz-uz*fy,uz*fx-ux*fz,ux*fy-uy*fx local low=1e9
        for _,part in ipairs(O.Build(s.id,size)) do local o=part[2] for i=0,part[3]-8,8 do
            local px,py,pz=x+fx*o[i+1]+lx*o[i+2]+ux*o[i+3],y+fy*o[i+1]+ly*o[i+2]+uy*o[i+3],z+fz*o[i+1]+lz*o[i+2]+uz*o[i+3]
            low=math.min(low,(px-5)*n.x+(py-6)*n.y+(pz-7)*n.z)
        end end
        near(low,O.GAP,1e-6,s.id.." stands")
    end end end end
    print("looks OK") return
end
-- The tool's page, and the group on the settings page, on controls of paper: what is moved there reaches the one text, and what the text says is shown.
if mode=="page" then
    local time,late,convars,words=100,{},{nlglass_optics_optic="",nlglass_optics_stands="1",nlglass_optics_frozen="1",rtx_water_caustics="100"},{}
    function RealTime() return time end timer={Simple=function(_,f) late[#late+1]=f end} function IsValid(v) return type(v)=="table" and not v.gone end
    function GetConVar(n) return convars[n] and {GetString=function() return convars[n] end,GetInt=function() return tonumber(convars[n]) end,GetFloat=function() return tonumber(convars[n]) end} end
    function CreateClientConVar(n,d) convars[n]=d return GetConVar(n) end
    function RunConsoleCommand(n,v) late[#late+1]=function() assert(convars[n],n) convars[n]=v end end
    function Color(r,g,b) return {r=r,g=g,b=b,a=255} end function math.Clamp(v,a,b) return math.max(a,math.min(b,v)) end
    surface={SetFont=function() end,GetTextSize=function() return 10,13 end,SetDrawColor=function(r,g,b) assert(r and g and b) end,DrawRect=function(x,y,w,h) assert(w>=0 and h>=0) end} draw={RoundedBox=function() end}
    language={Add=function(k,v) words[k]=v end} file={Exists=function() return false end}
    local spoken={} NLGlass.I18n={L=function(t) assert(type(t)=="string" and t~="","words") spoken[t]=true return t end,Phrase=function(k,t) words[k]=t end} NLGlass.Config={Debris={}}
    local all={}
    local function control(kind) local c={kind=kind,items={},on=true} all[#all+1]=c
        function c:SetEnabled(v) self.on=v end function c:GetChildren() return {} end function c:SetAlpha() end function c:IsHovered() return false end function c:SetTall(v) self.tall=v end function c:GetTall() return self.tall end
        function c:SetText(t) self.text=t end function c:GetText() return self.text end function c:SetName(t) self.text=t end function c:SetTooltip(t) self.tip=t end function c:SetSize() end function c:SetPos() end function c:InvalidateParent() end
        function c:GetValue() return self.value end function c:GetChecked() return self.value==true end function c:SetValue(v) if self.value==v then return end self.value=v if self.OnValueChanged then self:OnValueChanged(v) end if self.OnChange then self:OnChange(v) end end
        return c end
    vgui={Create=function(kind,parent) local c=control(kind)
        if kind=="DForm" then
            function c:Help(t) local l=control("words") l.text=t self.items[#self.items+1]=l return l end c.ControlHelp=c.Help
            function c:NumSlider(t,cv,lo,hi,dec) assert(lo<hi and dec) local s_=control("slider") s_.name,s_.cv,s_.lo,s_.hi=self.items[#self.items] and self.items[#self.items].text,cv,lo,hi self.items[#self.items+1]=s_ return s_ end
            function c:CheckBox(t,cv) local b=control("check") b.name,b.cv=t,cv self.items[#self.items+1]=b return b end
            function c:ComboBox() local b=control("combo") b.choices={} function b:AddChoice(t,v,sel) self.choices[#self.choices+1]=v if sel then self.chosen=v end end function b:ChooseOptionID(i) self.chosen=self.choices[i] if self.OnSelect then self:OnSelect(i,"",self.chosen) end end self.items[#self.items+1]=b return b end
            function c:Button(t) local b=control("button") b.name=t self.items[#self.items+1]=b return b end
            function c:AddItem(i) self.items[#self.items+1]=i end function c:Clear() for _,i in ipairs(self.items) do i.gone=true end self.items={} end
        elseif kind=="DColorMixer" then for _,n in ipairs({"SetAlphaBar","SetPalette","SetWangs"}) do c[n]=function() end end function c:SetColor(v) self.color=v if self.ValueChanged then self:ValueChanged(v) end end function c:GetColor() return self.color end end
        return c end}
    local P=dofile(root.."optics_panel.lua") local page=vgui.Create("DForm") page.items={} P.Build(page)
    local function step() for _=1,3 do time=time+.4 local now=late late={} for _,f in ipairs(now) do f() end page:Think() end end step()
    local function find(kind,name) for i=#all,1,-1 do local c=all[i] if c.kind==kind and not c.gone and (not name or c.name==name) then return c end end error(kind.." "..tostring(name)) end
    local function text() return X.Decode(convars.nlglass_optics_optic) end
    -- each material: its own numbers, what it does not have is grey, and it draws itself
    local buttons={} for _,c in ipairs(all) do if c.kind=="DButton" and c.tip then buttons[#buttons+1]=c c:Paint(34,34) end end assert(#buttons==16)
    local i=0 for _,p in ipairs(X.Looks) do if not p.quiet then i=i+1 assert(buttons[i].tip==p.name) buttons[i]:DoClick() step() local look=text() assert(X.Encode(look)==X.Encode(X.Look(p.id)),p.id)
        for name,on in pairs({["Refraction"]=not p.metal,["Roughness (%)"]=true,["Thickness of the walls"]=false}) do assert(find("slider",name).on==on,p.id..": "..name) end assert(math.abs(find("slider","Refraction").value-look.index)<.006) end end
    buttons[1]:DoClick() step()
    find("slider","Refraction"):SetValue(2.004) find("slider","Depth of the colour (%)"):SetValue(250.4) find("DColorMixer"):SetColor(Color(1,2,3)) find("check","Hollow, as a bulb or a bottle"):SetValue(true) step()
    local look=text() assert(look.index==2.004 and look.density==250 and look.b==3 and look.wall==1) assert(find("slider","Thickness of the walls").on and not find("slider","Colours of the rainbow (%)").on) find("slider","Thickness of the walls"):SetValue(3) step() assert(text().wall==3)
    find("button","As in nature"):DoClick() step() assert(X.Encode((text()))==X.Encode(X.Look("crown"))) assert(not find("check","Hollow, as a bulb or a bottle").value)
    -- each shape: its sizes, remembered, where its light meets
    local function choose(id) for _,c in ipairs(all) do if c.kind=="combo" and not c.gone and #c.choices==11 then c:OnSelect(0,"",id) return end end end
    for _,s_ in ipairs(O.Shapes) do
        if s_.id~="prism" then choose(s_.id) end step()
        local _,shape,sizes=text() assert(shape==s_.id,shape) for k,d in ipairs(s_.sizes) do assert(sizes[k]==d[2] and find("slider",d[6]).value==d[2]) end
        find("slider",s_.sizes[1][6]):SetValue(s_.sizes[1][3]) step() assert(select(3,text())[1]==s_.sizes[1][3])
    end
    choose("sphere") step() assert(select(3,text())[1]==4,"as it was left") find("button","Usual size"):DoClick() step() assert(select(3,text())[1]==40)
    -- somebody else writes the text: the page follows
    convars.nlglass_optics_optic="1 gold 1.5 100 ffe59e 100 3 0 prism 90 44 100" step() assert(find("slider","Angle at its edge (degrees)").value==100 and not find("slider","Refraction").on and P.shape=="prism") convars.nlglass_optics_optic="rubbish" step() assert(P.shape=="prism")
    local said={} for _,s_ in ipairs(O.Shapes) do for _,id in ipairs({"crown","diamond","gold"}) do said[P.Focus(X.Look(id),s_.id,O.Defaults(s_.id))]=true end end look=X.Look("crown") look.wall=1 said[P.Focus(look,"sphere",{40})]=true look.wall,look.index=0,1 said[P.Focus(look,"sphere",{40})]=true
    local n=0 for _ in pairs(said) do n=n+1 end assert(said["Sunlight meets 92 units (2.3 m) behind it."] and n>=9,"nine ways to say it: "..n)
    -- the settings
    local K=dofile(root.."caustics.lua") local settings=vgui.Create("DForm") K.Rows(settings) local form=settings.items[1] local box for _,c in ipairs(form.items) do if c.kind=="combo" then box=c end end
    assert(box.chosen==2 and #NLGlass.Config.Debris==4) box:Think() assert(form.items[6].on) box:OnSelect(0,"",0) step() box:Think() assert(convars.rtx_glass_caustics=="0" and box.chosen==0) for _,c in ipairs(form.items) do if c.cv and c.cv:find("caustics_") then assert(not c.on,c.cv) end if c.cv=="rtx_water_caustics" then assert(c.on) end end
    print("page OK") return
end
-- The tool, the entity, the server's list and a player's computer, on a game of paper.
local V={} V.__index=V function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},V) end
function V.__eq(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end function V.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function V:AngleEx(up) return setmetatable({f=self,u=up},{__eq=function(a,b) return a.f==b.f and a.u==b.u end}) end
local flat=Vector(1,0,0):AngleEx(Vector(0,0,1))
local time,frames,late,hooks,sent,receive,convars,made,meshes=100,0,{},{},{},{},{},{},{}
function CurTime() return time end RealTime,SysTime=CurTime,CurTime function FrameNumber() return frames end
function math.Clamp(v,a_,b) return math.max(a_,math.min(b,v)) end
function IsValid(v) return type(v)=="table" and v.valid==true end
function Color(r,g,b) return {r=r,g=g,b=b,a=255} end
SOLID_VPHYSICS,MOVETYPE_VPHYSICS,RENDERMODE_NONE,RENDERGROUP_TRANSLUCENT=6,6,10,8
hook={Add=function(e,n,f) hooks[e]=hooks[e] or {} hooks[e][n]=f end,Remove=function(e,n) if hooks[e] then hooks[e][n]=nil end end}
local function run(e,...) for _,f in pairs(hooks[e] or {}) do f(...) end end
timer={Simple=function(_,f) late[#late+1]=f end} local function flush() local all=late late={} for _,f in ipairs(all) do f() end end
cvars={AddChangeCallback=function() end}
function CreateClientConVar(n,d) convars[n]=convars[n] or d local c={GetString=function() return convars[n] end,GetFloat=function() return tonumber(convars[n]) end,GetBool=function() return convars[n]~="0" end,GetInt=function() return tonumber(convars[n]) end} return c end
CreateConVar=CreateClientConVar function GetConVar(n) return convars[n] and CreateClientConVar(n) end
FCVAR_ARCHIVE,FCVAR_REPLICATED,FCVAR_NOTIFY=1,2,4
local single=true game={SinglePlayer=function() return single end}
list={Contains=function(_,v) return v=="models/shiny" end}
util={AddNetworkString=function() end,NetworkStringToID=function() return 1 end,IsBinaryModuleInstalled=function() return true end}
local writing,reading,to
net={Start=function(n) writing={n} end,WriteUInt=function(v,bits) assert(v==math.floor(v) and v>=0 and v<2^bits) writing[#writing+1]=v end,WriteString=function(v) writing[#writing+1]=v end,
    Broadcast=function() sent[#sent+1]=writing end,Send=function(p_) to=p_ sent[#sent+1]=writing end,Receive=function(n,f) receive[n]=receive[n] or f end,
    ReadUInt=function() return table.remove(reading,1) end,ReadString=function() return table.remove(reading,1) end}
local number=0
local function thing(class,model)
    number=number+1
    local e={valid=true,class=class,index=number,material="",pos=Vector(),ang=flat,model=model or "models/props_c17/oildrum001.mdl"}
    function e:GetClass() return self.class end function e:EntIndex() return self.index end function e:GetModel() return self.model end function e:SetModel(m) self.model=m end
    function e:IsPlayer() return class=="player" end function e:IsNPC() return class=="npc_kleiner" end function e:IsWeapon() return false end
    function e:GetMaterial() return self.material end function e:SetMaterial(m) self.material=m end
    function e:GetPos() return self.pos end function e:SetPos(p_) self.pos=p_ end function e:GetAngles() return self.ang end function e:SetAngles(a_) self.ang=a_ end
    function e:IsDormant() return self.dormant==true end function e:GetNoDraw() return false end function e:SetCreator(p_) self.creator=p_ end
    function e:Remove() if self.valid then run("EntityRemoved",self) self.valid=false end end
    for _,none in ipairs({"SetRenderMode","DrawShadow","EnableCustomCollisions","SetSolid","SetMoveType","Activate"}) do e[none]=function() end end
    function e:PhysicsInitMultiConvex(parts) for _,p_ in ipairs(parts) do assert(#p_>=4 and p_[1].x) end self.parts=parts
        self.phys={valid=true,moves=true,SetMass=function(p_,m) p_.mass=m end,SetMaterial=function(p_,m) p_.feel=m end,EnableMotion=function(p_,on) p_.moves=on end,Wake=function() end,Sleep=function() end,SetPos=function(p_,at) p_.at=at end,SetAngles=function() end} end
    function e:GetPhysicsObject() return self.phys end
    made[e.index]=e return e
end
function Entity(i) return made[i] end
local ply=thing("player") function ply:EyePos() return Vector(0,-100,64) end ply.limit,ply.counted=true,0
function ply:CheckLimit() return self.limit end function ply:AddCount() self.counted=self.counted+1 end function ply:AddFrozenPhysicsObject(e) self.held=e end function LocalPlayer() return ply end
duplicator={mods={},RegisterEntityModifier=function(n,f) duplicator.mods[n]=f end,StoreEntityModifier=function(e,n,d) e.EntityMods=e.EntityMods or {} e.EntityMods[n]=d end,ClearEntityModifier=function(e,n) if e.EntityMods then e.EntityMods[n]=nil end end}
local undone={} undo={Create=function() undone.now={} end,AddFunction=function(f,...) local t={...} undone.now.f=function() f(nil,unpack(t,1,2)) end end,AddEntity=function(e) undone.now.f=function() e:Remove() end end,SetPlayer=function() end,Finish=function() undone[#undone+1]=undone.now end}
local function back() table.remove(undone).f() end cleanup={Add=function() end}
function include(path) return dofile(arg[1].."/"..path) end
NLGlass.Config=include("nlglass/config.lua")
-- the server
SERVER=true NLGlass.Server={MODEL="glass.mdl"}
local S=include("nlglass/optics_server.lua") receive={}
local classes={} AddCSLuaFile=function() end
ENT={NetworkVar=function(self,_,_,name) self["Get"..name]=function(e) return e.dt or "" end self["Set"..name]=function(e,v) e.dt=v end end}
do local real=include include=function(path) if path=="shared.lua" then return dofile(arg[1].."/entities/nlglass_optic/shared.lua") end return real(path) end dofile(arg[1].."/entities/nlglass_optic/init.lua") include=real end
local base=ENT base:SetupDataTables()
for _,s_ in ipairs(O.Shapes) do classes["nlglass_optic_"..s_.id]={NLGlassShape=s_.id} end
scripted_ents={Get=function(c) return classes[c] end}
ents={Create=function(class) local e=thing(class) for k,v in pairs(base) do e[k]=v end for k,v in pairs(classes[class] or {}) do e[k]=v end function e:Spawn() self:Initialize() end return e end,GetAll=function() local l={} for _,e in pairs(made) do if e.valid then l[#l+1]=e end end return l end}
TOOL={} include("weapons/gmod_tool/stools/nlglass_optics.lua") local tool=TOOL
local info={optic=tool.ClientConVar.optic,stands="1",frozen="1"}
function tool:GetClientInfo(k) return info[k] end function tool:GetClientNumber(k) return tonumber(info[k]) end function tool:GetOwner() return ply end
local function choose(id,shape,sizes) info.optic=X.Encode(X.Look(id),shape or "prism",sizes or O.Defaults(shape or "prism")) end
local function at(ent) return {Entity=ent,Hit=true,HitPos=Vector(10,20,30),HitNormal=Vector(0,0,1)} end
local drum=thing("prop_physics") drum.material="models/shiny"
assert(tool:LeftClick(at(drum)) and drum.material=="models/props_combine/health_charger_glass","the game's own glass for whoever has none of ours")
assert(#sent==1 and sent[1][1]=="nlglass_optic" and sent[1][2]==drum.index and sent[1][3]==X.Encode(X.Look("crown")) and drum.EntityMods.nlglass_optic.before=="models/shiny")
choose("gold") assert(tool:LeftClick(at(drum)) and drum.material=="phoenix_storms/chrome") tool:LeftClick(at(drum)) assert(#undone==2,"the same again is nothing to undo")
back() assert(S.Get(drum)==X.Encode(X.Look("crown")) and drum.material=="models/props_combine/health_charger_glass","undo: the look before") back()
assert(S.Get(drum)==nil and drum.material=="models/shiny" and drum.EntityMods.nlglass_optic==nil and sent[#sent][3]=="" and S.count==0,"undo: what it was") assert(tool:Reload(at(drum))==false,"nothing to take back")
tool:LeftClick(at(drum)) drum.material="another/paint" assert(tool:Reload(at(drum)) and drum.material=="another/paint","another tool's paint stays") back() assert(S.Get(drum)==X.Encode(X.Look("gold"))) S.Give(drum,nil)
for _,class in ipairs({"player","npc_kleiner","nlglass_pane"}) do assert(tool:LeftClick(at(thing(class)))==false,class) end assert(tool:LeftClick(at(thing("func_physbox","*12")))==false,"no brush") assert(tool:LeftClick(at(nil))==false)
local theirs=thing("prop_physics") theirs.CPPICanTool=function() return false end assert(tool:LeftClick(at(theirs))==false and tool:Reload(at(theirs))==false and theirs.material=="","another player's")
info.optic="nonsense" assert(tool:LeftClick(at(drum))==false and tool:RightClick(at(nil))==false,"a text that is none")
-- a duplicate: its text is read as strictly, and in multiplayer it may bring back only what the material tool allows
single=false
for before,after in pairs({["models/shiny"]="models/shiny",["evil/material"]=""}) do
    local copy=thing("prop_physics") copy.material="models/props_combine/health_charger_glass"
    duplicator.mods.nlglass_optic(ply,copy,{look=X.Encode(X.Look("ice")),before=before}) copy.material="painted later" flush()
    assert(S.Get(copy)==X.Encode(X.Look("ice")) and copy.material==X.StandIn(X.Look("ice"))) S.Give(copy,nil) assert(copy.material==after,after)
end
duplicator.mods.nlglass_optic(ply,drum,{look="1 crown"}) duplicator.mods.nlglass_optic(ply,drum,42) flush() assert(S.count==0) single=true
-- a body: where it stands, what it weighs, held, limited, undone
choose("crystal","biconvex") ply.limit=false time=time+.25 assert(tool:RightClick(at(nil))==false) ply.limit=true time=time+.25
assert(tool:RightClick(at(nil)) and ply.counted==1) local lens=ply.held assert(tool:RightClick(at(nil))==false and ply.counted==1,"a pause of a fifth of a second") time=time+.25
assert(lens.class=="nlglass_optic_biconvex" and lens:GetOptic()==info.optic and lens.phys.moves==false and lens.phys.feel=="glass" and #lens.parts==1) near(lens.phys.mass,X.Weight(X.Look("crystal"),O.Measure("biconvex",O.Defaults("biconvex"))),1e-6)
near(lens.pos.z,30+32+O.GAP,1e-6,"on its rim") assert(lens.ang.f and lens.creator==ply)
choose("copper") assert(tool:LeftClick(at(lens)) and select(2,X.Decode(lens:GetOptic()))=="biconvex" and lens.phys.feel=="metal") back() assert(X.Decode(lens:GetOptic()).id=="crystal")
choose("ice") tool:LeftClick(at(lens)) tool:Reload(at(lens)) assert(X.Decode(lens:GetOptic()).id=="crystal","what it was made of")
info.frozen="0" choose("gold","sphere") assert(tool:RightClick(at(nil)) and ply.held==lens) back()
local menu=base.SpawnFunction(classes.nlglass_optic_gem,ply,at(nil),"nlglass_optic_gem") assert(X.Decode(menu:GetOptic()).id=="diamond" and menu.phys.moves==false) menu:Remove()
local bad=ents.Create("nlglass_optic_cone") bad:SetOptic("1 crown 1.5 100 ffffff 100 0 0 sphere 9999999999999") bad:Spawn() assert(select(2,X.Decode(bad:GetOptic()))=="cone") bad:Remove()
-- who joins gets all of them once
choose("water") tool:LeftClick(at(drum)) for _=1,100 do S.Give(thing("prop_dynamic"),X.Encode(X.Look("red"))) end local before=#sent
S.Sync(ply) assert(#sent==before+3 and to==ply and sent[before+1][2]==48 and sent[before+3][2]==5)
local list_={} for i=before+1,#sent do list_[#list_+1]=sent[i] end
drum:Remove() assert(sent[#sent][2]==drum.index and sent[#sent][3]=="","who is gone leaves no look behind") drum.valid=true S.Give(drum,X.Encode(X.Look("water")))
for e in pairs(S.props) do if e~=drum then e:Remove() end end assert(S.count==1)
-- a player's computer
SERVER=nil CLIENT=true hooks={} local told,answer,traced={},{true},true
file={Exists=function() return true end} nlglass={SetOptics=function(rows) told[#told+1]=rows return unpack(answer,1,3) end}
local bound,at_,over_,unlit_,log=nil,nil,nil,false,{} function Matrix() return {SetTranslation=function(m,p_) m.p=p_ end,SetAngles=function() end} end
function CreateMaterial(n,s_,t) return {name=n,shader=s_,t=t,SetVector=function() end,SetFloat=function() end} end function Material(n) return {name=n} end
cam={PushModelMatrix=function(m) at_=m end,PopModelMatrix=function() at_=nil end} render={MaterialOverride=function(m) over_=m end,SuppressEngineLighting=function(on) unlit_=on end,SetMaterial=function(m) bound=m end,SetColorModulation=function() end,SetBlend=function() end}
function EyePos() return Vector(0,0,64) end function EyeVector() return Vector(1,0,0) end
local Look={Traced=true,NEAR=1600,Pass=function() end,Place=function() end,Shine=function() end,Lit=function(f) log[#log+1]="lit" f(false) end,
    Upload=function(o,n) local m={n=n,Draw=function(m) assert(not m.gone and at_) log[#log+1]=bound.name end,Destroy=function(m) assert(not m.gone) m.gone=true end} meshes[#meshes+1]=m return m end} NLGlass.Look=Look
-- (the real game: a client's SetMaterial does nothing to what is the server's, so a prop is drawn with another material laid over it)
function drum:SetMaterial() error("does nothing on a client") end function drum:DrawModel(flags) self.seen,self.flags=over_ and over_.name or self.material,flags end
local function fix(e) over_={name=e:GetMaterial()} e:DrawModel(16) over_=nil end drum.RenderOverride=fix bit=bit or require("bit") -- (the package's fixes draw every prop with the server's material)
local function seen(e) if e.RenderOverride then e:RenderOverride(1) else e:DrawModel(1) end assert(over_==nil and not unlit_,"nothing else is drawn with it") return e.seen end
local C=include("nlglass/optics_client.lua") assert(C.EVERY==.1) C.EVERY=0
local function frame() time,frames,log=time+1/60,frames+1,{} run("Think") run("PostDrawTranslucentRenderables",false,false) flush() end
local function idle() return next(hooks.Think or {})==nil and next(hooks.PostDrawTranslucentRenderables or {})==nil end
local function hear(m) reading={unpack(m,2)} receive[m[1]]() end
frame() assert(idle() and #told==0,"nothing is there: nothing runs")
for i=1,3 do hear(list_[i]) end assert(C.looks==101) for index in pairs(C.props) do if index~=drum.index then C.Prop(index,"") end end assert(C.looks==1)
local stand=drum.material frame() assert(#told==1 and told[1][1][1]==0 and told[1][1][3]==1.333 and seen(drum)==stand,"the renderer first") frame() frame()
assert(seen(drum)=="nlglass_optic_prop_00" and drum.material==stand,"and then its slot's material: "..drum.seen) assert(drum.flags==17 and drum.RTXCustomDraw,"without the engine's light") frame() assert(#told==1,"told once")
drum.dormant=true frame() drum.dormant=nil frame() assert(seen(drum)=="nlglass_optic_prop_00","out of sight and back")
drum.material="another/paint" frame() assert(seen(drum)=="another/paint" and drum.RenderOverride==fix and not drum.RTXCustomDraw,"another tool's paint") drum.material=stand frame() assert(seen(drum)=="nlglass_optic_prop_00") local reads,get=0,drum.GetMaterial function drum:GetMaterial() reads=reads+1 return get(self) end C.EVERY=.1 for _=1,60 do frame() end assert(reads>=9 and reads<=11,"looked at ten times a second: "..reads) C.EVERY=0 drum.GetMaterial=nil function drum:GetMaterial() return self.material end
hear({"nlglass_optic",drum.index,X.Encode(X.Look("gold"))}) frame() drum.material=X.StandIn(X.Look("gold")) frame() frame() frame() assert(seen(drum)=="nlglass_optic_prop_01" and told[2][2][2]==1,"another look, another slot")
for k,v in pairs({Enter=0}) do assert(C[k]) end C.Enter(lens) frame() frame() assert(#log==0) frame() assert(#log==1 and log[1]=="nlglass_optic_body_02" and #meshes==1 and lens.parts,"a body: drawn when its slot is known, and there for traces")
local twin=ents.Create("nlglass_optic_biconvex") twin:SetOptic(lens:GetOptic()) C.Enter(twin) frame() assert(#log==2 and #meshes==1 and log[1]==log[2],"one mesh, one slot for both")
twin.pos=Vector(500,0,0) frame() assert(twin.phys.at==twin.pos,"what traces meet goes with it") twin.pos=Vector(-9000,0,0) frame() assert(#log==1,"out of reach") twin.dormant=true frame() assert(#log==1) twin.dormant=nil twin.pos=Vector(-500,0,0) frame() assert(#log==2,"behind the eye: its light falls before it")
-- Source draws the world: the game's glass in the look's colour, and back again only when the renderer knows it
Look.source=true frame() assert(log[1]=="lit" and log[2]=="nlglass_optic_glass_02" and #log==2 and seen(drum)=="nlglass_optic_metal_01",table.concat(log," ").." "..drum.seen) Look.source=false
local n=#told frame() assert(#log==0 and #told==n+1) frame() frame() assert(#log==2 and log[1]=="nlglass_optic_body_02") Look.raster=true frame() assert(log[1]=="models/props_combine/health_charger_glass" and seen(drum)=="phoenix_storms/chrome") Look.raster=nil for _=1,3 do frame() end
-- what the tool is about to put down: a slot of its own that changes with each move of a slider, coarse at first
local g=O.Defaults("sphere") local coarse for i=1,30 do local look=X.Look("crown") look.rainbow=i C.Ghost(look,"sphere",g,Vector(50,0,0),flat) frame() if i==5 then coarse=meshes[#meshes].n end end
assert(log[#log]=="nlglass_optic_body_95" and C.slots.byKey[X.Encode(X.Look("crown"))]==nil) for _=1,3 do C.Ghost(X.Look("crown"),"sphere",g,Vector(50,0,0),flat) frame() end assert(meshes[#meshes].n>coarse*4 and meshes[#meshes-1].gone,"fine a moment later")
for _=1,3 do frame() end assert(#log==2 and C.ghost.body==nil,"gone with the tool") local rows=told[#told] for _,r in ipairs(rows) do assert(r[1]~=95) end
C.Ghost(X.Look("flint"),"magnifier",O.Defaults("magnifier"),Vector(60,0,0),flat) for _=1,4 do frame() C.Ghost(X.Look("flint"),"magnifier",O.Defaults("magnifier"),Vector(60,0,0),flat) end assert(#log==5,"glass, rim and grip: "..table.concat(log," "))
-- an older renderer: the nearest of the glass add-on's own materials
answer={nil,"the renderer is an older one",false} C.slots.changed=true for _=1,4 do frame() end assert(C.known==false and log[1]=="nlglass/clear" and seen(drum)=="phoenix_storms/chrome",log[1].." "..drum.seen)
answer={nil,"not yet",true} C.slots.changed=true frame() n=#told frame() assert(#told==n) time=time+1 answer={true} frame() assert(#told==n+1 and C.known,"asked again a second later")
-- all is given back
C.Leave(lens) C.Leave(twin) hear({"nlglass_optic",drum.index,""}) frame() frame() frame() assert(idle() and drum.RenderOverride==fix and not drum.RTXCustomDraw,"nothing runs any more") for _,m in ipairs(meshes) do assert(m.gone) end
print("engine OK")
