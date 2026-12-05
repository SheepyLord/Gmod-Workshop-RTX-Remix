# 0342. Native balance and leg contact ownership

Accepted on 2026-12-05 for the Model Hotloader package. The user selected the standing and stumbling behavior of `d10b8e04ddaf`, Delirium’s own steps under a level physgun and internal leg contacts by default. They selected the small limb-only floor reaction and approved the combination at `80c92232942d`.

The server supplies the original directional shot impulse to the native task once. The native solver chooses the balancing steps and drives the get-up clip at the host tick interval. At takeover the controller can open a cramped standing pose. During a level hold it bounds excess common upward motion and preserves the relative motion of the legs. Once the torso has landed, the elbows and knees can writhe against the resting pose.

The host can transfer leg self-collision to Source or turn it off. Source receives separating hulls before its contact pairs are enabled. Switching back releases the cached contacts while preserving the physgun grip. The default setting is `mmdhl_active_ragdoll_leg_self_collision 2`. The feature itself is experimental and off by default.

An activated solver can create worker threads with a single actor. The DLL is pinned before the solver opens so those workers have valid code after map teardown. An unused module can unload normally.

The integration tests replay the reference module’s recorded inputs and exercise both spawn routes in the separate game copy. [Release evidence](../handover/active-ragdoll-accepted-report.md)
