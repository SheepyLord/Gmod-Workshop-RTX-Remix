-- A character's pictures, loaded before the character stands there. The game loads every texture of a model in the one call
-- that makes the model known on the host (util.PrecacheModel in ReadyActor), and stood still for as long as that took: a
-- second and a half for a character with 420 MB of them. So the clients load them before, one a frame, while the model is
-- read and fitted anyway, and the spawn waits for the client of whoever asked for it, for a limited time. They are the
-- pictures the character is drawn with, so it looks the same.
local P=mmdhl.pictures or {} mmdhl.pictures=P
local message='mmdhl_pictures'
local function digest(id) return isstring(id) and #id==64 and not id:find('[^a-f0-9]') end
P.Limit=6 -- seconds a character waits for them once everything else about it is ready

if SERVER then
 util.AddNetworkString(message)
 local asked,serial={},0
 local shown=setmetatable({},{__mode='k'}) -- by player: the models whose pictures his client has loaded on this map
 function P.Ready(p,id) return not IsValid(p) or (shown[p]~=nil and shown[p][id]==true) end
 -- Has every client load a model's pictures, for each of them would stand still. Answers with a function that says true
 -- once nobody has to wait any more: they are there for the player who asked, he has gone, or it has taken too long.
 function P.Ask(p,id)
  if not digest(id) or P.Ready(p,id) then return function() return true end end
  serial=serial%65535+1
  local number,row=serial,{p=p,id=id}
  asked[number]=row
  net.Start(message) net.WriteUInt(number,16) net.WriteString(id) net.Broadcast()
  local since
  return function()
   if row.done then return true end
   since=since or SysTime()
   if IsValid(p) and SysTime()-since<P.Limit then return false end
   if asked[number]==row then asked[number]=nil end
   return true
  end
 end
 net.Receive(message,function(_,p)
  local number=net.ReadUInt(16) local row=asked[number]
  if not row or row.p~=p then return end
  asked[number]=nil row.done=true
  shown[p]=shown[p] or {} shown[p][row.id]=true
 end)
 -- The NPC tab and the creator tool make their NPC in one call of the game's. A character whose pictures have not been
 -- loaded on this map comes a moment later, and where the player pointed when he clicked. Everything else is as it was.
 local waiting=0
 local function wrap()
  local original=Spawn_NPC
  if not isfunction(original) or P.wrapped==original then return end
  P.wrapped=function(p,name,weapon,tr,...)
   local data=isstring(name) and list.GetForEdit('NPC')[name]
   local entry=istable(data) and mmdhl.actorRegistrations and mmdhl.actorRegistrations[data.Model]
   local id=entry and entry.rig and entry.rig.asset
   if not id or not IsValid(p) or P.Ready(p,id) or waiting>=16 then return original(p,name,weapon,tr,...) end
   if not tr then
    local start=p:GetShootPos()
    tr=util.TraceLine({start=start,endpos=start+p:EyeAngles():Forward()*2048,filter={p,p:GetVehicle()}})
   end
   local ready=P.Ask(p,id)
   waiting=waiting+1 P.turn=(P.turn or 0)+1
   local key='mmdhl_pictures_'..P.turn
   timer.Create(key,.05,0,function()
    if not ready() then return end
    timer.Remove(key) waiting=waiting-1
    if IsValid(p) then original(p,name,weapon,tr) end
   end)
  end
  Spawn_NPC=P.wrapped
 end
 hook.Add('Initialize','MMDHL.Pictures',wrap)
 P.Wrap=wrap
 return
end

local native=mmdhl.native
local queue={}
local Read=10 -- seconds a disk has for a model's archive before the pictures are loaded all the same
local Most=8 -- a server can ask for as many models as it likes; more than this many at once are not loaded ahead
local seen={} -- the models whose pictures were loaded on this map, or could not be
local wish -- the model a preview waits for: the last one asked for, not those he has clicked past
local current
-- One model's pictures. Runs a step a frame. A large one takes a frame of its own, small ones share one.
local function load(id)
 if not digest(id) or not file.Exists('mmd_hotloader/assets/'..id..'/manifest.json','DATA') then return end
 if not native.RequestAsset(id) then return end
 local till,info,err=RealTime()+60
 repeat
  coroutine.yield()
  info,err=mmdhl.DescribeAsset(id)
  if err then return end
 until info or RealTime()>till
 if not info or not mmdhl.MountPackage('data/mmd_hotloader/assets/'..id..'/materials-v5.gma') then return end
 -- The natives read the archive beside the game, so that only the game's own share of the work is left for its thread.
 till=RealTime()+Read
 repeat coroutine.yield() until not native.PicturesRead or native.PicturesRead(id) or RealTime()>till
 local began=SysTime()
 for _,part in ipairs(info.materials or {}) do
  local material=isstring(part.path) and Material(part.path)
  if material and not material:IsError() then material:GetTexture('$basetexture') end
  if SysTime()-began>.002 then coroutine.yield() began=SysTime() end
 end
end
local function answer(number) net.Start(message) net.WriteUInt(number,16) net.SendToServer() end
local function step()
 -- A preview makes room for a character that is to come, and for the next preview. What it has loaded stays loaded.
 if current and not current.number and (queue[1] or current.id~=wish) then current=nil end
 local job=current or table.remove(queue,1) or wish and not seen[wish] and {id=wish}
 if not job then hook.Remove('Think','MMDHL.Pictures') return end
 current=job
 job.run=job.run or coroutine.create(load)
 local ok,why=coroutine.resume(job.run,job.id)
 if not ok then ErrorNoHalt('[Model Hotloader] '..tostring(why)..'\n') end
 if not ok or coroutine.status(job.run)=='dead' then
  current=nil seen[job.id]=true
  if job.number then answer(job.number) end
 end
end
-- Whether a model's pictures are there. Whoever wants to draw one asks every frame; from the first question on they are loaded.
function P.Loaded(id)
 if seen[id] or not digest(id) then return true end
 if wish~=id then wish=id hook.Add('Think','MMDHL.Pictures',step) end
 return false
end
net.Receive(message,function()
 local number,id=net.ReadUInt(16),net.ReadString()
 if #queue>=Most then answer(number) return end
 queue[#queue+1]={number=number,id=id}
 hook.Add('Think','MMDHL.Pictures',step)
end)
