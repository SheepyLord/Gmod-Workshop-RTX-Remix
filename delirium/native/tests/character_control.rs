//! Closed-loop checks of the hosted controller. ADR 0764 explains how to run
//! the longer paired replay in the staged native crate. Lengths and times are SI.
include!("hosted/game.rs");

use nldelirium::bridge::Ground;
use std::time::Instant;

const FEET: [usize; 2] = [14, 17];
const GRAVITY: f32 = 600.0 * INCH;
const ZERO: V3 = [0.0; 3];

fn horizontal(v: V3) -> V3 {
    [v[0], v[1], 0.0]
}

fn momentum_velocity(game: &Game) -> V3 {
    let sum = (0..BODIES).fold(ZERO, |a, i| add(a, scale(game.vel[i], game.mass[i])));
    scale(sum, 1.0 / game.mass.iter().sum::<f32>())
}

fn sync(engine: &mut Engine, id: u32, game: &Game, hosted: bool) {
    engine
        .sync(id, game.seen(), if hosted { 1.0 } else { 0.0 }, 0.05 * INCH, 0.5f32.to_radians(), 0.02 * INCH, 0.1f32.to_radians())
        .unwrap();
}

fn advance(engine: &mut Engine, id: u32, game: &mut Game, dt: f32, hosted: bool) {
    engine.step(dt);
    assert!(engine.broken(id).is_none(), "{:?}", engine.broken(id));
    let (speed, turn) = if hosted { (1200.0, 2400f32) } else { (260.0, 520f32) };
    let commands = engine.lead(id, dt, None, speed * INCH, turn.to_radians(), 30.0 * INCH, 360f32.to_radians()).unwrap();
    game.apply(&commands);
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Scene {
    Stand,
    Lateral,
    Diagonal,
    RunStop,
    Slope,
    Step,
    Edge,
    Wall,
    HardPush,
    Grip,
    Front,
    Back,
    Travel,
    Brake,
    Reverse,
    ShoveOnDeck,
    GripOnDeck,
    Drop,
}

impl Scene {
    fn score(self) -> bool {
        matches!(self, Self::Travel | Self::Brake | Self::Reverse)
    }

    fn deck(self) -> bool {
        self.score() || matches!(self, Self::ShoveOnDeck | Self::GripOnDeck | Self::Drop)
    }

    fn rises(self) -> bool {
        matches!(self, Self::Front | Self::Back)
    }
}

#[derive(Clone, Copy)]
struct Trial {
    scene: Scene,
    dt: f32,
    seed: f32,
    friction: f32,
    speed: V3,
    ramp: f32,
}

impl Trial {
    fn deck_velocity(self, t: f32) -> V3 {
        if !self.scene.deck() || self.scene == Scene::Drop && t >= 1.2 {
            return ZERO;
        }
        let ramp = |start: f32| ((t - start) / self.ramp).clamp(0.0, 1.0);
        let amount = match self.scene {
            Scene::Brake => ramp(0.0) - ramp(1.2),
            Scene::Reverse => ramp(0.0) - ramp(0.8) - ramp(0.8 + self.ramp) + ramp(2.2),
            _ => ramp(0.0),
        };
        scale(self.speed, amount)
    }

    // The host and the native height mesh sample the same plane or piecewise linear profile.
    fn floor(self, p: V3, t: f32) -> Surface {
        let (height, dx, dy) = match self.scene {
            Scene::Slope => {
                let slope = 0.05 + self.seed * 0.07;
                (slope * p[0], slope, 0.0)
            }
            Scene::Step => {
                let rise = 0.08 + self.seed * 0.04;
                (rise * ((p[0] - 0.2) / 0.1).clamp(0.0, 1.0), if (0.2..0.3).contains(&p[0]) { rise / 0.1 } else { 0.0 }, 0.0)
            }
            Scene::Edge => (0.24 * (p[1] / 0.1).clamp(-1.0, 0.0), 0.0, if (-0.1..0.0).contains(&p[1]) { 2.4 } else { 0.0 }),
            Scene::Drop if t >= 1.2 => (-1.25, 0.0, 0.0),
            _ => (0.0, 0.0, 0.0),
        };
        Surface { height, normal: unit([-dx, -dy, 1.0]), velocity: self.deck_velocity(t), friction: self.friction }
    }

    fn terrain(self, engine: &mut Engine, id: u32) {
        if matches!(self.scene, Scene::Slope | Scene::Step | Scene::Edge) {
            let sample = |i| -2.0 + i as f32 * 0.1;
            let heights: Vec<_> = (0..41 * 41).map(|i| self.floor([sample(i % 41), sample(i / 41), 0.0], 0.0).height).collect();
            let patch = Ground { x0: -2.0, y0: -2.0, cell: 0.1, nx: 41, ny: 41, heights: &heights };
            engine.set_world(id, None, Some(patch)).unwrap();
        } else {
            engine.set_world(id, Some([0.0, 0.0, 0.0, 50.0]), None).unwrap();
        }
    }
}

// The host can only submit a support frame after observing the actual feet. Both feet in this
// fixture see the same translating floor. A commanded stop and loss of contact have different
// meanings. On loss, keep the observed world velocity and supply no frame at all.
fn support(game: &Game, floors: [Surface; 2], previous: V3, balancing: bool, dt: f32) -> Option<V3> {
    let v = horizontal(floors[0].velocity);
    if !balancing
        || game.beam.is_some()
        || (previous == ZERO && v == ZERO)
        || length(v) >= 10.0
        || floors[1].velocity != floors[0].velocity
        || length(horizontal(sub(momentum_velocity(game), previous))) >= 0.34
    {
        return None;
    }
    for (foot, f) in FEET.into_iter().zip(floors) {
        if f.gap(game.com(foot), game.radius[foot]).abs() >= 0.04
            || (game.vel[foot][2] - f.velocity[2]).abs() >= 0.38
            || f.normal[2] < 0.7
            || f.friction <= 0.0
        {
            return None;
        }
    }
    let acceleration = floors[0].friction.min(floors[1].friction).min(0.55) * GRAVITY;
    Some(add(previous, capped(sub(v, previous), acceleration * dt)))
}

#[derive(Debug, Default, Clone, PartialEq)]
struct ResultRow {
    fallen: bool,
    stable: Option<f32>,
    slip: f32,
    stance: f32,
    lag: f32,
    grip: f32,
    release_change: f32,
    descent: f32,
    joint_gap: f32,
    peak_spin: f32,
    peak_velocity_change: f32,
    support_impulse: f32,
    support_steps: usize,
    stops: usize,
    ticks: usize,
}

impl ResultRow {
    fn slip_speed(&self) -> f32 {
        if self.stance > 0.0 { self.slip / self.stance } else { f32::INFINITY }
    }

    fn write(&self, rig: usize, trial: Trial, corrected: bool, micros: f64) {
        let Trial { scene, dt, seed, .. } = trial;
        println!(
            "trial,{rig},{scene:?},{dt:.5},{seed},{corrected},{},{:.4},{:.6},{:.6},{:.6},{:.6},{:.6},{:.6},{:.6},{:.6},{:.6},{},{},{micros:.3}",
            self.fallen,
            self.stable.unwrap_or(-1.0),
            self.slip,
            self.stance,
            self.lag,
            self.grip,
            self.release_change,
            self.joint_gap,
            self.peak_spin,
            self.peak_velocity_change,
            self.support_impulse,
            self.support_steps,
            self.ticks
        );
    }
}

fn generated(rig: usize) -> (Vec<Bone>, BodyOptions) {
    // The development carrier stays unmodified. The other three vary leg/trunk ratio,
    // shoulder and hip width, and total weight. The engine fits each part's mass anew.
    let (leg, trunk, width, weight) = match rig {
        0 => (1.0, 1.0, 1.0, 0.0),
        1 => (0.93, 1.03, 0.92, 52.0),
        2 => (1.06, 0.98, 1.18, 71.0),
        3 => (1.14, 1.09, 1.04, 86.0),
        _ => unreachable!(),
    };
    let mut bones = skeleton();
    if rig != 0 {
        for (i, bone) in bones.iter_mut().enumerate() {
            let z = bone.pos[2];
            bone.pos[2] = if i >= 16 { z * leg } else { 0.93 * leg + (z - 0.93) * trunk };
            bone.pos[1] *= width;
        }
    }
    (bones, BodyOptions { weight, ..Default::default() })
}

fn rise(engine: &mut Engine, id: u32, game: &mut Game, bones: &[Bone], low: f32, trial: Trial) -> bool {
    // The body starts lying. The carrier follows the actual front/back clip through
    // its joints, then the ordinary standing agent takes over where the hips ended up.
    let dt = trial.dt;
    let lying: Vec<_> = game.pos.iter().copied().zip(game.rot.iter().copied()).collect();
    let (duration, clip) = engine.get_up_on(id, Some(&lying), Some(0.0)).unwrap();
    assert_eq!(clip, usize::from(trial.scene == Scene::Back));
    for _ in 0..((duration + 0.25) / dt).ceil() as usize {
        sync(engine, id, game, false);
        advance(engine, id, game, dt, false);
        game.step(dt);
    }
    let hips = game.pos[0];
    let lifted = hips[2] > 0.75 * (bones[0].pos[2] - low);
    let stand = standing(bones, [hips[0] - bones[0].pos[0], hips[1] - bones[0].pos[1], -low]);
    engine.renew(id, trial.seed, Some(&stand)).unwrap();
    engine.balance(id, None).unwrap();
    for _ in 0..(0.4 / dt).ceil() as usize {
        sync(engine, id, game, false);
        advance(engine, id, game, dt, false);
        game.step(dt);
    }
    lifted
}

fn replace_floor(engine: &mut Engine, id: u32, release: bool) -> usize {
    let floor = Ground { x0: -4.0, y0: -4.0, cell: 8.0, nx: 2, ny: 2, heights: &[-1.25; 4] };
    engine.set_world(id, None, Some(floor)).unwrap();
    if release { engine.release_terrain(id).unwrap() } else { 0 }
}

fn replay(rig: usize, trial: Trial, corrected: bool) -> (ResultRow, f64) {
    let Trial { scene, dt, seed, .. } = trial;
    let mut engine = Engine::open(None).unwrap();
    let (bones, options) = generated(rig);
    let (body, _, mass, low) = engine.create_body(bones.clone(), options).unwrap();
    let mut start = standing(&bones, [0.0, 0.0, -low]);
    let standing_hips = start[0].0[2];
    let mass_by_body = engine.masses(body).unwrap();
    let mut game = Game::new(&bones, &start, mass_by_body);
    if scene.rises() {
        let pitch = if scene == Scene::Front { 90.0 } else { -90.0 };
        let q = angles_quat(pitch, 0.0, 0.0);
        let pivot = start[0].0;
        for (p, rot) in &mut start {
            *p = add([0.0, 0.0, 0.16], qrot(q, sub(*p, pivot)));
            *rot = qnorm(qmul(q, *rot));
        }
        for (i, &(p, q)) in start.iter().enumerate() {
            game.pos[i] = p;
            game.rot[i] = q;
        }
    }
    let id = engine.spawn(body, &start, None, seed).unwrap();
    trial.terrain(&mut engine, id);
    engine.set_centres(id, game.centre).unwrap();
    let mut result = ResultRow::default();
    if scene.rises() {
        result.fallen = !rise(&mut engine, id, &mut game, &bones, low, trial);
    } else {
        engine.balance(id, None).unwrap();
    }
    engine.host(id, true).unwrap();
    if scene == Scene::Wall {
        game.wall = Some(0.32);
    }
    let (mut previous, mut travel) = (ZERO, ZERO);
    let mut grip = None;
    let mut initial = ZERO;
    let mut settled = 0.0;
    let mut elapsed = 0.0;
    let mut platform_gone = false;
    let warmup = ((0.73 + 0.2 * seed) / dt).round() as i32;
    for tick in -warmup..(3.0 / dt).round() as i32 {
        let t = tick as f32 * dt;
        let release = scene == Scene::Drop && !platform_gone && t >= 1.2;
        if release {
            platform_gone = true;
        }
        // Once the feet have missed the old surface, refresh the mesh. Sustained absence
        // asks both trials to catch the fall. No velocity or position is assigned on loss.
        if scene == Scene::Drop && tick == (1.28 / dt).ceil() as i32 {
            replace_floor(&mut engine, id, corrected);
        }
        if scene == Scene::Drop && tick == (1.36 / dt).ceil() as i32 {
            engine.catch_fall(id).unwrap();
        }
        if tick == 0 {
            initial = game.pos[0];
            let direction = if seed > 0.5 { 1.0 } else { -1.0 };
            let kick = match scene {
                Scene::Lateral => [0.0, direction * 0.48, 0.0],
                Scene::Diagonal => [0.60, direction * 0.44, 0.0],
                Scene::Slope | Scene::Step => [0.88, 0.0, 0.0],
                Scene::Wall => [1.55, 0.0, 0.0],
                Scene::HardPush => [3.7, direction * 0.5, 0.0],
                // Initial horizontal motion at a running handoff. No animation in this host.
                Scene::RunStop => {
                    engine.add_velocity(id, [2.55, direction * 0.14, 0.0]).unwrap();
                    ZERO
                }
                _ => ZERO,
            };
            if kick != ZERO {
                engine.push(id, game.com(2), scale(kick, mass)).unwrap();
            }
        }
        if scene == Scene::ShoveOnDeck && tick == (0.94 / dt).round() as i32 {
            engine.push(id, game.com(2), scale([0.12, -0.4, 0.0], mass)).unwrap();
        }
        if matches!(scene, Scene::Grip | Scene::GripOnDeck) && (0.73..1.74).contains(&t) {
            let at = add(game.centre[2], [0.03, 0.025, 0.0]);
            let from = grip.get_or_insert_with(|| add(game.pos[2], qrot(game.rot[2], at)));
            let to = add(*from, scale([0.45, -0.16, 0.0], (t - 0.73).min(0.8)));
            game.beam = Some(Beam { body: 2, at, to, most: 200.0 * INCH });
        } else {
            game.beam = None;
        }

        let base = game.floor;
        let floor = |p| {
            let mut floor = trial.floor(p, t);
            floor.height += base;
            floor
        };
        let feet = FEET.map(|i| floor(game.com(i)));
        let before = momentum_velocity(&game);
        let state = engine.state(id, 2.0).unwrap();
        let grounded = state[0] > 0.0 && state[1] == 0.0;
        let timer = Instant::now();
        sync(&mut engine, id, &game, true);
        if corrected {
            if let Some(frame) = support(&game, feet, previous, grounded, dt) {
                let dv = length(sub(frame, previous));
                assert!(dv <= trial.friction.min(0.55) * GRAVITY * dt + 1e-5);
                assert!(!platform_gone && game.beam.is_none());
                engine.support_velocity(id, frame).unwrap();
                result.support_steps += 1;
                result.stops += usize::from(frame == ZERO);
                result.support_impulse += mass * dv;
                previous = frame;
            } else {
                previous = ZERO;
            }
        }
        advance(&mut engine, id, &mut game, dt, true);
        let took = timer.elapsed().as_secs_f64();
        game.step_on(dt, floor);
        assert!(game.energy().is_finite() && game.pos.iter().flatten().all(|v| v.is_finite()));
        if tick < 0 {
            continue;
        }
        elapsed += took;
        result.ticks += 1;
        let velocity = momentum_velocity(&game);
        let delta = length(sub(velocity, before));
        if release {
            result.release_change = delta;
        }
        result.peak_velocity_change = result.peak_velocity_change.max(delta);
        result.peak_spin = game.spin.iter().map(|&w| length(w)).fold(result.peak_spin, f32::max);
        result.joint_gap = result.joint_gap.max(game.apart());
        if let Some(b) = game.beam {
            result.grip = result.grip.max(length(sub(game.beamed(), b.to)));
        }
        if let Some(x) = game.wall {
            assert!((0..BODIES).all(|i| game.com(i)[0] + game.radius[i] <= x + 0.001));
        }

        // A foot's surface point can move even if its ankle is still. Count the seconds
        // as well as the distance, so lifting the feet cannot win the slip comparison.
        let mut stance = false;
        for i in FEET {
            let f = floor(game.com(i));
            let touch = cross(game.spin[i], scale(f.normal, -game.radius[i]));
            let v = sub(add(game.vel[i], touch), f.velocity);
            let approach = dot(v, f.normal);
            if f.gap(game.com(i), game.radius[i]).abs() < 0.02 && approach.abs() < 0.38 {
                result.slip += length(sub(v, scale(f.normal, approach))) * dt;
                result.stance += dt;
                stance = true;
            }
        }
        let deck = trial.deck_velocity(t);
        travel = add(travel, scale(deck, dt));
        let height = game.pos[0][2] - floor(game.pos[0]).height;
        result.fallen |= state[1] != 0.0 || height < 0.55 * standing_hips;
        if grounded
            && stance
            && (height / standing_hips - 1.0).abs() < 0.12
            && length(sub(velocity, deck)) < 0.16
            && length(game.spin[0]) < 0.65
        {
            settled += dt;
        } else {
            settled = 0.0;
        }
    }
    // Only a stable final interval counts. A trial with no such interval stays censored.
    if settled >= 0.35 {
        result.stable = Some((result.ticks as f32 * dt - settled).max(0.0));
    }
    result.lag = length(horizontal(sub(sub(game.pos[0], initial), travel)));
    result.descent = initial[2] - game.pos[0][2];
    let micros = 1e6 * elapsed / result.ticks as f64;
    assert!(engine.destroy(id) && engine.destroy_body(body));
    (result, micros)
}

// A release from a tilted forearm or calf keeps every joint closed and begins with the
// measured whole-body twist. The controller may realign the hinge over several ticks.
fn release(dt: f32, joint: usize, angle: f32) {
    let mut engine = Engine::open(None).unwrap();
    let (bones, options) = generated(0);
    let (body, _, _, low) = engine.create_body(bones.clone(), options).unwrap();
    let start = standing(&bones, [3.0, -2.0, 2.0 - low]);
    let id = engine.spawn(body, &start, None, 0.3).unwrap();
    engine.set_world(id, Some([3.0, -2.0, 0.0, 50.0]), None).unwrap();
    engine.catch_fall(id).unwrap();
    let mut game = Game::new(&bones, &start, engine.masses(body).unwrap());
    game.floor -= 2.0;
    engine.set_centres(id, game.centre).unwrap();
    engine.host(id, true).unwrap();
    let turn = angles_quat(0.0, 0.0, angle);
    let pivot = game.pos[joint];
    for i in [joint, joint + 1] {
        game.rot[i] = qnorm(qmul(turn, game.rot[i]));
        game.pos[i] = add(pivot, qrot(turn, sub(game.pos[i], pivot)));
    }
    let hip = [2.0, -1.2, -1.3];
    let omega = [0.6, -0.9, 1.8];
    for i in 0..BODIES {
        game.spin[i] = omega;
        game.vel[i] = add(hip, cross(omega, sub(game.com(i), game.com(0))));
    }
    assert!(game.apart() < 1e-5 && game.lowest() > 1.5);
    let measured = momentum_velocity(&game);
    engine.observe(id, game.seen()).unwrap();
    advance(&mut engine, id, &mut game, dt, true);
    let peak = game.spin.iter().map(|&w| length(sub(w, omega))).fold(0.0, f32::max);
    let hip_change = length(sub(game.vel[0], hip));
    let change = length(sub(momentum_velocity(&game), measured));
    game.step(dt);
    println!("release,{dt:.5},{joint},{angle},{peak:.6},{hip_change:.6},{change:.6},{:.6}", game.apart());
    assert!(peak < std::f32::consts::TAU + 1e-4 && hip_change <= 30.0 * INCH + 1e-4);
    assert!(change < 0.3 && game.apart() < 0.005);
}

fn loss_from_rest(dt: f32) {
    let mut engine = Engine::open(None).unwrap();
    let (bones, options) = generated(0);
    let (body, _, _, low) = engine.create_body(bones.clone(), options).unwrap();
    let start = standing(&bones, [0.0, 0.0, -low]);
    let id = engine.spawn(body, &start, None, 0.3).unwrap();
    engine.set_world(id, Some([0.0, 0.0, 0.0, 50.0]), None).unwrap();
    engine.balance(id, None).unwrap();
    let mut game = Game::new(&bones, &start, engine.masses(body).unwrap());
    engine.set_centres(id, game.centre).unwrap();
    engine.host(id, true).unwrap();
    assert!(engine.support_velocity(id, ZERO).is_err());
    sync(&mut engine, id, &game, true);
    assert!(engine.support_velocity(id, [f32::NAN, 0.0, 0.0]).is_err());
    assert!(engine.support_velocity(id, [20.0, 0.0, 0.0]).is_err());
    // A repeated Sync must supersede an unconsumed sample.
    engine.support_velocity(id, [1.0, 0.0, 0.0]).unwrap();
    let run = |e: &mut Engine, g: &mut Game, seconds: f32| {
        for _ in 0..(seconds / dt).round() as usize {
            sync(e, id, g, true);
            advance(e, id, g, dt, true);
            g.step(dt);
        }
    };
    run(&mut engine, &mut game, 1.0);
    let at = game.pos[0];
    assert!(length(horizontal(at)) < 0.1);
    let pose = engine.pose(id);
    let motion = engine.motion(id);
    game.floor -= 1.25;
    assert!(replace_floor(&mut engine, id, true) > 0);
    assert_eq!(engine.release_terrain(id).unwrap(), 0);
    assert_eq!(engine.pose(id), pose);
    assert_eq!(engine.motion(id), motion);
    // Gravity must take over even with no push or CatchFall to break the old contacts.
    run(&mut engine, &mut game, 0.30);
    let dropped = at[2] - game.pos[0][2];
    assert!((0.25..0.65).contains(&dropped), "{dt}: drop after 0.3 s was {dropped}");
    assert!(length(horizontal(sub(game.pos[0], at))) < 0.1);
}

fn support_gates() {
    let bones = skeleton();
    let mut game = Game::new(&bones, &standing(&bones, ZERO), [1.0; BODIES]);
    let mut floor = Surface::flat(game.floor);
    floor.velocity = [0.7, -0.2, 0.0];
    floor.friction = 0.11;
    let dt = 0.015;
    let frame = support(&game, [floor; 2], ZERO, true, dt).unwrap();
    assert!((length(frame) - floor.friction * GRAVITY * dt).abs() < 1e-6);
    assert!(support(&game, [floor; 2], ZERO, false, dt).is_none());
    let slick = Surface { friction: 0.0, ..floor };
    assert!(support(&game, [floor, slick], ZERO, true, dt).is_none());
    let missing = Surface { height: floor.height - 0.1, ..floor };
    assert!(support(&game, [missing, floor], frame, true, dt).is_none());
    game.beam = Some(Beam { body: 2, at: ZERO, to: game.com(2), most: 1.0 });
    assert!(support(&game, [floor; 2], frame, true, dt).is_none());
}

#[test]
fn moves_with_the_deck_brakes_and_releases_at_speed() {
    support_gates();
    for dt in [0.015, 0.025] {
        loss_from_rest(dt);
        for scene in [Scene::Brake, Scene::Reverse, Scene::Drop] {
            let trial = Trial { scene, dt, seed: 0.3, friction: 0.8, speed: [0.6, 0.0, 0.0], ramp: 0.4 };
            let (before, _) = replay(0, trial, false);
            let (after, _) = replay(0, trial, true);
            assert!(after.support_steps > 0);
            if scene == Scene::Drop {
                assert!(after.release_change < 0.15 && after.stops == 0, "{after:?}");
                assert!(before.descent > 1.0 && after.descent > 1.0, "both bodies leave the vanished deck");
            } else {
                assert!(after.stops >= 1 && !after.fallen && after.stable.is_some(), "{after:?}");
                assert!(after.slip_speed() < 0.5 * before.slip_speed() && after.stance > before.stance * 0.9);
            }
        }
    }
    for dt in [1.0 / 120.0, 0.015, 0.025] {
        for joint in [6, 13] {
            for angle in [0.0, 35.0, 75.0, -90.0] {
                release(dt, joint, angle);
            }
        }
    }
}

fn median(mut samples: Vec<f32>) -> f32 {
    samples.sort_by(f32::total_cmp);
    (samples[samples.len() / 2] + samples[(samples.len() - 1) / 2]) * 0.5
}

const SCENES: [Scene; 18] = [
    Scene::Stand,
    Scene::Lateral,
    Scene::Diagonal,
    Scene::RunStop,
    Scene::Slope,
    Scene::Step,
    Scene::Edge,
    Scene::Wall,
    Scene::HardPush,
    Scene::Grip,
    Scene::Front,
    Scene::Back,
    Scene::Travel,
    Scene::Brake,
    Scene::Reverse,
    Scene::ShoveOnDeck,
    Scene::GripOnDeck,
    Scene::Drop,
];

#[test]
#[ignore = "full paired controller evaluation"]
fn paired_replay() {
    let mut old = Vec::new();
    let mut new = Vec::new();
    let mut pairs = 0;
    println!(
        "\nkind,rig,scene,dt,seed,corrected,fallen,stable_s,slip_m,stance_s,lag_m,grip_m,release_dv,gap_m,spin_max,delta_v_max,frame_Ns,updates,ticks,us_per_step"
    );
    for rig in 1..=3 {
        for dt in [0.015, 0.020] {
            for (seed, friction, speed, ramp) in [(0.18, 0.36, [0.31, -0.24, 0.0], 0.51), (0.81, 0.78, [-0.16, 0.75, 0.0], 0.33)]
            {
                for scene in SCENES {
                    let trial = Trial { scene, dt, seed, friction, speed, ramp };
                    let run = |corrected| {
                        let (r, micros) = replay(rig, trial, corrected);
                        r.write(rig, trial, corrected, micros);
                        r
                    };
                    let swapped = (pairs + pairs / SCENES.len()) % 2 != 0;
                    let (a, b) = (run(swapped), run(!swapped));
                    let (a, b) = if swapped { (b, a) } else { (a, b) };
                    pairs += 1;
                    if scene.score() {
                        old.push(a);
                        new.push(b);
                    } else if !scene.deck() {
                        // The control group must take exactly the original path.
                        assert_eq!(a, b, "{scene:?} {rig} {dt} {seed}");
                    }
                }
            }
        }
    }
    let stance = |rows: &[ResultRow]| rows.iter().map(|r| r.stance).sum::<f32>();
    let slip = |rows: &[ResultRow]| median(rows.iter().map(|r| r.slip_speed()).collect());
    println!(
        "pairs {pairs}, deck trials {}, median slip m/s {:.6} -> {:.6}, stance s {:.2} -> {:.2}",
        old.len(),
        slip(&old),
        slip(&new),
        stance(&old),
        stance(&new)
    );
    assert!(slip(&old).is_finite() && slip(&new) < 0.5 * slip(&old));
    assert!(stance(&new) >= 0.9 * stance(&old));
    for (a, b) in old.iter().zip(&new) {
        assert!(a.fallen || !b.fallen, "{b:?}");
        assert!(b.joint_gap <= a.joint_gap.max(0.06), "{b:?}");
    }
}
