-- MIT. Consolidated settled areas, bounded shared upload scratch and incremental replacement.
local geometry=include("nlglass/debris_mesh.lua")
local L=NLGlass.Look
local B={areas={},work={},rebuilds=0,vertices=0,batch_count=0,merged=0,
    glass={},rim={},glassCount=0,rimCount=0,retired={},retireFirst=1,retireLast=0,NEAR=1600}
-- A pile is several meshes of this size, one upload a frame (ADR 0520): through the mesh library a vertex costs a quarter
-- of a microsecond, so the largest holds a frame up for about a millisecond.
local maxVertices,frameVertices,frameSeconds=4000,4000,.0007
local function retire(b)
    for _,name in ipairs({"mesh","rim"}) do
        if b[name] then B.retireLast=B.retireLast+1;B.retired[B.retireLast]=b[name];b[name]=nil end
    end
end
local function retireBatches(list) for _,b in ipairs(list) do retire(b) end end
local function resetUpload() B.glassCount,B.rimCount=0,0 end
local function cancel(area)
    if B.job and B.job.area==area then
        retireBatches(B.job.batches);B.job=nil;resetUpload()
    end
end
local function dirty(area)
    local now=RealTime()
    if not area.dirty then area.since=now end
    area.dirty,area.due=true,math.min(now+.2,area.since+.75)
    B.work[area.key]=area
end
function B.Add(p)
    if p.area then return end
    local v,c=p.position,p.color
    -- Offset the grid so piles on/around zero do not split across eight cells. One tint a mesh: the tint is in its vertices.
    local x,y,z=math.floor((v.x+512)/1024),math.floor((v.y+512)/1024),math.floor((v.z+512)/1024)
    local key=x.."/"..y.."/"..z..":"..p.materialName..":"..(((c.r*256+c.g)*256+c.b)*256+c.a)..(p.geometry.craze and "w" or "")
    local area=B.areas[key]
    if not area then
        area={members={},included={},batches={},material=p.material,key=key,color=c,craze=p.geometry.craze,
            x=x*1024,y=y*1024,z=z*1024,radius=887,materialName=p.materialName}
        B.areas[key]=area
    end
    area.radius=math.max(area.radius,887+p.geometry.radius)
    p.area,area.members[p.id]=area,p
    dirty(area)
end
function B.Remove(p,individual)
    local area=p.area
    if not area then return end
    local batch=area.included[p.id]
    if batch and batch.valid then
        batch.valid=false;B.batch_count,B.merged=B.batch_count-1,B.merged-batch.count
        for id in pairs(batch.members) do
            area.included[id]=nil
            local member=area.members[id]
            if member then individual.Add(member) end
        end
    end
    area.members[p.id],area.included[p.id],p.area=nil,nil,nil
    cancel(area) -- never publish removed/woken/shrinking members from an old snapshot
    dirty(area)
end
local function smaller(a,b) return a.size<b.size end
local function start(area)
    -- What no valid mesh has yet, and the smallest meshes that fit into the last one with it: a piece that comes to rest
    -- later does not have the whole pile built again, and a pile does not become many small meshes.
    local list,size,valid,taken,takes={},0,{},{},0
    for id,p in pairs(area.members) do
        if not area.included[id] then list[#list+1],size=p,size+p.geometry.size end
    end
    for _,b in ipairs(area.batches) do if b.valid then valid[#valid+1]=b end end
    table.sort(valid,smaller)
    local fresh,rest=#list,size%maxVertices
    for _,b in ipairs(valid) do
        if rest+b.size>maxVertices then break end
        rest,taken[b],takes=rest+b.size,true,takes+1
    end
    if fresh>0 or takes>1 then
        for b in pairs(taken) do for id in pairs(b.members) do list[#list+1]=area.members[id] end end
    else taken={} end
    B.job={area=area,list=list,cursor=1,members={},count=0,batches={},taken=taken}
    area.dirty=false -- arrivals during this snapshot request one later revision
end
local function build(job,individual,deadline)
    local area=job.area
    while job.cursor<=#job.list do
        local p=job.list[job.cursor]
        local size=p.geometry.size
        local held=(B.glassCount+B.rimCount)/8
        if B.vertices+size>frameVertices or held+size>maxVertices and held>0 then break end
        B.glassCount,B.rimCount=geometry.Transformed(p,B.glass,B.glassCount,B.rim,B.rimCount)
        job.members[p.id]=true
        job.count,job.cursor,B.vertices=job.count+1,job.cursor+1,B.vertices+size
        if SysTime()>=deadline then break end
    end
    local nextPiece=job.list[job.cursor]
    local held=(B.glassCount+B.rimCount)/8
    if held>0 and (not nextPiece or held+nextPiece.geometry.size>maxVertices) then
        -- One upload per frame, only after previous frames have prepared its numbers.
        local before=SysTime()
        local batch={members=job.members,count=job.count,size=held,valid=true}
        job.batches[#job.batches+1]=batch -- known to the job before the uploads, which may be refused
        batch.mesh=L.Upload(B.glass,B.glassCount,area.color,true) batch.rim=L.Upload(B.rim,B.rimCount,nil,true)
        B.upload_ms=(SysTime()-before)*1000
        B.upload_peak_ms=math.max(B.upload_peak_ms or 0,B.upload_ms)
        job.members,job.count={},0
        resetUpload()
    end
    if job.cursor>#job.list then
        local batches={}
        for _,b in ipairs(area.batches) do
            if b.valid and not job.taken[b] then batches[#batches+1]=b
            else
                if b.valid then B.batch_count,B.merged=B.batch_count-1,B.merged-b.count end
                retire(b)
            end
        end
        for _,b in ipairs(job.batches) do
            batches[#batches+1]=b
            B.batch_count,B.merged=B.batch_count+1,B.merged+b.count
            for id in pairs(b.members) do area.included[id]=b;individual.Remove(area.members[id]) end
        end
        area.batches,B.job=batches,nil
        if not area.dirty then B.work[area.key]=nil end
        B.rebuilds=B.rebuilds+1
    end
end
function B.Tick(individual)
    local before=SysTime()
    B.vertices,B.upload_ms=0,0
    -- Resource release can synchronize with the renderer too. Do not destroy a whole old pile in
    -- the publication frame, or allocate thousands of transient vertex tables for its replacement.
    for _=1,4 do
        local mesh=B.retired[B.retireFirst]
        if not mesh then break end
        mesh:Destroy();B.retired[B.retireFirst]=nil;B.retireFirst=B.retireFirst+1
    end
    if B.retireFirst>B.retireLast then B.retireFirst,B.retireLast=1,0 end
    if not B.job then
        local candidate
        for key,area in pairs(B.work) do
            if not next(area.members) then
                retireBatches(area.batches);B.areas[key],B.work[key]=nil,nil
            elseif RealTime()>=area.due and (not candidate or area.due<candidate.due) then candidate=area end
        end
        if candidate then start(candidate) end
    end
    local job=B.job
    if job then
        local ok=pcall(build,job,individual,before+frameSeconds)
        if not ok then
            local area=job.area
            cancel(area);area.dirty,area.since,area.due=true,RealTime(),RealTime()+1
        end
    end
    B.tick_ms=(SysTime()-before)*1000
    B.tick_peak_ms=math.max(B.tick_peak_ms or 0,B.tick_ms)
end
function B.Draw(view)
    local calls,culled,materialName=0,0,nil
    local rims=0
    local near=B.NEAR
    for _,area in pairs(B.areas) do
        local visible=view.Visible(area,area.radius,false)
        if visible then
            local x,y,z=area.x-(view.x or area.x),area.y-(view.y or area.y),area.z-(view.z or area.z)
            area.close=area.craze or not L.raster and x*x+y*y+z*z<(near+area.radius)^2 if area.close then rims=rims+1 end
        else area.close=false end
        for _,b in ipairs(area.batches) do
            if b.valid then
                if not visible then culled=culled+b.count
                elseif b.mesh then
                    if materialName~=area.materialName then render.SetMaterial(L.Seen(area.material));materialName=area.materialName end
                    b.mesh:Draw();calls=calls+1
                end
            end
        end
    end
    if rims>0 then
        local bound=nil
        for _,area in pairs(B.areas) do if area.close then
            local surface=area.craze and L.Craze or L.Edge
            for _,b in ipairs(area.batches) do if b.valid and b.rim then
                if bound~=surface then render.SetMaterial(L.Seen(surface));bound=surface end
                b.rim:Draw();calls=calls+1
            end end
        end end
    end
    return calls,culled
end
function B.Count() return B.batch_count,B.merged end
function B.Clear()
    for _,area in pairs(B.areas) do retireBatches(area.batches) end
    if B.job then retireBatches(B.job.batches) end
    for i=B.retireFirst,B.retireLast do B.retired[i]:Destroy() end
    B.areas,B.work,B.job,B.retired={},{},nil,{}
    B.retireFirst,B.retireLast,B.batch_count,B.merged=1,0,0,0
    B.vertices,B.tick_ms,B.tick_peak_ms,B.upload_ms,B.upload_peak_ms=0,0,0,0,0
    resetUpload() -- the two arrays stay: the next break does not make every number again
end
return B
