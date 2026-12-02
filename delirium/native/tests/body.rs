//! The bridge against the real engine, with no game: a made-up carrier skeleton stands, takes a shot and falls, and
//! the pose handed back is the pose taken over.
//!
//! One test function: the engine keeps one random stream and one number table for the whole process, so the checks
//! run in a fixed order instead of on the test harness's threads.

use nldelirium::bridge::{BODIES, BodyOptions, Bone, Engine, Frame, Ground, STEP};
use nldelirium::math::*;

/// A ValveBiped-shaped skeleton of a person 1.6 m tall, facing +X, left at +Y, arms a little out (metres).
/// (name, parent, place, physical body, rig part, fit joint)
const SKELETON: &[(&str, i32, [f32; 3], i32, i32, i32)] = &[
    ("Pelvis", -1, [0.0, 0.0, 0.93], 0, 0, 0),
    ("Spine", 0, [0.0, 0.0, 0.935], -1, 7, -1),
    ("Spine1", 1, [0.0, 0.0, 0.94], 1, 8, -1),
    ("Spine2", 2, [0.0, 0.0, 1.02], -1, 9, -1),
    ("Spine4", 3, [0.0, 0.0, 1.12], 2, 10, 10),
    ("Neck1", 4, [0.0, 0.0, 1.32], -1, 11, 11),
    ("Head1", 5, [0.0, 0.0, 1.40], 3, 12, 12),
    ("L_Clavicle", 4, [0.0, 0.02, 1.29], 4, 13, 13),
    ("L_UpperArm", 7, [0.0, 0.14, 1.28], 5, 14, 14),
    ("L_Forearm", 8, [0.0, 0.22, 1.04], 6, 15, 15),
    ("L_Hand", 9, [0.0, 0.30, 0.82], 7, 16, 16),
    ("L_Finger", 10, [0.0, 0.32, 0.74], -1, -1, -1),
    ("R_Clavicle", 4, [0.0, -0.02, 1.29], 8, 17, 17),
    ("R_UpperArm", 12, [0.0, -0.14, 1.28], 9, 18, 18),
    ("R_Forearm", 13, [0.0, -0.22, 1.04], 10, 19, 19),
    ("R_Hand", 14, [0.0, -0.30, 0.82], 11, 20, 20),
    ("L_Thigh", 0, [0.0, 0.08, 0.90], 12, 1, 1),
    ("L_Calf", 16, [0.0, 0.08, 0.50], 13, 2, 2),
    ("L_Foot", 17, [0.0, 0.08, 0.08], 14, 3, 3),
    ("L_Toe", 18, [0.12, 0.08, 0.02], -1, -1, -1),
    ("R_Thigh", 0, [0.0, -0.08, 0.90], 15, 4, 4),
    ("R_Calf", 20, [0.0, -0.08, 0.50], 16, 5, 5),
    ("R_Foot", 21, [0.0, -0.08, 0.08], 17, 6, 6),
];

fn skeleton(scale: f32) -> Vec<Bone> {
    SKELETON
        .iter()
        .enumerate()
        .map(|(b, &(_, parent, pos, physics, part, joint))| Bone {
            parent,
            pos: [pos[0] * scale, pos[1] * scale, pos[2] * scale],
            // Not all alike: a rig's bones point their own ways, and the pose must come back through them.
            rot: angles_quat(7.0 * b as f32, 23.0 * b as f32, -11.0 * b as f32),
            part,
            joint,
            physics,
        })
        .collect()
}

/// The 18 bodies' frames with the skeleton standing at `at`, turned `yaw` degrees about the upright.
fn standing(bones: &[Bone], at: V3, yaw: f32) -> Vec<Frame> {
    let turn = angles_quat(0.0, yaw, 0.0);
    let mut out = vec![([0.0f32; 3], IDENTITY); BODIES];
    for b in bones.iter().filter(|b| b.physics >= 0) {
        out[b.physics as usize] = (add(at, qrot(turn, b.pos)), qnorm(qmul(turn, b.rot)));
    }
    out
}

fn angle_between(a: Q, b: Q) -> f32 {
    let d = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]).abs().min(1.0);
    2.0 * d.acos().to_degrees()
}

fn run(engine: &mut Engine, seconds: f32) {
    for _ in 0..(seconds / STEP).round() as usize {
        engine.step(STEP);
    }
}

#[test]
fn a_carrier_stands_is_shot_and_falls() {
    let mut engine = Engine::open(None).expect("the engine opens with no game");
    // The engine's own table leaves at 0 the 157 slots that only matter when a game file is parsed (its
    // docs/no-game.md); none is read here.
    assert!((0..=157).contains(&engine.missing), "{} slots of the number table have no value", engine.missing);

    // --- a skeleton the fit refuses says why --------------------------------------------------------
    let mut broken = skeleton(1.0);
    broken[18].joint = -1;
    let why = engine.create_body(broken, BodyOptions::default()).expect_err("a skeleton with no left foot");
    assert!(why.contains("Foot"), "{why}");
    let mut two = skeleton(1.0);
    two[1].physics = 3;
    assert!(engine.create_body(two, BodyOptions::default()).is_err(), "two bones on one body");

    // --- the pose handed back is the pose taken over -------------------------------------------------
    let bones = skeleton(1.0);
    let (body, scale, weight, low) = engine.create_body(bones.clone(), BodyOptions::default()).expect("the body");
    assert!((0.5..2.0).contains(&scale), "scale {scale}");
    assert!((30.0..150.0).contains(&weight), "weight {weight} kg");
    let at = [3.0, -2.0, 0.5];
    let start = standing(&bones, at, 40.0);
    let actor = engine.spawn(body, &start, None, 0.3).expect("the actor");
    let pose = engine.pose(actor).expect("a pose before the first step");
    for i in 0..BODIES {
        let moved = length(sub(pose[i].0, start[i].0));
        let turned = angle_between(pose[i].1, start[i].1);
        // Every bone is put at its own joint: the engine's body is fitted to the joints, so the places agree
        // closely; the hips are exact.
        assert!(moved < 0.03, "body {i} came back {moved} m from where it was taken");
        assert!(turned < 3.0, "body {i} came back turned {turned} degrees");
    }
    // The hips are exact but for the one step a fresh body runs before it is handed out (1.4 mm of fall).
    assert!(length(sub(pose[0].0, start[0].0)) < 3e-3, "the hips came back {} m off", length(sub(pose[0].0, start[0].0)));
    assert!(engine.destroy(actor));
    assert!(!engine.destroy(actor), "an actor is destroyed once");

    // --- nothing pulls at a body in the pose it was fitted in ------------------------------------------
    // Fitted to a carrier's bones as they are, the engine's hips sat pitched in their limits and its first steps
    // pulled them out: 4 cm and 20 degrees on the first carriers measured, at every takeover (Engine::seat).
    let actor = engine.spawn(body, &start, None, 0.3).expect("the actor");
    for _ in 0..3 {
        engine.step(STEP);
    }
    // (a pose is between the last two steps: a hair short of a step shows the latest)
    engine.step(STEP * 0.999);
    let pose = engine.pose(actor).unwrap();
    // The hips, the spine's two bodies and the thighs (a limp neck and limp arms begin to give at once).
    for i in [0, 1, 2, 12, 15] {
        let turned = angle_between(pose[i].1, start[i].1);
        assert!(turned < 1.5, "body {i} turned {turned} degrees in a limp body's first steps");
    }
    let slid = sub(pose[0].0, start[0].0);
    assert!(slid[0].hypot(slid[1]) < 0.005, "the hips slid {} m in a limp body's first steps", slid[0].hypot(slid[1]));
    assert!(engine.destroy(actor));

    // --- where its soles are, and ankles fitted lower for a model in shoes ---------------------------------
    assert!(low.abs() < 0.12, "the fitted body's soles are {low} m from the skeleton's ground");
    let (heeled, _, _, lower) = engine.create_body(bones.clone(), BodyOptions { drop: 0.05, ..BodyOptions::default() }).expect("a body in heels");
    assert!((0.03..0.09).contains(&(low - lower)), "ankles fitted 5 cm lower put the soles {} m lower", low - lower);
    assert!(engine.destroy_body(heeled));

    // --- it stands ---------------------------------------------------------------------------------
    let start = standing(&bones, [0.0; 3], 0.0);
    let actor = engine.spawn(body, &start, None, 0.3).expect("the actor");
    assert!(engine.set_world(actor, Some([0.0, 0.0, 0.0, 40.0]), None).expect("a floor") > 0, "a floor is triangles too");
    engine.balance(actor, None).expect("balancing");
    run(&mut engine, 4.0);
    let state = engine.state(actor, 1.0).expect("the state");
    let pose = engine.pose(actor).unwrap();
    assert!(engine.broken(actor).is_none(), "{:?}", engine.broken(actor));
    assert!(pose[0].0[2] > 0.75, "the hips are at {} m after 4 s: it should still stand", pose[0].0[2]);
    assert!(pose[3].0[2] > 1.2, "the head is at {} m", pose[3].0[2]);
    assert_eq!(state[1], 0.0, "not fallen");
    assert_eq!(state[32], 240.0, "one step a sixtieth of a second at its own size");

    // --- between two steps the pose is between them ---------------------------------------------------
    engine.step(STEP * 0.5);
    let half = engine.pose(actor).unwrap();
    engine.step(STEP * 0.5);
    let full = engine.pose(actor).unwrap();
    let steps = engine.state(actor, 1.0).unwrap()[32];
    assert_eq!(steps, 241.0, "two half ticks are one step");
    assert!(length(sub(half[3].0, full[3].0)) < 0.02);

    // --- a killing shot floors it --------------------------------------------------------------------
    let chest = pose[2].0;
    let part = engine.shot(actor, add(chest, [-5.0, 0.0, 0.0]), [1.0, 0.0, 0.0], 0.0, 60.0, "*", 0.0).expect("the shot");
    assert!((0..21).contains(&part), "part {part}");
    run(&mut engine, 5.0);
    let state = engine.state(actor, 1.0).unwrap();
    let pose = engine.pose(actor).unwrap();
    assert_eq!(state[7], 1.0, "dead");
    assert!(pose[3].0[2] < 0.6, "the head is at {} m five seconds after a killing shot", pose[3].0[2]);
    assert!(pose[3].0[2] > -0.2, "and not through the floor ({})", pose[3].0[2]);
    assert!(engine.broken(actor).is_none());

    // --- ground as a patch of heights: a body dropped on a slab above the floor lands on the slab ------
    let heights = vec![1.0f32; 21 * 21];
    let ground = Ground { x0: -2.0, y0: -2.0, cell: 0.2, nx: 21, ny: 21, heights: &heights };
    let lifted = standing(&bones, [0.0, 0.0, 1.0], 0.0);
    let other = engine.spawn(body, &lifted, None, 0.7).expect("a second actor");
    assert_eq!(engine.set_world(other, None, Some(ground)).expect("a patch of ground"), 800);
    engine.balance(other, None).unwrap();
    run(&mut engine, 2.0);
    let pose = engine.pose(other).unwrap();
    assert!(pose[0].0[2] > 1.7, "the hips are at {} m: it stands on the slab at 1 m", pose[0].0[2]);

    // --- a moving box knocks a standing body ---------------------------------------------------------
    let before = pose[0].0;
    for k in 0..30 {
        // A crate 0.6 m a side coming from behind at 6 m/s: the host moves it, a step at a time.
        let x = before[0] - 1.0 + 6.0 * STEP * k as f32;
        let boxes = [x, before[1], before[2], 0.0, 0.0, 0.0, 1.0, 0.3, 0.3, 0.3, 6.0, 0.0, 0.0];
        engine.set_boxes(other, &boxes, &[1], &[0.0; 3]).expect("a box");
        engine.step(STEP);
    }
    engine.set_boxes(other, &[], &[], &[]).expect("no box");
    run(&mut engine, 0.5);
    let pose = engine.pose(other).unwrap();
    assert!(pose[0].0[0] > before[0] + 0.15, "the hips moved from {} to {} with a box driven into them", before[0], pose[0].0[0]);

    // --- messages, and what is refused ---------------------------------------------------------------
    assert!(engine.send(other, "bodyRelax start=true").is_ok());
    assert!(engine.send(other, "noSuchBehaviour start=true").is_err());
    assert!(engine.send(9999, "bodyRelax start=true").is_err());
    assert!(engine.spawn(body, &start[..5], None, 0.1).is_err(), "five frames are not a body");
    assert!(!engine.destroy_body(body), "a body with actors stays");
    assert!(engine.destroy(actor) && engine.destroy(other));
    assert!(engine.destroy_body(body));
    assert_eq!((engine.actor_count(), engine.body_count()), (0, 0));

    // --- a small character runs at a person's size, on its own clock ------------------------------------
    let small = skeleton(0.6);
    let (body, scale, _, _) = engine.create_body(small.clone(), BodyOptions::default()).expect("a small body");
    assert!(scale < 0.75, "a 0.96 m character runs scaled ({scale})");
    let actor = engine.spawn(body, &standing(&small, [0.0; 3], 0.0), None, 0.3).unwrap();
    engine.set_world(actor, Some([0.0, 0.0, 0.0, 40.0]), None).unwrap();
    engine.balance(actor, None).unwrap();
    run(&mut engine, 3.0);
    let pose = engine.pose(actor).unwrap();
    let steps = engine.state(actor, 1.0).unwrap()[32];
    assert!(pose[0].0[2] > 0.42, "the small one's hips are at {} m after 3 s", pose[0].0[2]);
    assert!(steps > 190.0, "a small body's clock runs faster than a person's ({steps} steps in 3 s)");
    assert!(engine.destroy(actor) && engine.destroy_body(body));

    // --- a hit in the tick of a takeover pushes as the same hit a second later --------------------------
    // Far from the world's origin, where an agent's first steps once read the way there as the body's own speed
    // (a character thrown at 47 m/s by this very shot), and where a push right after a placing once arrived at a
    // quarter of its strength.
    let bones = skeleton(1.0);
    let (body, _, weight, low) = engine.create_body(bones.clone(), BodyOptions::default()).expect("the body");
    let floor = [25.0f32, -30.0, 4.0];
    let (push, dir) = (20.0f32, [0.0f32, 1.0, 0.0]);
    for wait in [0.0f32, 1.0] {
        let actor = engine.spawn(body, &standing(&bones, [floor[0], floor[1], floor[2] - low], 70.0), None, 0.3).expect("the actor");
        engine.set_world(actor, Some([floor[0], floor[1], floor[2], 40.0]), None).unwrap();
        engine.balance(actor, None).unwrap();
        run(&mut engine, wait);
        let hips = engine.pose(actor).unwrap()[0].0;
        let was = engine.state(actor, 1.0).unwrap()[18];
        engine.shot(actor, sub(add(hips, [0.0, 0.0, 0.15]), dir), dir, 181.0, push, "*", 0.0).expect("the shot");
        let mut top = 0.0f32;
        let mut gained = 0.0f32;
        for k in 0..60 {
            engine.step(STEP);
            let st = engine.state(actor, 1.0).unwrap();
            if k == 0 {
                gained = st[18] - was;
            }
            top = top.max((st[17] * st[17] + st[18] * st[18] + st[19] * st[19]).sqrt());
        }
        let moved = length(sub(engine.pose(actor).unwrap()[0].0, hips));
        // The whole push would move the body at push / weight; its feet on the ground take some of it.
        let whole = push / weight;
        assert!(gained > 0.3 * whole && gained < 1.6 * whole, "{wait} s after the takeover a {push} N s push moved the body at {gained} m/s (the whole of it: {whole})");
        assert!(top < 2.5, "{wait} s after the takeover the body went {top} m/s");
        assert!(moved < 1.5, "{wait} s after the takeover the shot carried the hips {moved} m in a second");
        assert!(engine.broken(actor).is_none());
        assert!(engine.destroy(actor));
    }
    assert!(engine.destroy_body(body));

    bodies_step_side_by_side(&mut engine);
}

/// Several bodies due a step are stepped on the pool's threads: each still stands and steps as often as alone.
/// (Called at the end of the one ordered test.)
fn bodies_step_side_by_side(engine: &mut Engine) {
    let bones = skeleton(1.0);
    let (body, _, _, low) = engine.create_body(bones.clone(), BodyOptions::default()).expect("the body");
    let mut actors = vec![];
    for k in 0..5 {
        let at = [3.0 * k as f32, -7.0, 2.0];
        let actor = engine.spawn(body, &standing(&bones, [at[0], at[1], at[2] - low], 30.0 * k as f32), None, 0.2 + 0.1 * k as f32).expect("an actor");
        engine.set_world(actor, Some([at[0], at[1], at[2], 20.0]), None).unwrap();
        engine.balance(actor, None).unwrap();
        actors.push((actor, at));
    }
    let mut steps = 0;
    for _ in 0..120 {
        steps += engine.step(STEP);
    }
    assert_eq!(steps, 5 * 120, "every body stepped every time");
    for (actor, at) in &actors {
        let hips = engine.pose(*actor).unwrap()[0].0;
        assert!(engine.broken(*actor).is_none());
        assert!(hips[2] - at[2] > 0.75, "a body's hips are {} m over its floor after 2 s", hips[2] - at[2]);
        assert!((hips[0] - at[0]).hypot(hips[1] - at[1]) < 0.5, "a body wandered off");
    }
    // On a computer with four threads or more the pool was made (and the module pinned); on a smaller one there is none.
    let cores = std::thread::available_parallelism().map_or(1, |n| n.get());
    assert_eq!(nldelirium::bridge::threads(), (cores / 2).clamp(1, 6), "the pool's threads");
    // One after another gives the same count; and what side by side saves (shown with --nocapture).
    let clock = std::time::Instant::now();
    for _ in 0..120 {
        engine.step(STEP);
    }
    let together = clock.elapsed().as_secs_f64() / 120.0;
    engine.side_by_side = false;
    assert_eq!(engine.step(STEP), 5);
    let clock = std::time::Instant::now();
    for _ in 0..120 {
        engine.step(STEP);
    }
    let apart = clock.elapsed().as_secs_f64() / 120.0;
    println!("five bodies a step: {:.0} us side by side on {} threads, {:.0} us one after another", together * 1e6, nldelirium::bridge::threads(), apart * 1e6);
    engine.side_by_side = true;
    for (actor, _) in actors {
        assert!(engine.destroy(actor));
    }
    assert!(engine.destroy_body(body));
}

#[test]
fn ground_is_two_triangles_a_cell_facing_up() {
    let heights = [0.0f32, 0.0, 0.0, 0.0, 0.5, 0.0, 0.0, 0.0, 0.0];
    let g = Ground { x0: 1.0, y0: 2.0, cell: 0.5, nx: 3, ny: 3, heights: &heights };
    let (verts, tris) = nldelirium::bridge::mesh(&g).unwrap();
    assert_eq!((verts.len(), tris.len()), (27, 24));
    for t in tris.chunks(3) {
        let p = |i: u32| [verts[i as usize * 3], verts[i as usize * 3 + 1], verts[i as usize * 3 + 2]];
        let n = cross(sub(p(t[1]), p(t[0])), sub(p(t[2]), p(t[0])));
        assert!(n[2] > 0.0, "a triangle of the ground faces down");
    }
    assert!(nldelirium::bridge::mesh(&Ground { x0: 0.0, y0: 0.0, cell: 0.5, nx: 3, ny: 3, heights: &heights[..8] }).is_err());
    assert!(nldelirium::bridge::mesh(&Ground { x0: 0.0, y0: 0.0, cell: 0.0, nx: 3, ny: 3, heights: &heights }).is_err());
}
