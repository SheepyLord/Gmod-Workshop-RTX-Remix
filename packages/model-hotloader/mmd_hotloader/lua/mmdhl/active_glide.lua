-- One that is hit while it runs goes on where one sees it (client, ADR 0562).
--
-- A client draws an NPC about a tenth of a second late, between two places the server told it. The body that takes over from it
-- (active.lua), and the ragdoll the server makes of a dead one, have no earlier place: they are drawn at once where the NPC was
-- when it was hit, which is where the NPC on the screen would have been a tenth of a second later. One that ran at 200 inches a
-- second jumped 20 ahead from one picture to the next. Now the body begins where the NPC was drawn, and what is between the two
-- is gone after Glide.LASTS seconds. Nothing of this for one that stood, and nothing runs in between.
local M=mmdhl.active if not (M and CLIENT) then return end
local G={} M.Glide=G
-- From how far on, and up to how far (further it was moved, not running), inches; and how long, seconds.
G.LEAST,G.MOST,G.LASTS=1.5,70,.18
local list=setmetatable({},{__mode='k'}) G.list=list
local PELVIS='ValveBiped.Bip01_Pelvis'
local move=Vector()

-- What is left of it at a time: all at first, none at the end, and no jolt at either.
function G.Share(t)
 local k=t/G.LASTS
 if k<=0 then return 1 elseif k>=1 then return 0 end
 return 1-k*k*(3-2*k)*.35-k*.65
end
local function build(ent,count)
 local g=list[ent] if not g then return end
 local who=mmdhl.Characters and mmdhl.Characters()[ent]
 if g.ended then return end
 if g.generation and (not who or g.generation~=who.generation or g.instance~=who.instance)
    or ent:IsDormant() or g.origin and ent:GetPos():DistToSqr(g.origin)>G.MOST^2 then
  g.ended=true return
 end
 local share=G.Share(CurTime()-g.at)
 if share<=0 then return end
 move:SetUnpacked(g.x*share,g.y*share,g.z*share)
 for i=0,count-1 do
  local m=ent:GetBoneMatrix(i)
  if m then m:SetTranslation(m:GetTranslation()+move) ent:SetBoneMatrix(i,m) end
 end
end
local function over(ent)
 local g=list[ent] if not g then return end
 list[ent]=nil
 if IsValid(ent) then ent:RemoveCallback('BuildBonePositions',g.id) end
end
G.Over=over
local function pelvis(ent)
 local bone=ent:LookupBone(PELVIS) if not bone then return nil end
 ent:SetupBones()
 local m=ent:GetBoneMatrix(bone)
 return m and m:GetTranslation() or nil
end
-- Where an NPC was in the last picture. (Not where it is by now: the server stops it as its body takes over, and with that a client no longer
-- draws it late: one that walked was seven inches further on in that very picture. Its bones are those of the last picture until they are
-- asked for anew; G.LATE, inches: further off they are older than that.)
G.LATE=30
local function lastSeen(ent)
 local bone=ent:LookupBone(PELVIS) if not bone then return nil end
 local m=ent:GetBoneMatrix(bone) local was=m and m:GetTranslation() or nil
 local is=pelvis(ent)
 if was and is and was:DistToSqr(is)<G.LATE*G.LATE then return was end
 return is
end
-- from: the NPC whose place this one takes. Returns whether there was anything between the two.
function G.Begin(ent,from)
 if not IsValid(ent) then return false end
 over(ent)
 if not IsValid(from) or from:IsDormant() then return false end
 local a,b=lastSeen(from),pelvis(ent)
 if not a or not b then return false end
 local x,y,z=a.x-b.x,a.y-b.y,a.z-b.z
 local far=x*x+y*y+z*z
 if far<G.LEAST^2 or far>G.MOST^2 then return false end
 -- The new body already has its feet on the floor. A shorter or crouched
 -- source pose may lag behind it horizontally, but must not sink both soles.
 if z<0 then
  for _,name in ipairs({'L_Foot','R_Foot'}) do
   local foot=ent:LookupBone('ValveBiped.Bip01_'..name)
   local m=foot and ent:GetBoneMatrix(foot)
   if m then
    local at=m:GetTranslation()
    local tr=util.TraceLine({start=at,endpos=at+Vector(0,0,z-4),mask=MASK_SOLID,filter={ent,from},output={}})
    if tr.Hit then z=math.max(z,math.min(0,tr.HitPos.z+4-at.z)) end
   end
  end
 end
 if x*x+y*y+z*z<G.LEAST^2 then return false end
 local who=mmdhl.Characters and mmdhl.Characters()[ent]
 local g={x=x,y=y,z=z,at=CurTime(),origin=ent.GetPos and ent:GetPos(),generation=who and who.generation,instance=who and who.instance}
 g.id=ent:AddCallback('BuildBonePositions',build) list[ent]=g
 ent:InvalidateBoneCache()
 timer.Simple(G.LASTS+.05,function() if list[ent]==g then over(ent) end end)
 return true
end
hook.Add('MMDHLCharacterAppeared','MMDHL.Glide',function(ent,who)
 if (who.kind=='body' or who.kind=='corpse') and IsValid(who.from) and who.from:IsNPC() and ent:EntIndex()>0 then G.Begin(ent,who.from) end
end)
return G
