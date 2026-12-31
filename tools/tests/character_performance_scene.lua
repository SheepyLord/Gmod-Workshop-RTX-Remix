-- Verify fixture ownership, input scheduling and cleanup without a live server.
local path, mode = arg[1], arg[2]
SERVER, CLIENT = mode=="server", mode=="client"
local hooks, now = {}, 0
local vector = {}
vector.__index=vector
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},vector) end
function vector.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function vector.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function vector.__mul(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
function vector:Unpack() return self.x,self.y,self.z end
function vector:Angle() return Angle(self.z,self.y,0) end
function vector:Distance(o)
    local d=self-o
    return math.sqrt(d.x*d.x+d.y*d.y+d.z*d.z)
end
function Angle(p,y,r) return {p=p,y=y,r=r} end
function SysTime() return now end
function IsValid(ent) return ent and not ent.removed end
function math.Clamp(x,a,b) return math.max(a,math.min(x,b)) end
MOVETYPE_NOCLIP, IN_ATTACK, vector_origin = 7, 1, Vector(0,0,0)
hook = {
    Add=function(event,id,fn) hooks[event]=fn end,
    Remove=function(event,id) hooks[event]=nil end
}
game={SinglePlayer=function() return true end, GetMap=function() return "gm_construct" end}
util={TraceLine=function(tr) return {Hit=true,HitPos=Vector(tr.start.x,tr.start.y,0)} end}
local entities = {}
local kind = {}
kind.__index=kind
function kind:SetModel(model) self.model=model end
function kind:GetModel() return self.model end
function kind:GetPhysicsObjectCount() return self:IsNPC() and 1 or 18 end
function kind:SetMoveType(m) self.move=m end
function kind:GetMoveType() return self.move end
function kind:SetAngles(a) self.angles=a end
function kind:SetEyeAngles(a) self.angles=a end
function kind:EyeAngles() return self.angles end
function kind:EyePos() return self.pos end
function kind:GetAimVector() return Vector(1,0,0) end
function kind:SetLocalVelocity(v) self.velocity=v end
function kind:SetPos(v) self.pos=v end
function kind:GetPos() return self.pos end
function kind:GetActiveWeapon() return self.weapon end
function kind:HasWeapon() return true end
function kind:SelectWeapon(class) self.weapon=setmetatable({class=class},kind) end
function kind:GetClass() return self.class end
function kind:IsNPC() return self.class=="npc_citizen" end
function kind:Remove() self.removed=true end
function kind:SetKeyValue() end
function kind:Spawn() end
function kind:Activate() end
function kind:LocalToWorld(v) return v end
ents={Create=function(class)
    local e=setmetatable({class=class},kind)
    entities[#entities+1]=e
    return e
end}
local playerPos=Vector(12,13,14)
local me=setmetatable({move=1,pos=playerPos,angles=Angle(1,2,3)},kind)
me:SelectWeapon("weapon_pistol")
player={GetHumans=function() return {me} end}
function LocalPlayer() return me end
local model=string.rep("a",64)
file={Find=function() return {},{model} end}
local delayed, bindingDelay, deferred, rejected
local driving = {}
mmdhl={
    Spawn=function(ply,id,opts,done)
        assert(id==model and ply==me)
        local e=ents.Create(opts.role=="citizen" and "npc_citizen" or "prop_ragdoll")
        e:SetPos(Vector(unpack(opts.position)))
        e.person={m={seed=1234,state="awake"},selection=256,rest=e:IsNPC() and "awake" or "lifeless"}
        if delayed then delayed=done else done(e) end
    end,
    life={
        MayAsk=function() return true end,
        Asked=function(_,ent,action,_,token)
            local p=ent.person
            if mmdhl.life.CHOICE then assert(token==p.selection) else assert(token==nil) end
            if rejected then return false end
            if action=="sleep" then assert(p.rest=="awake","Sleep needs a living actor") end
            ent.action=action
            p.rest=action=="sleep" and "asleep" or "awake"
            p.m.state=p.rest
            p.selection=p.selection+256
            if token then return true end
        end,
        Person=function(e) if not bindingDelay then return e.person end end
    },
    active={
        HandBack=function(e) e.returned=true end,
        Waiting=function() return next(driving)~=nil end,
        Driven=function() return driving end
    }
}
timer={Simple=function(seconds,fn) if seconds>0 then deferred=fn else fn() end end}
dofile(path)
local S = assert(NLCharacterScene)
if CLIENT then
    local cmd={
        ClearMovement=function() end,
        SetButtons=function(c,n) c.buttons=n end,
        SetViewAngles=function(c,v) c.angles=v end
    }
    assert(S.stage("action").fov==65)
    assert(not pcall(S.drive,-1,4))
    S.drive(2,4)
    assert(not pcall(S.drive,4,5))
    now=3
    hooks.CreateMove(cmd)
    assert(cmd.buttons==0,"No firing another weapon")
    me:SelectWeapon("weapon_physgun")
    hooks.CreateMove(cmd)
    assert(cmd.buttons==1)
    now=5
    hooks.CreateMove(cmd)
    assert(cmd.buttons==0)
    assert(S.stage("six").fov==75)
    assert(hooks.CalcView().fov==75)
    S.close()
    assert(not next(hooks) and not NLCharacterScene)
else
    local ids={model:sub(1,8)}
    assert(not pcall(S.stage,"missing",ids))
    assert(not pcall(S.stage,"one",{"short"}))
    local other = ents.Create("own_prop")
    S.stage("stock",ids)
    assert(#entities==3 and IsValid(other))
    bindingDelay=true
    local status=S.stage("six",ids)
    assert(not status.ready and deferred and #status.requests==0)
    bindingDelay=false
    deferred()
    deferred()
    assert(not IsValid(entities[2]) and not IsValid(entities[3]))
    assert(status.ready and status.spawned==6 and status.awakeRequested==2)
    assert(status.sleepRequested==2 and #status.requests==6 and not status.requests[1].bound)
    assert(status.rigs[1].seed==1234 and status.rigs[3].bodies==18)
    local primary = entities[4]
    assert(primary:IsNPC() and entities[5].action=="awake" and entities[6].action=="sleep")
    assert(not pcall(S.drive,-1,3))
    S.drive(1,3)
    assert(not pcall(S.drive,2,3))
    now=1
    local held={
        npc=primary,id=7,bodies={[0]=entities[5]},
        drag={ply=me,grab=0,at=me.pos+Vector(4,0,0),reach=5,to=me.pos+Vector(6,0,0)}
    }
    driving[primary]=held
    hooks.Tick()
    assert(status.picks==1 and status.takes==1 and status.heldTicks==1)
    assert(status.peakError==1 and status.peakTargetError==2)
    driving[primary]=nil
    hooks.Tick()
    assert(status.releases==1 and status.returns==1)
    now=5
    hooks.Tick()
    assert(not hooks.Tick)
    mmdhl.life.CHOICE="choice"
    local crowd=S.stage("twenty",ids)
    assert(crowd.ready and crowd.spawned==20 and crowd.awakeRequested==7 and crowd.sleepRequested==6)
    assert(#crowd.requests==19 and crowd.requests[1].bound and crowd.requests[3].action=="sleep")
    for _,entry in ipairs(crowd.requests) do assert(entry.accepted) end
    assert(S.stage("pile",ids).spawned==6)
    rejected=true
    local denied=S.stage("six",ids)
    assert(denied.error and not denied.ready and #denied.requests==1 and not denied.requests[1].accepted)
    rejected=false
    bindingDelay=true
    local cancelled=S.stage("six",ids)
    S.stage("removed",ids)
    bindingDelay=false
    deferred()
    assert(not cancelled.ready and #cancelled.requests==0)
    delayed=true
    assert(not S.stage("one",ids).ready)
    S.stage("removed",ids)
    local late=entities[#entities]
    delayed(late)
    assert(not IsValid(late))
    S.close()
    for i=2,#entities do assert(not IsValid(entities[i])) end
    assert(IsValid(other) and me.pos==playerPos and me.move==1 and me.weapon:GetClass()=="weapon_pistol")
    assert(not next(hooks) and not NLCharacterScene)
end
print("PASS "..mode)
