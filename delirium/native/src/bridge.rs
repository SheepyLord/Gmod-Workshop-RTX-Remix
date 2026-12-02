//! The engine's side of the module: bodies fitted to a carrier skeleton, actors that step, and what Lua reads back.
//!
//! Delirium Physics moves the body with its own physics (its LEAD mode) and the game's ragdoll follows it, as the
//! engine's guide tells hosts to do: a game's own joints lack the armature its muscles are tuned for. Everything
//! here is in metres and quaternions; lib.rs converts from and to inches and Source's angles.
//!
//! A carrier is an 18-body ValveBiped skeleton, the engine's body has 21 parts. Every physical bone is on a part,
//! the spine's and the neck's other bones are on parts too so that a takeover places every part where the bones
//! are, and the pose handed back turns only the 18 physical bones: the others stay rigid on their parent, as
//! Source's ragdoll holds them, so no body is ever asked to leave its joint.

use crate::getup;
use crate::math;
use crate::math::*;
use delirium_physics as nm;
use std::collections::HashMap;
use std::ffi::{CString, c_char};

/// The engine's own step, in seconds.
pub const STEP: f32 = 1.0 / 60.0;
/// The steps a fresh agent runs before it is placed for good, and after (spawn says why).
const WARM_STEPS: u32 = 2;
const AFTER_STEPS: u32 = 1;
/// The most the fit's ankles are moved to meet a model's sole, metres.
const MOST_DROP: f32 = 0.4;
/// The physical bodies of a carrier.
pub const BODIES: usize = 18;
/// How many numbers `Engine::state` writes.
pub const STATE: usize = 35;
/// Steps one call may run before the rest of the time is dropped (a hitch must not snowball).
const MAX_STEPS: u32 = 4;

pub type Frame = (V3, Q);

#[derive(Clone, Debug)]
pub struct Bone {
    /// The parent's index, before this bone's own; -1 for the root.
    pub parent: i32,
    /// The bind pose in model space, metres.
    pub pos: V3,
    pub rot: Q,
    /// The engine part this bone turns with (-1: rigid on its parent), for the rig.
    pub part: i32,
    /// The engine joint this bone's place gives (-1: none), for the fit.
    pub joint: i32,
    /// The carrier's physical body (0..17) or -1.
    pub physics: i32,
}

#[derive(Clone, Copy, Debug)]
pub struct BodyOptions {
    /// NM_SIZE_REAL 0, NM_SIZE_BASE 1, NM_SIZE_AUTO 2.
    pub size_mode: i32,
    /// Kilograms; 0 keeps the fitted weight.
    pub weight: f32,
    /// How far a long neck may go past a person's (1: the fit's own cap).
    pub neck: f32,
    /// The head capsule moved up the neck (metres) and made thicker (1: as fitted).
    pub head_raise: f32,
    pub head_grow: f32,
    /// The ankles fitted this far (metres) under the foot bones, along the skeleton's z: the engine's foot is a bare
    /// one, and a model in shoes or heels stands higher over its sole than that. Its legs are that much longer to
    /// the engine, as a person's in heels are.
    pub drop: f32,
}

impl Default for BodyOptions {
    fn default() -> Self {
        BodyOptions { size_mode: 2, weight: 0.0, neck: 1.0, head_raise: 0.0, head_grow: 1.0, drop: 0.0 }
    }
}

struct Body {
    build: *mut nm::NmBuild,
    scale: f32,
    bones: Vec<Bone>,
    /// Each bone's bind rotation under its parent, and its origin in the parent's frame.
    local: Vec<Q>,
    offset: Vec<V3>,
    /// The bone of each physical body.
    phys: [usize; BODIES],
    /// The physical body each of the engine's 21 parts rides with: its own bone's, or the nearest one above it
    /// (the spine's and the neck's bones without a body ride their parent's, as Source's ragdoll holds them).
    part_body: [usize; PARTS],
    /// Each part's mass (kg) and inertia about its own axes (kg m^2), and each physical body's mass: the sum of its
    /// parts'. The host's units.
    part_mass: [f32; PARTS],
    part_inertia: [V3; PARTS],
    body_mass: [f32; BODIES],
    /// Its get-up clips, made when one of its actors first gets up (or why it has none).
    clips: std::sync::OnceLock<Result<getup::Clips, String>>,
    users: usize,
}

impl Body {
    /// The host's seconds one engine step takes: a body run at another size has its own clock (the square root of
    /// its scale), so a small character falls at a small character's pace.
    fn tick(&self) -> f32 {
        STEP * self.scale.sqrt()
    }
}

struct Actor {
    agent: *mut nm::NmAgent,
    rig: *mut nm::rig::NmRig,
    world: *mut nm::NmWorld,
    body: u32,
    prev: Vec<Frame>,
    cur: Vec<Frame>,
    bank: f32,
    steps: u64,
    events: Vec<String>,
    broken: Option<String>,
    /// The game's colliders of this body (see `Engine::feel`): what they did in the game's last step, where each
    /// one's centre of mass is in its own frame, and what each was last told to do (velocity and spin, world, and
    /// where that was to take it).
    seen: Vec<Seen>,
    centres: [V3; BODIES],
    sent: [Option<(V3, V3, V3)>; BODIES],
    drag: Option<Drag>,
    getup: Option<Getup>,
    ease: Option<Ease>,
    /// Where the feet stood after the last step, while both stood (see `Engine::plant`).
    feet: Option<[V3; 2]>,
    /// The boxes of its world (`Engine::set_boxes`: the 13 numbers each, the kinds, the spins): a world made again
    /// for it gets them again.
    boxes: (Vec<f32>, Vec<i32>, Vec<f32>),
}

/// A takeover's ease. The engine's joints cannot hold every pose a game hands it: its elbow is a hinge, and a
/// game's animation turns a forearm about its own length; a wrist or a neck may be past the engine's range; a body
/// that lay as the game's ragdoll lies as the game's joints let it. The engine pulls such a pose into its own in its
/// first step (up to 14 cm and 80 degrees at a hand, measured at an NPC's takeover), which showed as a jump. So the
/// pose handed out begins as the pose taken: each physical body's turn against the engine's at the takeover, and the
/// hips' place against the engine's, are kept and fade out over `span` seconds. How long depends on how far the two
/// poses are apart (the user's request of 2026-12-02 for the third round: no transition of a set length): a pose the
/// engine can hold as it is fades in EASE_LEAST, one whose furthest body is a right angle off in a third of a second
/// more, and none takes longer than EASE_MOST.
struct Ease {
    local: [Q; BODIES],
    hips: V3,
    t: f32,
    span: f32,
}

/// A get-up under way: the clip, the seconds into it, whether it is over (the body is held in its last pose), and
/// how low the lowest joint of the carrier was as it lay.
struct Getup {
    rise: getup::Rise,
    t: f32,
    over: bool,
    low: f32,
}

/// One collider as the game's physics left it: where its frame is, and how its centre of mass moves (m/s) and how
/// it turns (rad/s, world axes).
#[derive(Clone, Copy, Debug)]
pub struct Seen {
    pub pos: V3,
    pub rot: Q,
    pub vel: V3,
    pub spin: V3,
}

/// A pull on one part toward a point, as the engine's own playroom drags a body: a damped spring with a most force.
#[derive(Clone, Copy, Debug)]
struct Drag {
    part: i32,
    /// The point pulled, in the part's own frame.
    local: V3,
    target: V3,
    /// Newtons a metre, and the most newtons, for a body of the engine's own weight (heavier bodies get more).
    stiffness: f32,
    most: f32,
}

/// The engine's parts.
pub const PARTS: usize = 21;
/// The weight (kg) the playroom's pull is tuned for.
const PULL_WEIGHT: f32 = 77.0;
/// How long a takeover's ease lasts, seconds: the least, what each radian of the furthest body's turn and each metre
/// of the hips' way add to it, and the most.
const EASE_LEAST: f32 = 0.15;
const EASE_TURN: f32 = 0.22;
const EASE_WAY: f32 = 1.5;
const EASE_MOST: f32 = 0.6;
/// The steps a body held on the pose it lies in is given before its get-up begins.
const SETTLE_STEPS: u32 = 4;
/// How far from its part's middle the two pushes of a turn are put, metres.
const COUPLE_ARM: f32 = 0.1;
/// How far under the lowest joint of the pose it lay in a carrier's joint may go while it gets up, metres.
const JOINT_SLACK: f32 = 0.005;
/// The engine's foot parts (left, right), and how fast (m/s, along the ground) a foot that touches the ground may
/// move and still be standing: see `Engine::plant`.
const FEET: [i32; 2] = [3, 6];
const CREEP_MOST: f32 = 0.06;
/// A collider this far (metres) from where it was sent was not pushed there in one step of the game's physics: it
/// was removed, built again or put somewhere, and how it moves says nothing about a push.
const LOST: f32 = 0.6;

/// A patch of ground as heights on a grid: `heights[x + y * nx]` at (x0 + x * cell, y0 + y * cell), metres.
pub struct Ground<'a> {
    pub x0: f32,
    pub y0: f32,
    pub cell: f32,
    pub nx: usize,
    pub ny: usize,
    pub heights: &'a [f32],
}

/// Where the engine's own body has, from the middle of its hip joints, its hips' place and its first spine joint, and
/// from the middle of its collarbones' joints the lower joint of its neck (to its left, forward, up; metres), with
/// the widths they are measured against.
#[derive(Clone, Copy, Debug, Default)]
struct Seat {
    hips: V3,
    spine: V3,
    hip_width: f32,
    neck: V3,
    collar_width: f32,
}

/// A right-handed set at the middle of a left and a right joint of a body that stands along z: from right to left,
/// forward, up. With the middle and the joints' distance; None when the two are one point or one over the other.
fn axes(left: V3, right: V3) -> Option<([V3; 3], V3, f32)> {
    let width = length(sub(left, right));
    if !(width > 1e-3) {
        return None;
    }
    let side = scale(sub(left, right), 1.0 / width);
    let up = sub([0.0, 0.0, 1.0], scale(side, side[2]));
    let l = length(up);
    if !(l > 0.2) {
        return None;
    }
    let up = scale(up, 1.0 / l);
    Some(([side, cross(side, up), up], scale(add(left, right), 0.5), width))
}

fn into(basis: &[V3; 3], v: V3) -> V3 {
    [dot(v, basis[0]), dot(v, basis[1]), dot(v, basis[2])]
}

fn out_of(basis: &[V3; 3], c: V3) -> V3 {
    add(add(scale(basis[0], c[0]), scale(basis[1], c[1])), scale(basis[2], c[2]))
}

pub struct Engine {
    base: *mut nm::NmBuild,
    seat: Seat,
    /// Whether two or more bodies due a step are stepped on the pool's threads (on unless a test or a setting says no).
    pub side_by_side: bool,
    bodies: HashMap<u32, Body>,
    actors: HashMap<u32, Actor>,
    next: u32,
    /// How many of the number table's slots have no value (0 with the built-in table).
    pub missing: i32,
}

// The engine is only ever called from the game's main thread; the pointers it holds are its own.
unsafe impl Send for Engine {}
// A step hands each due actor to one thread of the pool, with the body it was made from to read: the engine steps a
// world's agents the same way itself (nm_world_step_agents), an agent keeps its own copy of its build, and every
// actor here has a world of its own.
unsafe impl Send for Actor {}
unsafe impl Sync for Body {}

/// The most threads a step uses, and the fewest bodies due that are worth handing out.
const MOST_THREADS: usize = 6;

unsafe extern "system" {
    fn GetModuleHandleExW(flags: u32, address: *const std::ffi::c_void, module: *mut *mut std::ffi::c_void) -> i32;
}

/// The threads several bodies are stepped on: half the computer's, at most MOST_THREADS; none on a computer with
/// fewer than four. Made at the first step that has two bodies due. A module with threads of its own must stay in
/// the process (the game unloads a module when its Lua state closes, a map change, and a parked thread would wake
/// in code that is gone): it is pinned here, once.
static POOL: std::sync::OnceLock<Option<rayon::ThreadPool>> = std::sync::OnceLock::new();
/// Whether standing feet are kept from creeping (`Engine::plant`); off for the trials that measure the creep.
static PLANT: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(true);

fn pool() -> Option<&'static rayon::ThreadPool> {
    POOL.get_or_init(|| {
        let cores = std::thread::available_parallelism().map_or(1, |n| n.get());
        let threads = (cores / 2).min(MOST_THREADS);
        if threads < 2 {
            return None;
        }
        // GET_MODULE_HANDLE_EX_FLAG_PIN | GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS
        let mut module = std::ptr::null_mut();
        if unsafe { GetModuleHandleExW(1 | 4, pool as *const std::ffi::c_void, &mut module) } == 0 {
            return None;
        }
        rayon::ThreadPoolBuilder::new().num_threads(threads).thread_name(|i| format!("nldelirium {i}")).build().ok()
    }).as_ref()
}

/// How many threads steps use: 0 before two bodies were ever due at once, 1 when there is no pool (bodies are
/// stepped one after another), else the pool's.
pub fn threads() -> usize {
    POOL.get().map_or(0, |p| p.as_ref().map_or(1, |p| p.current_num_threads()))
}

fn last_error() -> String {
    let mut buf = vec![0u8; 512];
    unsafe { nm::nm_last_error(buf.as_mut_ptr() as *mut c_char, buf.len() as i32) };
    let end = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
    String::from_utf8_lossy(&buf[..end]).into_owned()
}

fn check(code: i32, what: &str) -> Result<i32, String> {
    if code < 0 { Err(format!("{what}: {} ({code})", last_error())) } else { Ok(code) }
}

fn text(s: &str) -> Result<CString, String> {
    CString::new(s).map_err(|_| "a text with a zero byte in it".to_string())
}

fn finite(values: &[f32]) -> bool {
    values.iter().all(|v| v.is_finite())
}

fn finite_q(q: &Q) -> bool {
    finite(q)
}

impl Engine {
    /// Opens the engine on its built-in stand-in numbers and character (no game file is read).
    /// `crash_dir`: where a fault inside the engine leaves its note, or none.
    pub fn open(crash_dir: Option<&str>) -> Result<Engine, String> {
        unsafe {
            if let Some(dir) = crash_dir {
                let dir = text(dir)?;
                nm::nm_crash_report(dir.as_ptr());
            }
            let missing = nm::nm_unlock_own(std::ptr::null());
            let need = nm::nm_own_character(std::ptr::null_mut(), 0);
            if need <= 1 {
                return Err("the engine has no built-in character".into());
            }
            let mut json = vec![0u8; need as usize];
            nm::nm_own_character(json.as_mut_ptr() as *mut c_char, need);
            check(nm::character::nm_init_character(json.as_ptr() as *const c_char), "the character")?;
            let base = nm::character::nm_build_from_character(json.as_ptr() as *const c_char);
            if base.is_null() {
                return Err(format!("the character's build: {}", last_error()));
            }
            // The engine's own body, standing: where its hips and lower spine sit over its hip joints, and its neck
            // over its collarbones (create_body seats a carrier's the same way).
            let agent = nm::nm_agent_create(base, [0.0f32; 3].as_ptr(), 0.0, 0.5);
            if agent.is_null() {
                return Err(format!("the character's agent: {}", last_error()));
            }
            let joint = |part: i32| {
                let mut at = [0.0f32; 3];
                nm::nm_agent_get_joint(agent, part, std::ptr::null_mut(), at.as_mut_ptr(), std::ptr::null_mut(), std::ptr::null_mut(), std::ptr::null_mut());
                at
            };
            let mut hips = [0.0f32; 3];
            nm::nm_agent_get_part_transform(agent, 0, hips.as_mut_ptr(), std::ptr::null_mut());
            let (legs, collar) = (axes(joint(1), joint(4)), axes(joint(13), joint(17)));
            let (spine, neck) = (joint(7), joint(11));
            nm::nm_agent_destroy(agent);
            let (Some((lb, lm, lw)), Some((cb, cm, cw))) = (legs, collar) else { return Err("the engine's own character has no hips or no collarbones".into()) };
            let seat = Seat { hips: into(&lb, sub(hips, lm)), spine: into(&lb, sub(spine, lm)), hip_width: lw, neck: into(&cb, sub(neck, cm)), collar_width: cw };
            Ok(Engine { base, seat, side_by_side: true, bodies: HashMap::new(), actors: HashMap::new(), next: 1, missing })
        }
    }

    pub fn version() -> i32 {
        nm::nm_version()
    }

    pub fn actor_count(&self) -> usize {
        self.actors.len()
    }

    pub fn body_count(&self) -> usize {
        self.bodies.len()
    }

    fn id(&mut self) -> u32 {
        let id = self.next;
        self.next = self.next.wrapping_add(1).max(1);
        id
    }

    /// A body for one carrier skeleton. Returns its id, the scale it runs at, its weight in kilograms, and how low it
    /// reaches standing in the bind pose (the skeleton's z, metres): where its soles are.
    pub fn create_body(&mut self, bones: Vec<Bone>, options: BodyOptions) -> Result<(u32, f32, f32, f32), String> {
        let n = bones.len();
        if n == 0 || n > 512 {
            return Err("a skeleton of 1 to 512 bones".into());
        }
        let mut phys = [usize::MAX; BODIES];
        for (b, bone) in bones.iter().enumerate() {
            if bone.parent >= b as i32 || bone.parent < -1 {
                return Err(format!("bone {b}'s parent must come before it"));
            }
            if !finite(&bone.pos) || !finite(&bone.rot) {
                return Err(format!("bone {b}'s bind pose is not a number"));
            }
            if !(-1..21).contains(&bone.part) || !(-1..21).contains(&bone.joint) {
                return Err(format!("bone {b}'s part must be -1 to 20"));
            }
            if bone.physics >= 0 {
                let i = bone.physics as usize;
                if i >= BODIES || phys[i] != usize::MAX {
                    return Err(format!("bone {b}'s physical body {i} is out of range or taken"));
                }
                if bone.part < 0 {
                    return Err(format!("physical bone {b} is on no part"));
                }
                phys[i] = b;
            }
        }
        if let Some(i) = phys.iter().position(|&b| b == usize::MAX) {
            return Err(format!("the skeleton has no bone for physical body {i}"));
        }
        if bones[phys[0]].part != 0 {
            return Err("physical body 0 must be the hips (part 0)".into());
        }
        let parents: Vec<i32> = bones.iter().map(|b| b.parent).collect();
        let places: Vec<f32> = bones.iter().flat_map(|b| b.pos).collect();
        let mut map: Vec<i32> = bones.iter().map(|b| b.joint).collect();
        let mut joints = [0.0f32; 63];
        unsafe {
            check(nm::rig::nm_rig_joints(n as i32, parents.as_ptr(), places.as_ptr(), map.as_mut_ptr(), joints.as_mut_ptr()), "the joints")?;
            self.seat(&bones, &mut joints);
            if options.drop.is_finite() && options.drop != 0.0 {
                // Joints 3 and 6 are the ankles.
                let drop = options.drop.clamp(-MOST_DROP, MOST_DROP);
                joints[3 * 3 + 2] -= drop;
                joints[6 * 3 + 2] -= drop;
            }
            let build = if (options.neck - 1.0).abs() > 1e-3 && options.neck > 0.0 {
                // A long neck on purpose: the fit at the size the mode picks, by hand (nm_build_fit_sized has no neck).
                let s = nm::rig::nm_size_scale(self.base, joints.as_ptr(), options.size_mode);
                if !(s > 0.0) {
                    return Err(format!("the size: {}", last_error()));
                }
                let scaled: Vec<f32> = joints.iter().map(|x| x / s).collect();
                let b = nm::nm_build_fit_neck(self.base, scaled.as_ptr(), options.neck);
                if b.is_null() {
                    return Err(format!("the fit: {}", last_error()));
                }
                // The scale is the build's own business in nm_build_fit_sized; here it is kept beside it.
                (b, s)
            } else {
                let b = nm::nm_build_fit_sized(self.base, joints.as_ptr(), options.size_mode);
                if b.is_null() {
                    return Err(format!("the fit: {}", last_error()));
                }
                (b, nm::nm_build_get_scale(b))
            };
            let (build, scale) = build;
            if (nm::nm_build_get_scale(build) - scale).abs() > 1e-4 {
                // nm_build_fit_neck leaves the scale at 1: a long neck is only offered at the body's own size.
                nm::nm_build_destroy(build);
                return Err("a long neck needs the body's own size (size mode 0)".into());
            }
            if options.weight > 0.0 {
                check(nm::nm_build_set_weight(build, options.weight), "the weight")?;
            }
            if options.head_raise != 0.0 || (options.head_grow - 1.0).abs() > 1e-3 {
                check(nm::nm_build_set_head(build, options.head_raise, options.head_grow), "the head")?;
            }
            let weight = nm::nm_build_get_weight(build);
            // An agent is made with its lowest point at the height asked for: where that is in the skeleton's space.
            // The same agent says what each part weighs.
            let (low, mut part_mass, mut part_inertia) = {
                let agent = nm::nm_agent_create(build, [0.0f32; 3].as_ptr(), 0.0, 0.5);
                if agent.is_null() {
                    let why = last_error();
                    nm::nm_build_destroy(build);
                    return Err(format!("the agent: {why}"));
                }
                let (mut at, mut was) = ([0.0f32; 3], [0.0f32; 3]);
                nm::nm_agent_get_part_transform(agent, 0, at.as_mut_ptr(), std::ptr::null_mut());
                nm::nm_build_part_frame(build, 0, was.as_mut_ptr(), std::ptr::null_mut());
                let (mut masses, mut inertias) = ([0.0f32; PARTS], [[0.0f32; 3]; PARTS]);
                for k in 0..PARTS {
                    let (mut m, mut i, mut shape) = (0.0f32, [0.0f32; 3], [0.0f32; 3]);
                    if nm::nm_agent_get_part_body(agent, k as i32, &mut m, i.as_mut_ptr(), shape.as_mut_ptr()) > 0 && m.is_finite() && finite(&i) {
                        masses[k] = m.max(0.0);
                        inertias[k] = i;
                    }
                }
                nm::nm_agent_destroy(agent);
                (was[2] * scale - at[2], masses, inertias)
            };
            // The parts' masses are the engine's own body's (a person-sized one when the scale is not 1): as shares
            // of the weight the host sees, and the inertias with them (a length's square more at the host's size).
            let sum: f32 = part_mass.iter().sum();
            let share = if sum > 1e-3 { weight / sum } else { 1.0 };
            for k in 0..PARTS {
                part_mass[k] *= share;
                part_inertia[k] = math::scale(part_inertia[k], share * scale * scale);
            }
            let mut part_body = [0usize; PARTS];
            for (k, slot) in part_body.iter_mut().enumerate() {
                let own = bones.iter().position(|b| b.part == k as i32 && b.physics >= 0).or_else(|| bones.iter().position(|b| b.part == k as i32));
                let mut at = own;
                while let Some(b) = at {
                    if bones[b].physics >= 0 {
                        *slot = bones[b].physics as usize;
                        break;
                    }
                    at = (bones[b].parent >= 0).then(|| bones[b].parent as usize);
                }
            }
            let mut body_mass = [0.0f32; BODIES];
            for k in 0..PARTS {
                body_mass[part_body[k]] += part_mass[k];
            }
            let mut local = Vec::with_capacity(n);
            let mut offset = Vec::with_capacity(n);
            for bone in &bones {
                if bone.parent < 0 {
                    local.push(qnorm(bone.rot));
                    offset.push(bone.pos);
                } else {
                    let p = &bones[bone.parent as usize];
                    let inv = qconj(qnorm(p.rot));
                    local.push(qnorm(qmul(inv, qnorm(bone.rot))));
                    offset.push(qrot(inv, sub(bone.pos, p.pos)));
                }
            }
            let id = self.id();
            self.bodies.insert(id, Body { build, scale, bones, local, offset, phys, part_body, part_mass, part_inertia, body_mass, clips: std::sync::OnceLock::new(), users: 0 });
            Ok((id, scale, weight, low))
        }
    }

    /// Seats a carrier's joints as the engine's own body has them.
    ///
    /// The fit turns the hips by the line from the middle of the hip joints to the first spine joint, and the chest
    /// by the line from the middle of the collarbones to the neck's lower joint, and it hangs the legs from the
    /// hips' place. A ValveBiped carrier has those points elsewhere: its Pelvis bone is 8 cm over its hip joints
    /// and ahead of them, its first spine bones lie on the Pelvis, and its neck bone is straight over its
    /// collarbones. Fitted to the bones as they are, the first carriers measured got hips pitched 42 degrees and
    /// legs hung 6.6 cm too high: every takeover began with the engine pulling the hips 4 cm and the lower spine
    /// 20 degrees into its limits, the body stood ankle-deep in the floor, and its balance held a pose that was not
    /// the model's. None of the three joints is one the carrier's ragdoll turns about (the Spine bone rides the
    /// Pelvis, the neck bone the chest), so they go where the engine's own body has them: from the hip joints (the
    /// thigh bones) and the collarbones, at the carrier's own width. The spine joints no bone gives then lie on the
    /// line between their neighbours again.
    fn seat(&self, bones: &[Bone], joints: &mut [f32; 63]) {
        let get = |j: &[f32; 63], k: usize| [j[k * 3], j[k * 3 + 1], j[k * 3 + 2]];
        let put = |j: &mut [f32; 63], k: usize, v: V3| j[k * 3..k * 3 + 3].copy_from_slice(&v);
        let mut given = [false; 21];
        for b in bones.iter().filter(|b| (0..21).contains(&b.joint)) {
            given[b.joint as usize] = true;
        }
        if let Some((basis, mid, width)) = axes(get(joints, 1), get(joints, 4)) {
            let s = width / self.seat.hip_width;
            put(joints, 0, add(mid, scale(out_of(&basis, self.seat.hips), s)));
            put(joints, 7, add(mid, scale(out_of(&basis, self.seat.spine), s)));
            given[7] = true;
        }
        if let Some((basis, mid, width)) = axes(get(joints, 13), get(joints, 17)) {
            let s = width / self.seat.collar_width;
            let neck = add(mid, scale(out_of(&basis, self.seat.neck), s));
            // Only where it stays under the head's own joint.
            if length(sub(get(joints, 12), neck)) > 1e-3 && get(joints, 12)[2] > neck[2] {
                put(joints, 11, neck);
                given[11] = true;
            }
        }
        let chain = [0usize, 7, 8, 9, 10, 11, 12];
        given[0] = true;
        given[12] = true;
        for i in 1..chain.len() - 1 {
            if given[chain[i]] {
                continue;
            }
            let lo = (0..i).rev().find(|&k| given[chain[k]]).unwrap_or(0);
            let hi = (i + 1..chain.len()).find(|&k| given[chain[k]]).unwrap_or(chain.len() - 1);
            let (a, b) = (get(joints, chain[lo]), get(joints, chain[hi]));
            put(joints, chain[i], lerp(a, b, (i - lo) as f32 / (hi - lo) as f32));
        }
    }

    pub fn destroy_body(&mut self, id: u32) -> bool {
        match self.bodies.get(&id) {
            Some(b) if b.users == 0 => {
                let b = self.bodies.remove(&id).unwrap();
                unsafe { nm::nm_build_destroy(b.build) };
                true
            }
            _ => false,
        }
    }

    /// Every bone's world frame from the 18 physical bodies' frames: the other bones rigid on their parents.
    fn fill(body: &Body, bodies: &[Frame]) -> Vec<Frame> {
        let mut out: Vec<Frame> = Vec::with_capacity(body.bones.len());
        for (b, bone) in body.bones.iter().enumerate() {
            let f = if bone.physics >= 0 {
                let f = bodies[bone.physics as usize];
                (f.0, qnorm(f.1))
            } else if bone.parent >= 0 {
                let p = out[bone.parent as usize];
                (add(p.0, qrot(p.1, body.offset[b])), qnorm(qmul(p.1, body.local[b])))
            } else {
                // A root beside the hips: where the bind pose has it against the hips.
                let hips = &body.bones[body.phys[0]];
                let now = bodies[0];
                let turn = qmul(qnorm(now.1), qconj(qnorm(hips.rot)));
                (add(now.0, qrot(turn, sub(bone.pos, hips.pos))), qnorm(qmul(turn, qnorm(bone.rot))))
            };
            out.push(f);
        }
        out
    }

    fn flat(frames: &[Frame]) -> Vec<f32> {
        frames.iter().flat_map(|f| [f.0[0], f.0[1], f.0[2], f.1[0], f.1[1], f.1[2], f.1[3]]).collect()
    }

    /// An agent of `body` and its rig in `world`, where the carrier's 18 bodies are `now`, moving as from `before`.
    unsafe fn agent_for(body: &Body, world: *mut nm::NmWorld, now: &[Frame], before: Option<(&[Frame], f32)>, seed: f32)
                        -> Result<(*mut nm::NmAgent, *mut nm::rig::NmRig), String> {
        let n = body.bones.len();
        unsafe {
            // Made where the body is (its hips, at its lowest body's height): see the warm-up below.
            let low = now.iter().map(|f| f.0[2]).fold(f32::INFINITY, f32::min);
            let place = [now[0].0[0], now[0].0[1], low];
            let agent = nm::nm_agent_create(body.build, place.as_ptr(), 0.0, seed.clamp(0.0, 1.0));
            if agent.is_null() {
                return Err(format!("the agent: {}", last_error()));
            }
            // The agent stands in the bind pose, moved as a whole: the bones' bind frames go the same way.
            let (mut at, mut was) = ([0.0f32; 3], [0.0f32; 3]);
            nm::nm_agent_get_part_transform(agent, 0, at.as_mut_ptr(), std::ptr::null_mut());
            nm::nm_build_part_frame(body.build, 0, was.as_mut_ptr(), std::ptr::null_mut());
            let shift = sub(at, scale(was, body.scale));
            let rest: Vec<Frame> = body.bones.iter().map(|b| (add(b.pos, shift), qnorm(b.rot))).collect();
            let parents: Vec<i32> = body.bones.iter().map(|b| b.parent).collect();
            let map: Vec<i32> = body.bones.iter().map(|b| b.part).collect();
            let rig = nm::rig::nm_rig_create(agent, n as i32, parents.as_ptr(), Self::flat(&rest).as_ptr(), map.as_ptr());
            if rig.is_null() {
                let why = last_error();
                nm::nm_agent_destroy(agent);
                return Err(format!("the rig: {why}"));
            }
            let to = Self::flat(&Self::fill(body, now));
            let from = before.map(|(b, dt)| (Self::flat(&Self::fill(body, b)), dt));
            let (from_ptr, dt) = from.as_ref().map_or((std::ptr::null(), 0.0), |(f, dt)| (f.as_ptr(), *dt));
            // The engine carries what it knew of an agent's place over its next two steps, and a hit in those steps
            // reads the way from there to the body as the body's own motion. With agents made at the world's origin, a
            // shot in the tick of a takeover threw a character at 8 to 49 m/s, more the farther from the origin it
            // stood (the fourth PoC run); and a push in the step after a placing arrives at a quarter to a half of
            // its strength. So a fresh agent is made where its body is, placed, runs two steps here, where nothing
            // acts on it but its own weight (and the ground, if its world has any), is placed again, and runs one
            // more: a hit in the tick of the takeover then pushes as hard as the same hit a second later
            // (tests/body.rs). The last step leaves the body one step's fall (1.4 mm, 0.16 m/s) from where it was
            // handed over.
            for round in 0..2 {
                if nm::rig::nm_rig_take(rig, agent, to.as_ptr(), from_ptr, dt) < 0 {
                    let why = last_error();
                    nm::rig::nm_rig_destroy(rig);
                    nm::nm_agent_destroy(agent);
                    return Err(format!("the takeover: {why}"));
                }
                for _ in 0..if round == 0 { WARM_STEPS } else { AFTER_STEPS } {
                    nm::nm_agent_step(agent, world, body.tick());
                }
            }
            Ok((agent, rig))
        }
    }

    /// An actor of `body` where the carrier's 18 bodies are `now` (world, metres), moving as from `before`
    /// (their frames `dt` seconds earlier), with an empty world: give it ground before the first step.
    pub fn spawn(&mut self, body_id: u32, now: &[Frame], before: Option<(&[Frame], f32)>, seed: f32) -> Result<u32, String> {
        let Some(body) = self.bodies.get(&body_id) else { return Err("no such body".into()) };
        if now.len() != BODIES || before.is_some_and(|(b, dt)| b.len() != BODIES || !(dt > 0.0)) {
            return Err("18 frames, and a time over 0 with the earlier ones".into());
        }
        if now.iter().chain(before.iter().flat_map(|b| b.0.iter())).any(|f| !finite(&f.0) || !finite(&f.1)) {
            return Err("a body's frame is not a number".into());
        }
        unsafe {
            let world = nm::nm_world_create();
            nm::nm_world_set_scale(world, body.scale);
            let (agent, rig) = match Self::agent_for(body, world, now, before, seed) {
                Ok(made) => made,
                Err(why) => {
                    nm::nm_world_destroy(world);
                    return Err(why);
                }
            };
            let mut actor = Actor {
                agent,
                rig,
                world,
                body: body_id,
                prev: vec![],
                cur: vec![],
                bank: 0.0,
                steps: 0,
                events: vec![],
                broken: None,
                seen: vec![],
                centres: [[0.0; 3]; BODIES],
                sent: [None; BODIES],
                drag: None,
                getup: None,
                ease: None,
                feet: None,
                boxes: (vec![], vec![], vec![]),
            };
            Self::ease_to(body, &mut actor, now);
            actor.cur = Self::read(body, &actor);
            actor.prev = actor.cur.clone();
            let id = self.id();
            self.bodies.get_mut(&body_id).unwrap().users += 1;
            self.actors.insert(id, actor);
            Ok(id)
        }
    }

    /// A fresh agent for an actor in the world it has: in `pose` (the 18 bodies' frames, at rest), or with none in
    /// the pose and the motion its body has now.
    ///
    /// For a body that fell and was brought back to its feet: the engine's balance does not hold a body it has
    /// already lost. In the offline trials (twelve falls of each of two carriers) 3 of 24 helped-up bodies stayed
    /// up, however they were helped; with a fresh agent as they hung, as the engine's own playroom makes one after
    /// its learned get-up, 12 to 18 did; with a fresh agent standing where they hung, 23. What the old agent was
    /// doing ends with it: its tasks, its leashes, its health.
    pub fn renew(&mut self, id: u32, seed: f32, pose: Option<&[Frame]>) -> Result<(), String> {
        let Some(actor) = self.actors.get(&id) else { return Err("no such actor".into()) };
        let Some(body) = self.bodies.get(&actor.body) else { return Err("no such body".into()) };
        if actor.cur.len() != body.bones.len() || actor.prev.len() != body.bones.len() {
            return Err("the actor has no pose".into());
        }
        if pose.is_some_and(|p| p.len() != BODIES || p.iter().any(|f| !finite(&f.0) || !finite(&f.1))) {
            return Err("18 frames that are numbers".into());
        }
        let now: Vec<Frame> = pose.map_or_else(|| body.phys.iter().map(|&b| actor.cur[b]).collect(), |p| p.to_vec());
        let before: Vec<Frame> = body.phys.iter().map(|&b| actor.prev[b]).collect();
        let moved = pose.is_none() && actor.steps > 0 && now.iter().zip(&before).any(|(a, b)| a.0 != b.0 || a.1 != b.1);
        let (agent, rig) = unsafe { Self::agent_for(body, actor.world, &now, moved.then_some((&before[..], body.tick())), seed)? };
        // The colliders stay the body's: what they were told last is forgotten (the pose jumps), the pull ends with
        // the old agent.
        let fresh = Actor {
            agent,
            rig,
            world: actor.world,
            body: actor.body,
            prev: vec![],
            cur: vec![],
            bank: actor.bank,
            steps: actor.steps,
            events: vec![],
            broken: None,
            seen: vec![],
            centres: actor.centres,
            sent: [None; BODIES],
            drag: None,
            getup: None,
            ease: None,
            feet: None,
            boxes: actor.boxes.clone(),
        };
        let mut fresh = fresh;
        // In the pose and the motion the body has: it begins as it was seen. (In a pose given, the caller fades.)
        if pose.is_none() {
            Self::ease_to(body, &mut fresh, &now);
        }
        let cur = Self::read(body, &fresh);
        let old = self.actors.insert(id, Actor { prev: cur.clone(), cur, ..fresh }).unwrap();
        unsafe {
            nm::rig::nm_rig_destroy(old.rig);
            nm::nm_agent_destroy(old.agent);
        }
        Ok(())
    }

    pub fn destroy(&mut self, id: u32) -> bool {
        let Some(a) = self.actors.remove(&id) else { return false };
        unsafe {
            nm::rig::nm_rig_destroy(a.rig);
            nm::nm_agent_destroy(a.agent);
            nm::nm_world_destroy(a.world);
        }
        if let Some(b) = self.bodies.get_mut(&a.body) {
            b.users = b.users.saturating_sub(1);
        }
        true
    }

    /// Every bone's world frame as the engine has the body now: the physical bones turned as their parts, the
    /// others rigid on their parents, every bone at its own joint.
    fn read(body: &Body, actor: &Actor) -> Vec<Frame> {
        let n = body.bones.len();
        let mut out = vec![0.0f32; n * 4 + 3];
        let hips = unsafe { nm::rig::nm_rig_pose(actor.rig, actor.agent, out.as_mut_ptr()) };
        if hips < 0 {
            return actor.cur.clone();
        }
        let root = [out[n * 4], out[n * 4 + 1], out[n * 4 + 2]];
        let local = |b: usize| [out[b * 4], out[b * 4 + 1], out[b * 4 + 2], out[b * 4 + 3]];
        // The engine's own world rotations first: a physical bone under a rigid one still turns as its part.
        let mut theirs = vec![IDENTITY; n];
        for (b, bone) in body.bones.iter().enumerate() {
            theirs[b] = if bone.parent < 0 { local(b) } else { qnorm(qmul(theirs[bone.parent as usize], local(b))) };
        }
        // What is left of a takeover's ease (1 at the takeover, 0 once it is over), on each physical bone's turn.
        let ease = actor.ease.as_ref().map(|e| {
            let k = (e.t / e.span).clamp(0.0, 1.0);
            (e, 1.0 - k * k * (3.0 - 2.0 * k))
        });
        let eased = |rot: Q, body_index: i32| match ease {
            Some((e, w)) if body_index >= 0 => qnorm(qmul(rot, qnlerp(IDENTITY, e.local[body_index as usize], w))),
            _ => rot,
        };
        let mut frames: Vec<Frame> = Vec::with_capacity(n);
        for (b, bone) in body.bones.iter().enumerate() {
            let f = if b == hips as usize {
                let at = ease.map_or(root, |(e, w)| add(root, scale(e.hips, w)));
                (at, eased(qnorm(theirs[b]), bone.physics))
            } else if bone.parent < 0 {
                (bone.pos, qnorm(bone.rot))
            } else {
                let p = frames[bone.parent as usize];
                let rot = if bone.physics >= 0 { eased(qnorm(theirs[b]), bone.physics) } else { qnorm(qmul(p.1, body.local[b])) };
                (add(p.0, qrot(p.1, body.offset[b])), rot)
            };
            frames.push(f);
        }
        frames
    }

    /// The ease that makes the pose handed out now the pose `taken` (the 18 bodies' frames): see `Ease`.
    fn ease_to(body: &Body, actor: &mut Actor, taken: &[Frame]) {
        actor.ease = None;
        let plain = Self::read(body, actor);
        let mut local = [IDENTITY; BODIES];
        for (i, slot) in local.iter_mut().enumerate() {
            let (Some(theirs), Some(ours)) = (plain.get(body.phys[i]), taken.get(i)) else { return };
            *slot = qnorm(qmul(qconj(qnorm(theirs.1)), qnorm(ours.1)));
        }
        let hips = sub(taken[0].0, plain[body.phys[0]].0);
        if finite(&hips) && local.iter().all(finite_q) {
            let turn = local.iter().map(|q| 2.0 * q[3].abs().min(1.0).acos()).fold(0.0f32, f32::max);
            let span = (EASE_LEAST + EASE_TURN * turn + EASE_WAY * length(hips)).clamp(EASE_LEAST, EASE_MOST);
            actor.ease = Some(Ease { local, hips, t: 0.0, span });
        }
    }

    /// The seconds an actor's takeover ease lasts in all and has left (0, 0 with none).
    pub fn ease(&self, id: u32) -> (f32, f32) {
        self.actors.get(&id).and_then(|a| a.ease.as_ref()).map_or((0.0, 0.0), |e| (e.span, (e.span - e.t).max(0.0)))
    }

    /// The world of an actor made again: a floor (x, y, z, half the side) and a patch of ground, either or both.
    /// The boxes it had (`set_boxes`) are the new world's too.
    pub fn set_world(&mut self, id: u32, floor: Option<[f32; 4]>, ground: Option<Ground>) -> Result<i32, String> {
        let Some(actor) = self.actors.get_mut(&id) else { return Err("no such actor".into()) };
        let Some(body) = self.bodies.get(&actor.body) else { return Err("no such body".into()) };
        unsafe {
            let world = nm::nm_world_create();
            nm::nm_world_set_scale(world, body.scale);
            let mut result = Ok(0);
            if let Some(f) = floor {
                // The engine's floor is at most 100 m a side at its own scale.
                let half = f[3].min(99.0 * body.scale);
                result = check(nm::nm_world_add_floor(world, f[0], f[1], f[2], half), "the floor");
            }
            if let (Ok(_), Some(g)) = (&result, ground) {
                result = match mesh(&g) {
                    Ok((verts, tris)) if !tris.is_empty() => check(
                        nm::nm_world_add_mesh(world, verts.as_ptr(), (verts.len() / 3) as i32, tris.as_ptr(), (tris.len() / 3) as i32, std::ptr::null()),
                        "the ground",
                    ),
                    Ok(_) => Ok(0),
                    Err(why) => Err(why),
                };
            }
            if result.is_err() {
                nm::nm_world_destroy(world);
                return result;
            }
            let old = std::mem::replace(&mut actor.world, world);
            nm::nm_world_destroy(old);
            let (boxes, kinds, spins) = &actor.boxes;
            if !kinds.is_empty() {
                let count = kinds.len() as i32;
                check(nm::nm_world_set_boxes(world, boxes.as_ptr(), count), "the boxes")?;
                check(nm::nm_world_set_box_kinds(world, kinds.as_ptr(), count), "the boxes' kinds")?;
                check(nm::nm_world_set_box_spins(world, spins.as_ptr(), count), "the boxes' spins")?;
            }
            Ok(nm::nm_world_triangle_count(world))
        }
    }

    /// The moving boxes of an actor's world, in place of the last set: 13 numbers each (centre, quaternion, half
    /// size, velocity), their kinds (NM_HIT_*) and spins (rad/s, world axes).
    pub fn set_boxes(&mut self, id: u32, boxes: &[f32], kinds: &[i32], spins: &[f32]) -> Result<(), String> {
        let Some(actor) = self.actors.get_mut(&id) else { return Err("no such actor".into()) };
        let count = boxes.len() / 13;
        if boxes.len() % 13 != 0 || !finite(boxes) || !finite(spins) || kinds.len() != count || spins.len() != count * 3 {
            return Err("13 numbers a box, a kind and a spin for each".into());
        }
        unsafe {
            check(nm::nm_world_set_boxes(actor.world, boxes.as_ptr(), count as i32), "the boxes")?;
            if count > 0 {
                check(nm::nm_world_set_box_kinds(actor.world, kinds.as_ptr(), count as i32), "the boxes' kinds")?;
                check(nm::nm_world_set_box_spins(actor.world, spins.as_ptr(), count as i32), "the boxes' spins")?;
            }
        }
        actor.boxes = (boxes.to_vec(), kinds.to_vec(), spins.to_vec());
        Ok(())
    }

    /// `dt` seconds for every actor: whole engine steps, the rest kept for the next call. Returns the steps run.
    pub fn step(&mut self, dt: f32) -> u32 {
        if !(dt > 0.0) || !dt.is_finite() {
            return 0;
        }
        let bodies = &self.bodies;
        let mut due: Vec<(&Body, &mut Actor)> = vec![];
        for actor in self.actors.values_mut() {
            if actor.broken.is_some() {
                continue;
            }
            let Some(body) = bodies.get(&actor.body) else { continue };
            actor.bank = (actor.bank + dt).min(MAX_STEPS as f32 * body.tick());
            if actor.bank >= body.tick() {
                due.push((body, actor));
            }
        }
        // A fault inside the engine (a panic) ends this one body's stepping, not the others' and not the game.
        let run = |(body, actor): &mut (&Body, &mut Actor)| -> u32 {
            match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| Self::advance(body, actor))) {
                Ok(n) => n,
                Err(p) => {
                    let why = p.downcast_ref::<&str>().map(|s| s.to_string()).or_else(|| p.downcast_ref::<String>().cloned()).unwrap_or_default();
                    actor.broken = Some(format!("a fault inside the engine: {why}"));
                    if actor.cur.is_empty() {
                        actor.cur = actor.prev.clone();
                    }
                    0
                }
            }
        };
        // Bodies are apart (a world each): two or more due are stepped side by side.
        match if due.len() > 1 && self.side_by_side { pool() } else { None } {
            Some(pool) => {
                use rayon::prelude::*;
                pool.install(|| due.par_iter_mut().with_max_len(1).map(run).sum())
            }
            None => due.iter_mut().map(run).sum(),
        }
    }

    fn advance(body: &Body, actor: &mut Actor) -> u32 {
        let mut total = 0;
        let tick = body.tick();
        while actor.bank >= tick {
            actor.bank -= tick;
            Self::pull(body, actor, tick);
            Self::rise(body, actor, tick);
            let code = unsafe { nm::nm_agent_step(actor.agent, actor.world, tick) };
            if code < 0 {
                actor.broken = Some(format!("the step: {} ({code})", last_error()));
                break;
            }
            actor.steps += 1;
            total += 1;
            Self::plant(actor, tick);
            if let Some(e) = actor.ease.as_mut() {
                e.t += tick;
                if e.t >= e.span {
                    actor.ease = None;
                }
            }
            let mut next = Self::read(body, actor);
            // Getting up, no joint of the carrier goes lower than its lowest joint lay: the whole skeleton is lifted
            // by what one would (a carrier's bones keep to their joints, the clip's parts need not, and between the
            // pose it lay in and the clip's a knee or a hand can pass under the floor).
            if let Some(g) = actor.getup.as_ref() {
                let lowest = body.phys.iter().filter_map(|&b| next.get(b)).map(|f| f.0[2]).fold(f32::INFINITY, f32::min);
                let under = g.low - JOINT_SLACK - lowest;
                if under > 0.0 && under.is_finite() {
                    for f in next.iter_mut() {
                        f.0[2] += under;
                    }
                }
            }
            if next.iter().any(|f| !finite(&f.0) || !finite(&f.1)) {
                actor.broken = Some("the body left the numbers".into());
                break;
            }
            actor.prev = std::mem::replace(&mut actor.cur, next);
            Self::gather(actor);
        }
        total
    }

    /// A foot that stands does not creep.
    ///
    /// A body the engine keeps on its feet slides: both feet together, 1.2 cm a second at first and 0.3 cm a second
    /// eight seconds on, backward, with every body tried (two carriers and a made-up skeleton with flat feet), on a
    /// plane and on a mesh, and the same with the floor's friction at a half, at one and at three. It is not a slip
    /// the friction could hold: each step moves the feet a fifth of a millimetre, evenly. A ragdoll brought to life
    /// stood 5 cm behind its place after four seconds in the game and went on (the user's report: the body "too
    /// backward of the character"). So while both feet touch the ground and neither moves faster along it than
    /// CREEP_MOST (a step swings a foot at ten times that), what the feet moved together in a step is taken back from
    /// every part: the body's pose and its motion stay as the engine has them, its feet stay where they stood. A
    /// foot that steps, a body that has fallen, one that gets up or is pulled, is left alone.
    fn plant(actor: &mut Actor, tick: f32) {
        if !PLANT.load(std::sync::atomic::Ordering::Relaxed) {
            return;
        }
        let before = actor.feet.take();
        if actor.getup.is_some() || actor.drag.is_some() {
            return;
        }
        unsafe {
            if nm::nm_agent_is_balancing(actor.agent) <= 0 || nm::nm_agent_has_fallen(actor.agent) > 0 {
                return;
            }
            let mut now = [[0.0f32; 3]; 2];
            for (i, &part) in FEET.iter().enumerate() {
                if nm::nm_agent_get_part_contact(actor.agent, part) <= 0 || nm::nm_agent_get_part_transform(actor.agent, part, now[i].as_mut_ptr(), std::ptr::null_mut()) < 0 {
                    return;
                }
            }
            if !finite(&now[0]) || !finite(&now[1]) {
                return;
            }
            let Some(was) = before else {
                actor.feet = Some(now);
                return;
            };
            let moved = [sub(now[0], was[0]), sub(now[1], was[1])];
            let along = |v: V3| (v[0] * v[0] + v[1] * v[1]).sqrt();
            if moved.iter().any(|&m| along(m) > CREEP_MOST * tick) {
                // A step, a skid: the feet are where they are, and stand from here if they stand.
                actor.feet = Some(now);
                return;
            }
            let back = [-(moved[0][0] + moved[1][0]) * 0.5, -(moved[0][1] + moved[1][1]) * 0.5, 0.0];
            if back[0] == 0.0 && back[1] == 0.0 {
                actor.feet = Some(now);
                return;
            }
            let mut flat = [0.0f32; PARTS * 7];
            if nm::nm_agent_get_part_transforms(actor.agent, flat.as_mut_ptr(), PARTS as i32) < PARTS as i32 {
                actor.feet = Some(now);
                return;
            }
            let mut states = [0.0f32; PARTS * 13];
            for k in 0..PARTS {
                let (mut v, mut w) = ([0.0f32; 3], [0.0f32; 3]);
                if nm::nm_agent_get_part_velocity(actor.agent, k as i32, v.as_mut_ptr(), w.as_mut_ptr()) < 0 {
                    actor.feet = Some(now);
                    return;
                }
                let s = &mut states[k * 13..k * 13 + 13];
                s[0] = flat[k * 7] + back[0];
                s[1] = flat[k * 7 + 1] + back[1];
                s[2] = flat[k * 7 + 2];
                s[3..7].copy_from_slice(&flat[k * 7 + 3..k * 7 + 7]);
                s[7..10].copy_from_slice(&v);
                s[10..13].copy_from_slice(&w);
            }
            if !finite(&states) || nm::nm_agent_set_part_states(actor.agent, states.as_ptr(), PARTS as i32) < 0 {
                actor.feet = Some(now);
                return;
            }
            actor.feet = Some([add(now[0], back), add(now[1], back)]);
        }
    }

    /// One step's share of a pull: a spring from the pulled point to its target, damped against the point's own
    /// motion, with a most force. The engine's playroom drags a body with the same spring (its `line_imp`: 1500 N a
    /// metre and at most 1500 N for a body of its own weight, more for a heavier one; the damping the body's
    /// critical one, at most thirty times the part's mass).
    fn pull(body: &Body, actor: &Actor, tick: f32) {
        let Some(d) = actor.drag else { return };
        unsafe {
            let (mut pos, mut rot) = ([0.0f32; 3], [0.0f32; 4]);
            if nm::nm_agent_get_part_transform(actor.agent, d.part, pos.as_mut_ptr(), rot.as_mut_ptr()) < 0 {
                return;
            }
            let (mut v, mut w) = ([0.0f32; 3], [0.0f32; 3]);
            nm::nm_agent_get_part_velocity(actor.agent, d.part, v.as_mut_ptr(), w.as_mut_ptr());
            let arm = qrot(qnorm(rot), d.local);
            let at = add(pos, arm);
            let vel = add(v, cross(w, arm));
            let mass = nm::nm_agent_get_mass(actor.agent).max(1.0);
            let heavy = (mass / PULL_WEIGHT).max(1.0);
            let k = d.stiffness * heavy;
            let damp = (2.0 * (k * mass).sqrt()).min(30.0 * body.part_mass[d.part as usize].max(0.1));
            let mut force = sub(scale(sub(d.target, at), k), scale(vel, damp));
            let (l, most) = (length(force), d.most * heavy);
            if l > most {
                force = scale(force, most / l);
            }
            if finite(&force) && finite(&at) {
                nm::nm_agent_apply_impulse(actor.agent, d.part, at.as_ptr(), scale(force, tick).as_ptr());
            }
        }
    }

    /// The get-up clips of a body, from an agent of it standing on a floor at height 0: where its parts stand, where
    /// their joints are, and their shapes.
    unsafe fn clips_of(body: &Body) -> Result<getup::Clips, String> {
        unsafe {
            let agent = nm::nm_agent_create(body.build, [0.0f32; 3].as_ptr(), 0.0, 0.5);
            if agent.is_null() {
                return Err(format!("the agent: {}", last_error()));
            }
            let mut flat = [0.0f32; PARTS * 7];
            let got = nm::nm_agent_get_part_transforms(agent, flat.as_mut_ptr(), PARTS as i32);
            let stand: Vec<Frame> = flat.chunks(7).map(|c| ([c[0], c[1], c[2]], qnorm([c[3], c[4], c[5], c[6]]))).collect();
            let (mut pivots, mut parents, mut shape) = (vec![], vec![], vec![]);
            for k in 0..PARTS {
                let (mut mass, mut radius, mut half, mut parent) = (0.0f32, 0.0f32, 0.0f32, -1i32);
                nm::nm_build_part_info(body.build, k as i32, &mut mass, &mut radius, &mut half, &mut parent);
                let (mut m, mut inertia, mut sides) = (0.0f32, [0.0f32; 3], [0.0f32; 3]);
                let kind = nm::nm_agent_get_part_body(agent, k as i32, &mut m, inertia.as_mut_ptr(), sides.as_mut_ptr());
                let mut pivot = stand[k].0;
                if parent >= 0 {
                    nm::nm_agent_get_joint(agent, k as i32, std::ptr::null_mut(), pivot.as_mut_ptr(), std::ptr::null_mut(), std::ptr::null_mut(), std::ptr::null_mut());
                }
                parents.push(parent);
                pivots.push(pivot);
                // A build's sizes are the engine's own body's: at the host's size like everything else here.
                shape.push((radius * body.scale, half * body.scale, (kind == 2).then_some(scale(sides, body.scale))));
            }
            nm::nm_agent_destroy(agent);
            if got < 0 || stand.iter().any(|f| !finite(&f.0)) || pivots.iter().any(|p| !finite(p)) {
                return Err(format!("the standing body: {}", last_error()));
            }
            getup::Clips::new(&stand, &pivots, &parents, &shape)
        }
    }

    /// Starts an actor's get-up: the engine's playroom's clip for how it lies (getup.rs), every part held on it
    /// from the next step on. `lying`: the 18 bodies' frames as the game has them now (the body lay as the game's
    /// own ragdoll: a fresh agent's first steps pull a lying pose into the engine's joints, 9 cm in the offline
    /// trials, and the get-up is to begin where the body is seen); none: as the agent has it. Returns the clip's
    /// seconds and which it is (0 from its front, 1 from its back). What the agent was doing ends; its muscles do
    /// nothing meanwhile, and a hit does not move it: stop the get-up first (`get_up_stop`), or let a fresh agent
    /// take over once it is over (`renew`).
    pub fn get_up(&mut self, id: u32, lying: Option<&[Frame]>) -> Result<(f32, usize), String> {
        let Some(actor) = self.actors.get_mut(&id) else { return Err("no such actor".into()) };
        let Some(body) = self.bodies.get(&actor.body) else { return Err("no such body".into()) };
        let clips = match body.clips.get_or_init(|| unsafe { Self::clips_of(body) }) {
            Ok(c) => c,
            Err(why) => return Err(format!("no get-up for this body: {why}")),
        };
        // Where the body is seen now: as given, or as the agent's pose was last handed out.
        let seen: Vec<Frame> = match lying {
            Some(bodies) => {
                if bodies.len() != BODIES || bodies.iter().any(|f| !finite(&f.0) || !finite(&f.1)) {
                    return Err("18 frames that are numbers".into());
                }
                let to = Self::flat(&Self::fill(body, bodies));
                check(unsafe { nm::rig::nm_rig_take(actor.rig, actor.agent, to.as_ptr(), std::ptr::null(), 0.0) }, "the pose it lies in")?;
                bodies.to_vec()
            }
            None => body.phys.iter().filter_map(|&b| actor.cur.get(b).copied()).collect(),
        };
        let mut flat = [0.0f32; PARTS * 7];
        check(unsafe { nm::nm_agent_get_part_transforms(actor.agent, flat.as_mut_ptr(), PARTS as i32) }, "the parts")?;
        let lay: Vec<Frame> = flat.chunks(7).map(|c| ([c[0], c[1], c[2]], qnorm([c[3], c[4], c[5], c[6]]))).collect();
        if lay.iter().any(|f| !finite(&f.0) || !finite(&f.1)) {
            return Err("the body left the numbers".into());
        }
        let rise = clips.start(&lay);
        let mask = text("fb")?;
        unsafe {
            nm::nm_agent_task_stop(actor.agent);
            nm::nm_agent_unleash(actor.agent, -1);
            check(nm::nm_agent_keyframe(actor.agent, mask.as_ptr(), 1), "the hold on the clip")?;
            // Held on a pose, the engine's parts still give to its joints (a carrier's bent spine has its joints
            // elsewhere than the engine's body: 8 cm at a hand in the offline trial, most of it in the first step and
            // the rest over the next few). A few steps on the pose it lies in let them, here, so that the ease below
            // starts the picture exactly where the body was seen and nothing is left to give once the clip runs.
            nm::nm_agent_set_incoming_transforms(actor.agent, flat.as_ptr(), PARTS as i32);
            for _ in 0..SETTLE_STEPS {
                nm::nm_agent_step(actor.agent, actor.world, body.tick());
            }
        }
        actor.drag = None;
        let out = (rise.seconds, rise.clip);
        // How low the carrier's lowest joint lies now.
        let low = seen.iter().map(|f| f.0[2]).fold(f32::INFINITY, f32::min);
        if seen.len() == BODIES {
            Self::ease_to(body, actor, &seen);
        }
        actor.cur = Self::read(body, actor);
        actor.prev = actor.cur.clone();
        actor.getup = Some(Getup { rise, t: 0.0, over: false, low });
        Ok(out)
    }

    /// Ends an actor's get-up where it is: its parts are its physics' again. True when one was under way or over.
    pub fn get_up_stop(&mut self, id: u32) -> bool {
        let Some(actor) = self.actors.get_mut(&id) else { return false };
        if actor.getup.take().is_none() {
            return false;
        }
        if let Ok(mask) = text("fb") {
            unsafe {
                nm::nm_agent_keyframe(actor.agent, mask.as_ptr(), 0);
                nm::nm_agent_set_incoming_transforms(actor.agent, std::ptr::null(), 0);
            }
        }
        true
    }

    /// One step's share of a get-up: where the clip has every part now, as the pose the engine holds them on. Over,
    /// the last pose stays.
    fn rise(body: &Body, actor: &mut Actor, tick: f32) {
        let Some(g) = actor.getup.as_mut() else { return };
        if g.over {
            return;
        }
        g.t += tick;
        let frames = body.clips.get().and_then(|c| c.as_ref().ok()).and_then(|c| c.frames(&mut g.rise, g.t));
        match frames {
            Some(frames) if frames.len() == PARTS && frames.iter().all(|f| finite(&f.0) && finite(&f.1)) => {
                let flat = Self::flat(&frames);
                unsafe { nm::nm_agent_set_incoming_transforms(actor.agent, flat.as_ptr(), PARTS as i32) };
            }
            _ => g.over = true,
        }
    }

    /// Pulls one part of an actor toward `target` (world, metres) from now on, each step: `at` the point pulled
    /// (world; none: the part's middle, or the point of the pull that is on already), `part` the part (none: the one
    /// nearest `at`, or the one already pulled). Returns the part.
    pub fn drag(&mut self, id: u32, target: V3, part: Option<i32>, at: Option<V3>, stiffness: f32, most: f32) -> Result<i32, String> {
        let Some(actor) = self.actors.get_mut(&id) else { return Err("no such actor".into()) };
        if !finite(&target) || at.is_some_and(|a| !finite(&a)) || !(stiffness > 0.0) || !(most > 0.0) {
            return Err("a pull needs a target, a stiffness and a most force".into());
        }
        if let (Some(d), None, None) = (actor.drag.as_mut(), part, at) {
            d.target = target;
            d.stiffness = stiffness;
            d.most = most;
            return Ok(d.part);
        }
        let part = match (part, at, actor.drag) {
            (Some(p), _, _) => p,
            (None, Some(a), _) => check(unsafe { nm::nm_agent_nearest_part(actor.agent, a.as_ptr()) }, "the part")?,
            (None, None, Some(d)) => d.part,
            (None, None, None) => return Err("a pull needs a part or a point".into()),
        };
        if !(0..PARTS as i32).contains(&part) {
            return Err("no such part".into());
        }
        let (mut pos, mut rot) = ([0.0f32; 3], [0.0f32; 4]);
        check(unsafe { nm::nm_agent_get_part_transform(actor.agent, part, pos.as_mut_ptr(), rot.as_mut_ptr()) }, "the part's place")?;
        let local = at.map_or([0.0; 3], |a| qrot(qconj(qnorm(rot)), sub(a, pos)));
        actor.drag = Some(Drag { part, local, target, stiffness, most });
        Ok(part)
    }

    pub fn undrag(&mut self, id: u32) -> bool {
        self.actors.get_mut(&id).is_some_and(|a| a.drag.take().is_some())
    }

    /// The mass (kg) of each of a body's 18 colliders: the engine's parts that ride with it.
    pub fn masses(&self, body_id: u32) -> Option<[f32; BODIES]> {
        self.bodies.get(&body_id).map(|b| b.body_mass)
    }

    /// Where each collider's centre of mass is in its own frame (metres), for `drive`.
    pub fn set_centres(&mut self, id: u32, centres: [V3; BODIES]) -> Result<(), String> {
        let Some(actor) = self.actors.get_mut(&id) else { return Err("no such actor".into()) };
        if centres.iter().any(|c| !finite(c)) {
            return Err("a centre that is not a number".into());
        }
        actor.centres = centres;
        Ok(())
    }

    /// What the game's physics did to the body's colliders in its last step, handed on to the engine's body.
    ///
    /// A carrier's 18 bodies have colliders of their own shape in the game's physics, driven each tick to where the
    /// engine has the body (`drive`). What a prop, a player or another body does to a collider shows as the
    /// difference between how it moves now and how it was told to move: that change of velocity, on every engine
    /// part that rides with the body, each by its own mass, is the impulse the engine's body gets (and a change of
    /// spin as a turning impulse about each part's middle). So what the game's physics takes from a prop, the
    /// character gets, and the other way round. Changes under the gates (m/s, rad/s) are left out, and so is a
    /// collider that is nowhere near where it was sent (`LOST`). Returns the impulses' sum (N s) and the body that
    /// got the most (-1 none).
    pub fn feel(&mut self, id: u32, seen: Vec<Seen>, gate_v: f32, gate_w: f32) -> Result<(f32, i32), String> {
        let Some(actor) = self.actors.get_mut(&id) else { return Err("no such actor".into()) };
        let Some(body) = self.bodies.get(&actor.body) else { return Err("no such body".into()) };
        if seen.len() != BODIES || seen.iter().any(|s| !finite(&s.pos) || !finite(&s.rot) || !finite(&s.vel) || !finite(&s.spin)) {
            return Err("18 colliders that are numbers".into());
        }
        let (mut total, mut most, mut which) = (0.0f32, 0.0f32, -1i32);
        for i in 0..BODIES {
            let Some((v, w, to)) = actor.sent[i] else { continue };
            if !(length(sub(seen[i].pos, to)) <= LOST) {
                actor.sent[i] = None;
                continue;
            }
            let (dv, dw) = (sub(seen[i].vel, v), sub(seen[i].spin, w));
            let (push, turn) = (length(dv) >= gate_v, length(dw) >= gate_w);
            if !push && !turn {
                continue;
            }
            for k in (0..PARTS).filter(|&k| body.part_body[k] == i) {
                let (mut pos, mut rot) = ([0.0f32; 3], [0.0f32; 4]);
                if unsafe { nm::nm_agent_get_part_transform(actor.agent, k as i32, pos.as_mut_ptr(), rot.as_mut_ptr()) } < 0 {
                    continue;
                }
                if push {
                    let j = scale(dv, body.part_mass[k]);
                    unsafe { nm::nm_agent_apply_impulse(actor.agent, k as i32, pos.as_ptr(), j.as_ptr()) };
                    total += length(j);
                }
                if turn {
                    // The turning impulse I dw in the part's own axes, as two opposite pushes across its middle.
                    let rot = qnorm(rot);
                    let local = qrot(qconj(rot), dw);
                    let inertia = body.part_inertia[k];
                    let l = qrot(rot, [local[0] * inertia[0], local[1] * inertia[1], local[2] * inertia[2]]);
                    let size = length(l);
                    if size > 1e-6 && size.is_finite() {
                        let axis = scale(l, 1.0 / size);
                        let other = if axis[0].abs() < 0.7 { [1.0, 0.0, 0.0] } else { [0.0, 1.0, 0.0] };
                        let a = cross(axis, other);
                        let a = scale(a, 1.0 / length(a));
                        let f = scale(cross(axis, a), size / (2.0 * COUPLE_ARM));
                        unsafe {
                            nm::nm_agent_apply_impulse(actor.agent, k as i32, add(pos, scale(a, COUPLE_ARM)).as_ptr(), f.as_ptr());
                            nm::nm_agent_apply_impulse(actor.agent, k as i32, sub(pos, scale(a, COUPLE_ARM)).as_ptr(), scale(f, -1.0).as_ptr());
                        }
                    }
                }
            }
            let felt = length(dv) * body.body_mass[i];
            if felt > most {
                most = felt;
                which = i as i32;
            }
        }
        actor.seen = seen;
        Ok((total, which))
    }

    /// What each collider is to do in the game's next step of `dt` seconds to be where the body is: the velocity of
    /// its centre of mass (m/s), its spin in its own axes (rad/s), and 1 when it is to be put there instead (it is
    /// more than `far` metres off, or was never seen: `feel` first). `target`: the 18 bodies' frames to go to (a
    /// pose the caller blends), or none for the actor's own pose now. Speeds are cut at `most` m/s. What is sent is
    /// kept for the next `feel`.
    pub fn drive(&mut self, id: u32, dt: f32, target: Option<&[Frame]>, most: f32, far: f32) -> Result<[[f32; 7]; BODIES], String> {
        if !(dt > 0.0) || !(most > 0.0) || !(far > 0.0) {
            return Err("a time, a most speed and a reach over 0".into());
        }
        if target.is_some_and(|t| t.len() != BODIES || t.iter().any(|f| !finite(&f.0) || !finite(&f.1))) {
            return Err("18 frames that are numbers".into());
        }
        let own = if target.is_none() { self.pose(id) } else { None };
        let Some(actor) = self.actors.get_mut(&id) else { return Err("no such actor".into()) };
        let pose: &[Frame] = match (target, own.as_ref()) {
            (Some(t), _) => t,
            (None, Some(p)) => p,
            (None, None) => return Err("the actor has no pose".into()),
        };
        // The fastest turn sent: a body told to turn further in one step is on its way to a pose that is not a motion.
        let most_spin = 60.0f32;
        let mut out = [[0.0f32; 7]; BODIES];
        for i in 0..BODIES {
            let (to, turn) = (pose[i].0, qnorm(pose[i].1));
            let Some(s) = actor.seen.get(i).copied() else {
                out[i][6] = 1.0;
                actor.sent[i] = None;
                continue;
            };
            if !(length(sub(to, s.pos)) <= far) {
                out[i][6] = 1.0;
                actor.sent[i] = None;
                continue;
            }
            let rot = qnorm(s.rot);
            let c = actor.centres[i];
            let mut v = scale(sub(add(to, qrot(turn, c)), add(s.pos, qrot(rot, c))), 1.0 / dt);
            let l = length(v);
            if l > most {
                v = scale(v, most / l);
            }
            let mut w = spin(rot, turn, dt);
            let l = length(w);
            if l > most_spin {
                w = scale(w, most_spin / l);
            }
            let local = qrot(qconj(rot), w);
            out[i] = [v[0], v[1], v[2], local[0], local[1], local[2], 0.0];
            actor.sent[i] = Some((v, w, to));
        }
        Ok(out)
    }

    /// A shot that passed the actor by, from `from` along `dir`: within a metre and a half of its head or its chest
    /// it flinches from where the shot passed and looks there (one that has fallen only curls up, with that reaction
    /// on). Returns whether it was near enough.
    pub fn near_miss(&mut self, id: u32, from: V3, dir: V3) -> Result<bool, String> {
        let a = self.actor(id)?;
        if !finite(&from) || !finite(&dir) || !(length(dir) > 1e-6) {
            return Err("a shot needs a direction".into());
        }
        check(unsafe { nm::nm_agent_near_miss(a.agent, a.world, from.as_ptr(), dir.as_ptr()) }, "the near miss").map(|n| n > 0)
    }

    /// The engine's staged fall: the actor loses its footing the way `heading` picks: 0 to 1 of a turn in the world's
    /// own axes, whichever way the actor faces (0 is -y, a quarter +x, a half +y, three quarters -x; negative: any
    /// way). Returns whether it began (the engine finds no fall where it has no room for one).
    pub fn fall_down(&mut self, id: u32, heading: f32) -> Result<bool, String> {
        let a = self.actor(id)?;
        if !heading.is_finite() {
            return Err("a heading that is not a number".into());
        }
        check(unsafe { nm::nm_agent_task_fall_down(a.agent, a.world, heading) }, "the fall").map(|n| n > 0)
    }

    /// Who the actor is up against: the attacker's hips, spine, chest and head, or no one. It looks at the head while
    /// it keeps its balance or reacts to a shot; `armed`, it points the gun in its hand at the attacker after a
    /// moment, and `gun_ready` says when it would fire. A fresh agent (`renew`) has forgotten it.
    pub fn set_attacker(&mut self, id: u32, bones: Option<[V3; 4]>, armed: bool) -> Result<(), String> {
        let a = self.actor(id)?;
        let Some(bones) = bones else {
            return check(unsafe { nm::nm_agent_set_attacker(a.agent, std::ptr::null(), 0) }, "the attacker").map(|_| ());
        };
        if !bones.iter().all(|b| finite(b)) {
            return Err("an attacker that is not a number".into());
        }
        let flat: Vec<f32> = bones.iter().flatten().copied().collect();
        check(unsafe { nm::nm_agent_set_attacker(a.agent, flat.as_ptr(), armed as i32) }, "the attacker").map(|_| ())
    }

    /// Whether the gun the actor points would fire now: true once for each shot the engine times.
    pub fn gun_ready(&mut self, id: u32) -> Result<bool, String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_gun_ready(a.agent) }, "the gun").map(|n| n > 0)
    }

    /// Shot at again within `gap` seconds of a shot that passed it by (`near_miss`), the actor dives out of the
    /// bullet's line; 0: never (the engine's default). A fresh agent (`renew`) has forgotten it.
    pub fn set_dive(&mut self, id: u32, gap: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        if !(gap >= 0.0 && gap.is_finite()) {
            return Err("a gap that is not a number".into());
        }
        check(unsafe { nm::nm_agent_set_dive(a.agent, gap) }, "the dive").map(|_| ())
    }

    /// Something thrown or dropped at the actor from `at` moving at `vel`: it looks, or flinches from it.
    pub fn thrown_at(&mut self, id: u32, at: V3, vel: V3, look: bool, avoid: bool) -> Result<(), String> {
        let a = self.actor(id)?;
        if !finite(&at) || !finite(&vel) {
            return Err("a throw that is not a number".into());
        }
        check(unsafe { nm::nm_agent_thrown_at(a.agent, a.world, at.as_ptr(), vel.as_ptr(), look as i32, avoid as i32) }, "the throw").map(|_| ())
    }

    fn gather(actor: &mut Actor) {
        let count = unsafe { nm::nm_agent_feedback_count(actor.agent) };
        for i in 0..count.clamp(0, 16) {
            let mut buf = [0u8; 64];
            let got = unsafe { nm::nm_agent_feedback_get(actor.agent, i, buf.as_mut_ptr() as *mut c_char, buf.len() as i32, std::ptr::null_mut(), std::ptr::null_mut()) };
            if got < 0 {
                continue;
            }
            let end = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
            let name = String::from_utf8_lossy(&buf[..end]).into_owned();
            if actor.events.len() < 32 && !actor.events.contains(&name) {
                actor.events.push(name);
            }
        }
    }

    /// The engine's behaviour events since the last call, by name.
    pub fn events(&mut self, id: u32) -> Vec<String> {
        self.actors.get_mut(&id).map(|a| std::mem::take(&mut a.events)).unwrap_or_default()
    }

    /// Why an actor stopped stepping, if it did.
    pub fn broken(&self, id: u32) -> Option<String> {
        self.actors.get(&id).and_then(|a| a.broken.clone())
    }

    /// The 18 physical bodies' frames now, between the last two steps by the time kept.
    pub fn pose(&self, id: u32) -> Option<[Frame; BODIES]> {
        let actor = self.actors.get(&id)?;
        let body = self.bodies.get(&actor.body)?;
        let t = (actor.bank / body.tick()).clamp(0.0, 1.0);
        let mut out = [([0.0f32; 3], IDENTITY); BODIES];
        for (i, slot) in out.iter_mut().enumerate() {
            let b = body.phys[i];
            let (p, c) = (actor.prev.get(b)?, actor.cur.get(b)?);
            *slot = (lerp(p.0, c.0, t), qnlerp(p.1, c.1, t));
        }
        Some(out)
    }

    /// How the 18 bodies move between the last two steps: velocity (m/s) and spin (rad/s, world axes).
    pub fn motion(&self, id: u32) -> Option<[(V3, V3); BODIES]> {
        let actor = self.actors.get(&id)?;
        let body = self.bodies.get(&actor.body)?;
        let mut out = [([0.0f32; 3], [0.0f32; 3]); BODIES];
        for (i, slot) in out.iter_mut().enumerate() {
            let b = body.phys[i];
            let (p, c) = (actor.prev.get(b)?, actor.cur.get(b)?);
            *slot = (scale(sub(c.0, p.0), 1.0 / body.tick()), spin(p.1, c.1, body.tick()));
        }
        Some(out)
    }

    /// The actor's state as numbers (see lib.rs for the slots).
    pub fn state(&self, id: u32, get_up_after: f32) -> Option<[f32; STATE]> {
        let actor = self.actors.get(&id)?;
        let a = actor.agent;
        let mut s = [0.0f32; STATE];
        unsafe {
            s[0] = nm::nm_agent_is_balancing(a) as f32;
            s[1] = nm::nm_agent_has_fallen(a) as f32;
            s[2] = nm::nm_agent_is_settled(a) as f32;
            s[3] = nm::nm_agent_is_relaxing(a) as f32;
            s[4] = nm::nm_agent_is_catching_fall(a) as f32;
            s[5] = nm::nm_agent_is_rolled_up(a) as f32;
            s[6] = nm::nm_agent_is_awake(a) as f32;
            s[7] = nm::nm_agent_is_dead(a) as f32;
            s[8] = nm::nm_agent_task_running(a) as f32;
            let (mut head, mut up) = ([0.0f32; 3], 0i32);
            s[9] = nm::nm_agent_get_lying(a, head.as_mut_ptr(), &mut up);
            s[10] = up as f32;
            s[11..14].copy_from_slice(&head);
            let (mut com, mut vel) = ([0.0f32; 3], [0.0f32; 3]);
            nm::nm_agent_get_com(a, com.as_mut_ptr(), vel.as_mut_ptr());
            s[14..17].copy_from_slice(&com);
            s[17..20].copy_from_slice(&vel);
            s[20] = nm::nm_agent_get_mass(a);
            s[21] = nm::nm_agent_get_kinetic_energy(a);
            s[22] = nm::nm_agent_is_burning(a) as f32;
            s[23] = nm::nm_agent_in_water(a) as f32;
            let mut stance = [0.0f32; 3];
            s[24] = nm::nm_agent_get_stance(a, stance.as_mut_ptr()) as f32;
            s[25..28].copy_from_slice(&stance);
            s[28] = nm::nm_agent_is_resting(a, actor.world).max(0) as f32;
            s[29] = nm::nm_agent_is_tased(a) as f32;
            s[30] = nm::nm_agent_jumping(a) as f32;
            s[31] = actor.broken.is_some() as i32 as f32;
            s[32] = actor.steps as f32;
            s[33] = nm::nm_agent_should_get_up(a, get_up_after) as f32;
            s[34] = match &actor.getup {
                None => 0.0,
                Some(g) if g.over => 2.0,
                Some(_) => 1.0,
            };
        }
        Some(s)
    }

    fn actor(&self, id: u32) -> Result<&Actor, String> {
        self.actors.get(&id).ok_or_else(|| "no such actor".to_string())
    }

    /// A message as the engine's console takes it: "bodyBalance start=true".
    pub fn send(&mut self, id: u32, line: &str) -> Result<i32, String> {
        let a = self.actor(id)?;
        let line = text(line)?;
        check(unsafe { nm::nm_msg_send_text(a.agent, a.world, line.as_ptr()) }, "the message")
    }

    /// A bullet from `from` along `dir`: its push (N s) and the engine's shot reaction for a character with
    /// `health` left (100 to 200 staggers, under 100 goes down, under 50 is a kill). Returns the part hit.
    pub fn shot(&mut self, id: u32, from: V3, dir: V3, health: f32, push: f32, set: &str, force: f32) -> Result<i32, String> {
        let a = self.actor(id)?;
        let set = text(set)?;
        let l = length(dir);
        if !(l > 1e-6) || !finite(&from) || !health.is_finite() {
            return Err("a shot needs a direction".into());
        }
        let dir = scale(dir, 1.0 / l);
        unsafe {
            let mut point = [0.0f32; 3];
            let part = check(nm::nm_agent_aim_hit(a.agent, from.as_ptr(), dir.as_ptr(), point.as_mut_ptr()), "the aim")?;
            if push > 0.0 {
                check(nm::nm_agent_apply_push(a.agent, point.as_ptr(), scale(dir, push).as_ptr()), "the push")?;
            }
            let force = if force > 0.0 { force } else { 400.0 };
            check(nm::nm_agent_task_shot_force(a.agent, a.world, set.as_ptr(), part, point.as_ptr(), dir.as_ptr(), health, force), "the shot")?;
            Ok(part)
        }
    }

    /// An impulse (N s) at a point, on the part nearest it.
    pub fn push(&mut self, id: u32, at: V3, impulse: V3) -> Result<(), String> {
        let a = self.actor(id)?;
        if !finite(&at) || !finite(&impulse) {
            return Err("a push that is not a number".into());
        }
        check(unsafe { nm::nm_agent_apply_push(a.agent, at.as_ptr(), impulse.as_ptr()) }, "the push").map(|_| ())
    }

    pub fn add_velocity(&mut self, id: u32, dv: V3) -> Result<(), String> {
        let a = self.actor(id)?;
        if !finite(&dv) {
            return Err("a velocity that is not a number".into());
        }
        check(unsafe { nm::nm_agent_add_velocity(a.agent, dv.as_ptr()) }, "the velocity").map(|_| ())
    }

    pub fn explosion(&mut self, id: u32, at: V3, radius: f32, speed: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_task_explosion(a.agent, a.world, at.as_ptr(), radius, speed) }, "the explosion").map(|_| ())
    }

    pub fn melee(&mut self, id: u32, at: V3, impulse: V3, head: V3, passive: bool) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_task_melee_hit(a.agent, a.world, at.as_ptr(), impulse.as_ptr(), head.as_ptr(), passive as i32) }, "the blow").map(|_| ())
    }

    pub fn flinch(&mut self, id: u32, from: V3) -> Result<(), String> {
        let a = self.actor(id)?;
        let set = text("*")?;
        check(unsafe { nm::nm_agent_task_flinch(a.agent, a.world, set.as_ptr(), from.as_ptr()) }, "the flinch").map(|_| ())
    }

    pub fn fire(&mut self, id: u32, burning: bool, health: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        unsafe {
            if nm::nm_agent_set_on_fire(a.agent, burning as i32, health) >= 0 {
                return Ok(());
            }
            if !burning {
                return Ok(());
            }
            check(nm::nm_agent_task_on_fire(a.agent, a.world, health), "the fire").map(|_| ())
        }
    }

    pub fn tase(&mut self, id: u32, seconds: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_tase(a.agent, a.world, seconds) }, "the shock").map(|_| ())
    }

    pub fn balance(&mut self, id: u32, look: Option<V3>) -> Result<(), String> {
        let a = self.actor(id)?;
        let set = text("*")?;
        let look_ptr = look.as_ref().map_or(std::ptr::null(), |l| l.as_ptr());
        check(unsafe { nm::nm_agent_task_balance(a.agent, a.world, set.as_ptr(), look_ptr) }, "the balance").map(|_| ())
    }

    pub fn catch_fall(&mut self, id: u32) -> Result<(), String> {
        let a = self.actor(id)?;
        let set = text("*")?;
        check(unsafe { nm::nm_agent_task_catch_fall(a.agent, set.as_ptr()) }, "the fall").map(|_| ())
    }

    pub fn high_fall(&mut self, id: u32) -> Result<(), String> {
        let a = self.actor(id)?;
        let set = text("*")?;
        check(unsafe { nm::nm_agent_task_high_fall(a.agent, a.world, set.as_ptr(), 0) }, "the long fall").map(|_| ())
    }

    /// Limp: a kill, or put down.
    pub fn relax(&mut self, id: u32, stiffness: f32, damping: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_task_relax(a.agent, stiffness, damping) }, "going limp").map(|_| ())
    }

    pub fn set_dead(&mut self, id: u32, dead: bool) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_set_dead(a.agent, dead as i32) }, "the death").map(|_| ())
    }

    pub fn stop_task(&mut self, id: u32) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_task_stop(a.agent) }, "the stop").map(|_| ())
    }

    pub fn set_strength(&mut self, id: u32, k: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_set_strength(a.agent, k.clamp(0.1, 10.0)) }, "the strength").map(|_| ())
    }

    pub fn set_reactions(&mut self, id: u32, bits: i32) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_set_reactions(a.agent, bits) }, "the reactions").map(|_| ())
    }

    pub fn set_override(&mut self, id: u32, behaviour: &str, param: &str, value: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        let (behaviour, param) = (text(behaviour)?, text(param)?);
        check(unsafe { nm::nm_agent_set_override(a.agent, behaviour.as_ptr(), param.as_ptr(), value) }, "the setting").map(|_| ())
    }

    /// Keeps the joints of `mask` at least this stiff, damped and gravity-opposing; stiffness 0 drops it.
    pub fn hold(&mut self, id: u32, mask: &str, stiffness: f32, damping: f32, gravity: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        let mask = text(mask)?;
        check(unsafe { nm::nm_agent_hold(a.agent, mask.as_ptr(), stiffness, damping, gravity) }, "the hold").map(|_| ())
    }

    /// Aims the joints of `mask` at the incoming pose; weight 0 drops it.
    pub fn follow(&mut self, id: u32, mask: &str, weight: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        let mask = text(mask)?;
        check(unsafe { nm::nm_agent_follow(a.agent, mask.as_ptr(), weight) }, "the follow").map(|_| ())
    }

    /// The pose an animation has the carrier's 18 bodies in (world, metres), or none.
    pub fn incoming(&mut self, id: u32, bodies: Option<&[Frame]>) -> Result<(), String> {
        let a = self.actor(id)?;
        let Some(body) = self.bodies.get(&a.body) else { return Err("no such body".into()) };
        match bodies {
            Some(b) if b.len() == BODIES && b.iter().all(|f| finite(&f.0) && finite(&f.1)) => {
                let frames = Self::flat(&Self::fill(body, b));
                check(unsafe { nm::rig::nm_rig_incoming(a.rig, a.agent, frames.as_ptr()) }, "the pose").map(|_| ())
            }
            Some(_) => Err("18 frames".into()),
            None => check(unsafe { nm::rig::nm_rig_incoming(a.rig, a.agent, std::ptr::null()) }, "the pose").map(|_| ()),
        }
    }

    /// The engine's get-up with its own muscles toward the incoming pose; `help` the share of its weight a spring
    /// may carry (negative: the engine's own).
    pub fn muscle_rise(&mut self, id: u32, on: bool, help: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_muscle_rise(a.agent, a.world, on as i32, help) }, "the get-up").map(|_| ())
    }

    /// A point on `part` kept within `length` metres of `anchor`.
    pub fn leash(&mut self, id: u32, part: i32, at: Option<V3>, anchor: Option<V3>, len: f32) -> Result<(), String> {
        let a = self.actor(id)?;
        let at_ptr = at.as_ref().map_or(std::ptr::null(), |v| v.as_ptr());
        let anchor_ptr = anchor.as_ref().map_or(std::ptr::null(), |v| v.as_ptr());
        check(unsafe { nm::nm_agent_leash(a.agent, part, at_ptr, anchor_ptr, len) }, "the leash").map(|_| ())
    }

    pub fn unleash(&mut self, id: u32, part: i32) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_unleash(a.agent, part) }, "the leash").map(|_| ())
    }

    pub fn nearest_part(&self, id: u32, at: V3) -> Result<i32, String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_nearest_part(a.agent, at.as_ptr()) }, "the part")
    }

    /// Water whose surface is at height `level`, or none.
    pub fn set_water(&mut self, id: u32, level: Option<f32>) -> Result<(), String> {
        let a = self.actor(id)?;
        check(unsafe { nm::nm_agent_set_water(a.agent, a.world, level.unwrap_or(f32::NAN)) }, "the water").map(|_| ())
    }

    /// Why a character only falls limp, one line a problem.
    pub fn diagnose(&self, id: u32) -> Result<String, String> {
        let a = self.actor(id)?;
        let mut buf = vec![0u8; 1024];
        unsafe { nm::nm_agent_check(a.agent, buf.as_mut_ptr() as *mut c_char, buf.len() as i32) };
        let end = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
        Ok(String::from_utf8_lossy(&buf[..end]).into_owned())
    }

    /// Standing feet kept from creeping (`plant`), or left as the engine has them: for every actor.
    pub fn set_plant(on: bool) {
        PLANT.store(on, std::sync::atomic::Ordering::Relaxed);
    }

    /// The engine's switches for every actor.
    pub fn set_switches(step_limit: bool, headshot_kills: bool, fire_reaction: bool) {
        nm::nm_set_step_limit(step_limit as i32);
        nm::nm_set_headshot_kills(headshot_kills as i32);
        nm::nm_set_fire_reaction(fire_reaction as i32);
    }
}

impl Drop for Engine {
    fn drop(&mut self) {
        let ids: Vec<u32> = self.actors.keys().copied().collect();
        for id in ids {
            self.destroy(id);
        }
        for (_, b) in self.bodies.drain() {
            unsafe { nm::nm_build_destroy(b.build) };
        }
        unsafe { nm::nm_build_destroy(self.base) };
    }
}

/// A patch of ground as triangles: two a cell, the diagonal across the smaller height difference so a step's edge
/// stays an edge.
pub fn mesh(g: &Ground) -> Result<(Vec<f32>, Vec<u32>), String> {
    if g.nx < 2 || g.ny < 2 || g.nx > 256 || g.ny > 256 || g.heights.len() != g.nx * g.ny || !(g.cell > 0.0) {
        return Err("a grid of 2 to 256 heights a side".into());
    }
    if !finite(g.heights) || !g.x0.is_finite() || !g.y0.is_finite() {
        return Err("a height that is not a number".into());
    }
    let mut verts = Vec::with_capacity(g.nx * g.ny * 3);
    for y in 0..g.ny {
        for x in 0..g.nx {
            verts.extend_from_slice(&[g.x0 + x as f32 * g.cell, g.y0 + y as f32 * g.cell, g.heights[x + y * g.nx]]);
        }
    }
    let at = |x: usize, y: usize| (x + y * g.nx) as u32;
    let h = |x: usize, y: usize| g.heights[x + y * g.nx];
    let mut tris = Vec::with_capacity((g.nx - 1) * (g.ny - 1) * 6);
    for y in 0..g.ny - 1 {
        for x in 0..g.nx - 1 {
            let (a, b, c, d) = (at(x, y), at(x + 1, y), at(x + 1, y + 1), at(x, y + 1));
            // Counter-clockwise seen from above: the faces look up.
            if (h(x, y) - h(x + 1, y + 1)).abs() <= (h(x + 1, y) - h(x, y + 1)).abs() {
                tris.extend_from_slice(&[a, b, c, a, c, d]);
            } else {
                tris.extend_from_slice(&[a, b, d, b, c, d]);
            }
        }
    }
    Ok((verts, tris))
}
