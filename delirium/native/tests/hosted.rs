//! A hosted actor against a made-up game with joints (ADR 0310): 18 bodies held together by ball joints at the
//! child bones' origins, as Source's ragdoll has them, on a floor with friction, with a wall and a hand that holds
//! one body. The game's solver is soft on purpose (few passes, the floor last), like the real one. Each tick is
//! what the Lua side does: `sync` the game's bodies, `step`, `lead`, and the game's own step.
//!
//! The first hosted `sync` and `lead` passed every trial against a game without joints and failed in the game: a
//! body that had fallen never came to rest. Against this game the same code let a lying body's energy creep up, a
//! standing body wander and a body lifted by its chest fly apart; these tests are what it has to pass now.

use nldelirium::bridge::{BODIES, BodyOptions, Bone, Engine, Frame, Seen};
use nldelirium::math::*;

/// Name, parent, bind place (metres), physical body, engine part, engine joint.
const SKELETON: &[(&str, i32, [f32; 3], i32, i32, i32)] = &[
    ("Pelvis", -1, [0.0, 0.0, 0.93], 0, 0, 0),
    ("Spine", 0, [0.0, 0.0, 0.98], -1, 7, -1),
    ("Spine1", 1, [0.0, 0.0, 1.05], 1, 8, -1),
    ("Spine2", 2, [0.0, 0.0, 1.13], -1, 9, -1),
    ("Spine4", 3, [0.0, 0.0, 1.22], 2, 10, 10),
    ("Neck1", 4, [0.0, 0.0, 1.36], -1, 11, 11),
    ("Head1", 5, [0.0, 0.0, 1.44], 3, 12, 12),
    ("L_Clavicle", 4, [0.0, 0.02, 1.33], 4, 13, 13),
    ("L_UpperArm", 7, [0.0, 0.14, 1.32], 5, 14, 14),
    ("L_Forearm", 8, [0.0, 0.22, 1.08], 6, 15, 15),
    ("L_Hand", 9, [0.0, 0.30, 0.86], 7, 16, 16),
    ("L_Finger", 10, [0.0, 0.32, 0.78], -1, -1, -1),
    ("R_Clavicle", 4, [0.0, -0.02, 1.33], 8, 17, 17),
    ("R_UpperArm", 12, [0.0, -0.14, 1.32], 9, 18, 18),
    ("R_Forearm", 13, [0.0, -0.22, 1.08], 10, 19, 19),
    ("R_Hand", 14, [0.0, -0.30, 0.86], 11, 20, 20),
    ("L_Thigh", 0, [0.0, 0.08, 0.90], 12, 1, 1),
    ("L_Calf", 16, [0.0, 0.08, 0.50], 13, 2, 2),
    ("L_Foot", 17, [0.0, 0.08, 0.08], 14, 3, 3),
    ("L_Toe", 18, [0.12, 0.08, 0.02], -1, -1, -1),
    ("R_Thigh", 0, [0.0, -0.08, 0.90], 15, 4, 4),
    ("R_Calf", 20, [0.0, -0.08, 0.50], 16, 5, 5),
    ("R_Foot", 21, [0.0, -0.08, 0.08], 17, 6, 6),
];

fn skeleton() -> Vec<Bone> {
    SKELETON
        .iter()
        .enumerate()
        .map(|(b, &(_, parent, pos, physics, part, joint))| Bone { parent, pos, rot: angles_quat(7.0 * b as f32, 23.0 * b as f32, -11.0 * b as f32), part, joint, physics })
        .collect()
}

fn standing(bones: &[Bone], at: V3) -> Vec<Frame> {
    let mut out = vec![([0.0f32; 3], IDENTITY); BODIES];
    for b in bones.iter().filter(|b| b.physics >= 0) {
        out[b.physics as usize] = (add(at, b.pos), qnorm(b.rot));
    }
    out
}

fn inv3(m: [[f32; 3]; 3]) -> [[f32; 3]; 3] {
    let c = |i: usize, j: usize| m[(i + 1) % 3][(j + 1) % 3] * m[(i + 2) % 3][(j + 2) % 3] - m[(i + 1) % 3][(j + 2) % 3] * m[(i + 2) % 3][(j + 1) % 3];
    let det = m[0][0] * c(0, 0) + m[0][1] * c(0, 1) + m[0][2] * c(0, 2);
    let mut out = [[0.0f32; 3]; 3];
    for i in 0..3 {
        for j in 0..3 {
            out[j][i] = c(i, j) / det;
        }
    }
    out
}

/// The game's side: a jointed ragdoll under no gravity of its own (the engine's is in what it is told to do).
struct Game {
    pos: Vec<V3>,
    rot: Vec<Q>,
    /// Each body's centre of mass's velocity, and its spin (world axes).
    vel: Vec<V3>,
    spin: Vec<V3>,
    mass: [f32; BODIES],
    inertia: [f32; BODIES],
    centre: [V3; BODIES],
    parent: [Option<usize>; BODIES],
    anchor: [V3; BODIES],
    radius: [f32; BODIES],
    floor: f32,
    wall: Option<f32>,
    held: Option<(usize, V3)>,
}

impl Game {
    fn new(bones: &[Bone], frames: &[Frame], mass: [f32; BODIES]) -> Game {
        let bone_of: Vec<usize> = (0..BODIES).map(|i| bones.iter().position(|b| b.physics == i as i32).unwrap()).collect();
        let (mut parent, mut anchor, mut centre) = ([None; BODIES], [[0.0f32; 3]; BODIES], [[0.0f32; 3]; BODIES]);
        for i in 0..BODIES {
            let mut at = bones[bone_of[i]].parent;
            while at >= 0 {
                let p = &bones[at as usize];
                if p.physics >= 0 {
                    parent[i] = Some(p.physics as usize);
                    anchor[i] = qrot(qconj(qnorm(p.rot)), sub(bones[bone_of[i]].pos, p.pos));
                    break;
                }
                at = p.parent;
            }
        }
        // A body's centre of mass: halfway to its first child body, or a little along its own length.
        for i in 0..BODIES {
            let b = &bones[bone_of[i]];
            let to = match (0..BODIES).find(|&c| parent[c] == Some(i)) {
                Some(c) => scale(sub(bones[bone_of[c]].pos, b.pos), 0.5),
                None => [0.0, 0.0, if i == 3 { 0.06 } else { -0.03 }],
            };
            centre[i] = qrot(qconj(qnorm(b.rot)), to);
        }
        let mut radius = [0.07f32; BODIES];
        (radius[0], radius[1], radius[2], radius[3]) = (0.11, 0.11, 0.12, 0.10);
        for i in [7usize, 11, 14, 17] {
            radius[i] = 0.05;
        }
        let mut game = Game {
            pos: frames.iter().map(|f| f.0).collect(),
            rot: frames.iter().map(|f| f.1).collect(),
            vel: vec![[0.0; 3]; BODIES],
            spin: vec![[0.0; 3]; BODIES],
            mass,
            inertia: mass.map(|m| m * 0.012),
            centre,
            parent,
            anchor,
            radius,
            floor: 0.0,
            wall: None,
            held: None,
        };
        // Its floor: where the feet's spheres stand as the body was put.
        game.floor = game.com(14)[2] - game.radius[14];
        game
    }
    fn com(&self, i: usize) -> V3 {
        add(self.pos[i], qrot(self.rot[i], self.centre[i]))
    }
    fn seen(&self) -> Vec<Seen> {
        (0..BODIES).map(|i| Seen { pos: self.pos[i], rot: self.rot[i], vel: self.vel[i], spin: self.spin[i] }).collect()
    }
    fn apply(&mut self, told: &[[f32; 7]; BODIES]) {
        for i in 0..BODIES {
            assert_eq!(told[i][6], 0.0, "body {i} had no word");
            self.vel[i] = [told[i][0], told[i][1], told[i][2]];
            self.spin[i] = qrot(self.rot[i], [told[i][3], told[i][4], told[i][5]]);
        }
    }
    /// How far apart the worst joint is.
    fn apart(&self) -> f32 {
        (0..BODIES).filter_map(|i| self.parent[i].map(|p| length(sub(add(self.pos[p], qrot(self.rot[p], self.anchor[i])), self.pos[i])))).fold(0.0, f32::max)
    }
    fn energy(&self) -> f32 {
        (0..BODIES).map(|i| 0.5 * self.mass[i] * dot(self.vel[i], self.vel[i]) + 0.5 * self.inertia[i] * dot(self.spin[i], self.spin[i])).sum()
    }
    fn lowest(&self) -> f32 {
        (0..BODIES).map(|i| self.com(i)[2] - self.radius[i] - self.floor).fold(f32::MAX, f32::min)
    }
    fn step(&mut self, dt: f32) {
        if let Some((k, at)) = self.held {
            self.vel[k] = scale(sub(at, self.com(k)), 1.0 / dt);
            self.spin[k] = [0.0; 3];
        }
        let free = |held: Option<(usize, V3)>, i: usize, m: f32| if held.is_some_and(|h| h.0 == i) { 0.0 } else { 1.0 / m };
        for _ in 0..4 {
            for i in 0..BODIES {
                let Some(p) = self.parent[i] else { continue };
                let (joint, end) = (add(self.pos[p], qrot(self.rot[p], self.anchor[i])), self.pos[i]);
                let (rp, rc) = (sub(joint, self.com(p)), sub(end, self.com(i)));
                let gap = add(sub(add(self.vel[i], cross(self.spin[i], rc)), add(self.vel[p], cross(self.spin[p], rp))), scale(sub(end, joint), 0.2 / dt));
                let (mp, mc) = (free(self.held, p, self.mass[p]), free(self.held, i, self.mass[i]));
                let (ip, ic) = (free(self.held, p, self.inertia[p]), free(self.held, i, self.inertia[i]));
                let mut k = [[0.0f32; 3]; 3];
                for r in 0..3 {
                    for c in 0..3 {
                        let d = if r == c { 1.0 } else { 0.0 };
                        k[r][c] = (mp + mc) * d + ip * (dot(rp, rp) * d - rp[r] * rp[c]) + ic * (dot(rc, rc) * d - rc[r] * rc[c]);
                    }
                }
                let inv = inv3(k);
                let j = scale([dot(inv[0], gap), dot(inv[1], gap), dot(inv[2], gap)], -1.0);
                self.vel[i] = add(self.vel[i], scale(j, mc));
                self.spin[i] = add(self.spin[i], scale(cross(rc, j), ic));
                self.vel[p] = sub(self.vel[p], scale(j, mp));
                self.spin[p] = sub(self.spin[p], scale(cross(rp, j), ip));
            }
            for i in (0..BODIES).filter(|&i| !self.held.is_some_and(|h| h.0 == i)) {
                let gap = self.com(i)[2] - self.radius[i] - self.floor;
                let least = (-gap / dt).min(if gap < 0.0 { -gap * 0.2 / dt } else { f32::MAX });
                if self.vel[i][2] < least {
                    let took = least - self.vel[i][2];
                    self.vel[i][2] = least;
                    let along = [self.vel[i][0], self.vel[i][1], 0.0];
                    let l = length(along);
                    if l > 1e-6 {
                        self.vel[i] = sub(self.vel[i], scale(along, (0.8 * took).min(l) / l));
                    }
                }
                if let Some(x) = self.wall {
                    let gap = x - (self.com(i)[0] + self.radius[i]);
                    if self.vel[i][0] > gap / dt {
                        self.vel[i][0] = (gap / dt).max(0.0).min(self.vel[i][0]);
                    }
                }
            }
        }
        for i in 0..BODIES {
            let c = add(self.com(i), scale(self.vel[i], dt));
            self.rot[i] = turned(self.rot[i], scale(self.spin[i], dt));
            self.pos[i] = sub(c, qrot(self.rot[i], self.centre[i]));
        }
    }
}

const TICK: f32 = 0.015;

/// One tick with what the Lua side passes (active_drive.lua's D.*, in the module's units).
fn tick(engine: &mut Engine, actor: u32, game: &mut Game) {
    engine.sync(actor, game.seen(), 1.0, 0.05 * INCH, 0.5f32.to_radians(), 0.02 * INCH, 0.1f32.to_radians()).expect("sync");
    engine.step(TICK);
    assert!(engine.broken(actor).is_none(), "{:?}", engine.broken(actor));
    let told = engine.lead(actor, TICK, None, 1200.0 * INCH, 2400f32.to_radians(), 30.0 * INCH, 360f32.to_radians()).expect("lead");
    game.apply(&told);
    game.step(TICK);
}

/// Runs for `seconds`; returns the most energy the game's bodies had and the furthest a joint came apart.
fn run(engine: &mut Engine, actor: u32, game: &mut Game, seconds: f32) -> (f32, f32) {
    let (mut energy, mut apart) = (0.0f32, 0.0f32);
    for _ in 0..(seconds / TICK).round() as usize {
        tick(engine, actor, game);
        energy = energy.max(game.energy());
        apart = apart.max(game.apart());
    }
    (energy, apart)
}

struct Trial {
    engine: Engine,
    body: u32,
    bones: Vec<Bone>,
    at: V3,
}

impl Trial {
    fn new() -> Trial {
        let mut engine = Engine::open(None).expect("the engine");
        let bones = skeleton();
        let (body, _, _, low) = engine.create_body(bones.clone(), BodyOptions::default()).expect("the body");
        Trial { engine, body, bones, at: [3.0, -2.0, -low] }
    }
    /// A hosted actor standing on the engine's floor, and the game's bodies of it with the game's floor `over`
    /// metres over where their feet stand.
    fn actor(&mut self, over: f32) -> (u32, Game, V3) {
        let start = standing(&self.bones, self.at);
        let actor = self.engine.spawn(self.body, &start, None, 0.3).unwrap();
        self.engine.set_world(actor, Some([self.at[0], self.at[1], 0.0, 50.0]), None).unwrap();
        self.engine.balance(actor, None).unwrap();
        let mut game = Game::new(&self.bones, &start, self.engine.masses(self.body).unwrap());
        game.floor += over;
        self.engine.set_centres(actor, game.centre).unwrap();
        self.engine.host(actor, true).unwrap();
        (actor, game, start[0].0)
    }
    fn state(&self, actor: u32) -> (bool, bool) {
        let s = self.engine.state(actor, 2.0).unwrap();
        (s[0] > 0.0, s[1] > 0.0)
    }
}

/// One tick of a body that is led to a pose that is not the engine's physics (a get-up's clip, a fresh agent's
/// stance): the engine moves by itself and only looks at the game's bodies, which follow at the slower pace.
fn follow(engine: &mut Engine, actor: u32, game: &mut Game) -> f32 {
    let (_, _, far) = engine.sync(actor, game.seen(), 0.0, 0.05 * INCH, 0.5f32.to_radians(), 0.02 * INCH, 0.1f32.to_radians()).expect("sync");
    engine.step(TICK);
    assert!(engine.broken(actor).is_none(), "{:?}", engine.broken(actor));
    let told = engine.lead(actor, TICK, None, 260.0 * INCH, 520f32.to_radians(), 30.0 * INCH, 360f32.to_radians()).expect("lead");
    game.apply(&told);
    game.step(TICK);
    far
}

fn along(a: V3, b: V3) -> f32 {
    ((a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2)).sqrt()
}

#[test]
fn a_hosted_body_stands_and_keeps_its_balance_when_shot() {
    let mut t = Trial::new();
    let (actor, mut game, start) = t.actor(0.0);
    let (_, apart) = run(&mut t.engine, actor, &mut game, 6.0);
    assert_eq!(t.state(actor), (true, false), "it stands");
    assert!(along(game.pos[0], start) < 0.15 && (game.pos[0][2] - start[2]).abs() < 0.06, "where it stood: {:?} from {start:?}", game.pos[0]);
    assert!(game.energy() < 1.0 && apart < 0.04, "at rest, its joints together: {} J, {apart} m", game.energy());
    let at = t.at;
    t.engine.shot(actor, [at[0] - 2.0, at[1], 1.2], [1.0, 0.0, 0.0], 150.0, 60.0, "*", 0.0).unwrap();
    let (energy, apart) = run(&mut t.engine, actor, &mut game, 6.0);
    assert_eq!(t.state(actor), (true, false), "a shot of 60 N s is staggered off");
    assert!(energy > 0.5, "and it was a shot: {energy} J");
    assert!(along(game.pos[0], start) < 0.8 && game.energy() < 1.0 && apart < 0.04, "{:?}, {} J, {apart} m", game.pos[0], game.energy());
}

#[test]
fn a_hosted_body_that_falls_comes_to_rest() {
    let mut t = Trial::new();
    for push in [200.0f32, 420.0] {
        let (actor, mut game, _) = t.actor(0.0);
        run(&mut t.engine, actor, &mut game, 1.0);
        let chest = game.com(2);
        t.engine.push(actor, chest, [push, 0.0, 0.0]).unwrap();
        run(&mut t.engine, actor, &mut game, 6.0);
        assert!(t.state(actor).1, "pushed {push} N s, it fell");
        let lay = game.pos[0];
        // Six seconds on it has not been thrown about again, and it lies where it lay.
        let (energy, apart) = run(&mut t.engine, actor, &mut game, 6.0);
        assert!(energy < 25.0, "pushed {push} N s, it lies: {energy} J at most in its last six seconds");
        assert!(along(game.pos[0], lay) < 0.4 && (game.pos[0][2] - lay[2]).abs() < 0.1, "pushed {push} N s, it stays: {:?} from {lay:?}", game.pos[0]);
        assert!(apart < 0.06 && game.lowest() > -0.01, "its joints together and over the floor: {apart} m, {} m", game.lowest());
        t.engine.destroy(actor);
    }
}

#[test]
fn a_hosted_body_is_seated_on_a_floor_the_game_has_higher() {
    let mut t = Trial::new();
    for over in [0.01f32, 0.03] {
        let (actor, mut game, _) = t.actor(over);
        run(&mut t.engine, actor, &mut game, 3.0);
        let (seat, ..) = t.engine.seated(actor).unwrap();
        assert!(seat >= over && seat <= over + 0.03, "the game's floor {over} m over the engine's: the body is seated {seat} m lower");
        let was = game.pos[0];
        let (energy, _) = run(&mut t.engine, actor, &mut game, 5.0);
        assert_eq!(t.state(actor), (true, false));
        assert!(along(game.pos[0], was) < 0.05 && energy < 0.5, "and stands still: {:?} from {was:?}, {energy} J", game.pos[0]);
        assert!(game.lowest().abs() < 0.005, "on the game's floor: {} m", game.lowest());
        t.engine.destroy(actor);
    }
    // The engine's ground over the game's floor: nothing to seat, the feet stand that much over the floor.
    let (actor, mut game, start) = t.actor(-0.04);
    run(&mut t.engine, actor, &mut game, 2.0);
    let (energy, _) = run(&mut t.engine, actor, &mut game, 4.0);
    assert_eq!(t.engine.seated(actor).unwrap().0, 0.0);
    assert!(along(game.pos[0], start) < 0.06 && energy < 0.5 && game.lowest() > 0.02, "{:?}, {energy} J, {} m", game.pos[0], game.lowest());
}

#[test]
fn a_hosted_body_keeps_to_a_wall_and_a_hand_of_the_games() {
    let mut t = Trial::new();
    // A wall only the game knows, 35 cm ahead: pushed at it, no body passes it.
    let (actor, mut game, _) = t.actor(0.0);
    game.wall = Some(t.at[0] + 0.35);
    run(&mut t.engine, actor, &mut game, 1.0);
    let chest = game.com(2);
    t.engine.push(actor, chest, [150.0, 0.0, 0.0]).unwrap();
    let mut ahead = f32::MIN;
    for _ in 0..(5.0 / TICK) as usize {
        tick(&mut t.engine, actor, &mut game);
        ahead = (0..BODIES).map(|i| game.com(i)[0] + game.radius[i]).fold(ahead, f32::max);
    }
    assert!(ahead <= t.at[0] + 0.3505 && ahead > t.at[0] + 0.25, "it met the wall and stayed before it: {}", ahead - t.at[0]);
    assert!(game.energy() < 3.0 && game.apart() < 0.05, "{} J, {} m", game.energy(), game.apart());
    t.engine.destroy(actor);
    // Held by the chest and lifted 60 cm in two seconds, then let go: it hangs in one piece and comes down.
    let (actor, mut game, _) = t.actor(0.0);
    run(&mut t.engine, actor, &mut game, 1.0);
    let grip = game.com(2);
    let (mut energy, mut apart) = (0.0f32, 0.0f32);
    for n in 0..(4.0 / TICK) as usize {
        let up = (n as f32 * TICK / 2.0).clamp(0.0, 1.0) * 0.6;
        game.held = Some((2, [grip[0], grip[1], grip[2] + up]));
        tick(&mut t.engine, actor, &mut game);
        energy = energy.max(game.energy());
        apart = apart.max(game.apart());
    }
    assert!((game.com(2)[2] - grip[2] - 0.6).abs() < 0.01 && game.lowest() > 0.3, "it hangs: chest {} up, lowest {}", game.com(2)[2] - grip[2], game.lowest());
    assert!(energy < 40.0 && apart < 0.06, "in one piece: {energy} J, {apart} m");
    game.held = None;
    let (_, apart) = run(&mut t.engine, actor, &mut game, 6.0);
    // (It lies on the engine's ground: the engine's shapes are thicker than this game's.)
    assert!(game.energy() < 3.0 && apart < 0.06 && game.lowest() < 0.12 && game.lowest() > -0.01, "let go, it comes down and rests: {} J, {apart} m, {} m", game.energy(), game.lowest());
}

#[test]
fn a_hosted_body_that_fell_gets_up() {
    let mut t = Trial::new();
    let (actor, mut game, start) = t.actor(0.0);
    run(&mut t.engine, actor, &mut game, 1.0);
    let chest = game.com(2);
    t.engine.push(actor, chest, [420.0, 0.0, 0.0]).unwrap();
    run(&mut t.engine, actor, &mut game, 5.0);
    assert!(t.state(actor).1 && game.pos[0][2] < start[2] - 0.5, "it lies: hips {}", game.pos[0][2] - start[2]);
    // The clip, from how the game has it lying: the engine holds every part on it, the game's bodies are led there
    // through their joints.
    let lying: Vec<Frame> = (0..BODIES).map(|i| (game.pos[i], game.rot[i])).collect();
    let (seconds, _) = t.engine.get_up(actor, Some(&lying)).expect("the get-up");
    assert!(!t.engine.hosted(actor), "a get-up is the engine's own motion");
    let (mut apart, mut behind) = (0.0f32, 0.0f32);
    for n in 0..((seconds + 0.3) / TICK) as usize {
        let far = follow(&mut t.engine, actor, &mut game);
        apart = apart.max(game.apart());
        if n as f32 * TICK > 1.0 {
            behind = behind.max(far);
        }
    }
    assert_eq!(t.engine.state(actor, 2.0).unwrap()[34], 2.0, "the clip is over");
    assert!(apart < 0.06 && behind < 0.2 && game.lowest() > -0.01, "led there in one piece, over the floor: {apart} m apart, {behind} m behind, {} m", game.lowest());
    assert!(game.pos[0][2] > start[2] - 0.25, "its hips are up: {}", game.pos[0][2] - start[2]);
    // A fresh agent standing where it hangs, the bodies led to its stance for a moment, then the game's again.
    let hips = game.pos[0];
    let stand = standing(&t.bones, [hips[0] - t.bones[0].pos[0], hips[1] - t.bones[0].pos[1], t.at[2]]);
    t.engine.renew(actor, 0.4, Some(&stand)).unwrap();
    t.engine.balance(actor, None).unwrap();
    for _ in 0..(0.4 / TICK) as usize {
        follow(&mut t.engine, actor, &mut game);
    }
    t.engine.host(actor, true).unwrap();
    let (energy, apart) = run(&mut t.engine, actor, &mut game, 5.0);
    assert_eq!(t.state(actor), (true, false), "on its feet and it keeps its balance");
    assert!((game.pos[0][2] - start[2]).abs() < 0.08 && game.energy() < 1.5 && apart < 0.06, "standing: hips {}, {} J ({energy} at most), {apart} m", game.pos[0][2] - start[2], game.energy());
}
