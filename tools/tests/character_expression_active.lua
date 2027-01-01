-- The Active harness supplies a character, its carrier and a stub native
-- driver. Check the fallback writer and physical ownership independently.
function scenarios.expression_fallback()
 local w=game('server',true,{drive=true})
 local morphs={{name='mouth_a'},{name='brows_worry'},{name='blink'}}
 mmdhl.GetMorphs=function() return morphs end
 w.set('mmdhl_active_ragdoll',1)
 local rag=w.ragdoll()
 local st={ent=rag,full=100}
 local F=w.M.Face
 st.faceRng=471
 local previous
 for i=1,32 do
  F.Hit(st,w.now,18,'shot')
  local current=st.faceCue.style
  check(current~=previous,'different readable choices on a sparse face')
  previous=current w.advance(5)
 end
 w.set('mmdhl_active_ragdoll_face_hit_style',2)
 F.Hit(st,w.now,15,'shot')
 local cue=st.faceCue
 check(cue.style==2,'a forced clench survives the lack of teeth')
 w.advance(.1) F.Hit(st,w.now,22,'shot')
 check(st.faceCue==cue,'one burst reinforces a chosen expression')
 F.Tick(st,w.now,'pain',.7,1)
 check((st.facePublished or '')~='','the writer published a fallback')
 rag.MMDHLBeforeFace={}
 w.advance(.2) F.Tick(st,w.now,'pain',.7,1)
 check((st.facePublished or '')=='' and st.faceCue==nil,'a snapshot owns the face')
 rag.MMDHLBeforeFace=nil
 w.set('mmdhl_active_ragdoll',0)
 check(not w.errors,w.errors)
end

function scenarios.expression_ownership()
 local w=game('server',true,{drive=true})
 w.set('mmdhl_active_ragdoll',1)
 local A=w.M
 local U=A.Muscles
 local rag=w.ragdoll()
 A.Wake(rag,NULL)
 local st=assert(A.Driven()[rag])
 local dt=engine.TickInterval()
 stood(A,rag,st,0)
 local blocked=false
 A.Support={Free=function(_,k) return not (blocked and k==1) end}
 local o=U.Begin(st,'lie',w.now)
 o.limbs[1].x,o.limbs[1].k=1,1
 o.quiet,o.since,o.how=w.now-1,w.now-.5,'back'
 o.plan={{what='arm',k=1,from=0,to=3,s=.5}}
 blocked=true
 U.Lie(st,w.now,dt,5,.75)
 check(o.limbs[1].k==0 and not o.limbs[1].x,'a restraint discards the last target')
 blocked=false
 w.advance(dt) U.Lie(st,w.now,dt,5,.75)
 check(o.limbs[1].k==0 and not o.limbs[1].x,'a released limb does not replay the request')
 blocked=true
 w.advance(dt) U.Die(st,w.now,dt)
 check(o.lost[1] and not o.lost[2],'one blocked limb at handoff')
 blocked=false
 w.advance(dt) U.Die(st,w.now,dt)
 check(o.lost[1],'an interruption cannot reapply motor tension')
 w.advance(2)
 check(not U.Die(st,w.now,dt),'the release ends without a timer')
 w.set('mmdhl_active_ragdoll',0)
 check(not w.errors,w.errors)
end
