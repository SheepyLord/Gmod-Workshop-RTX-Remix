// The same jointed host drives the bridge regressions and the matched controller trials.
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
    beam: Option<Beam>,
}

/// The physics gun's hold on one body, as active_drive.lua's D.After puts it on after the engine's word: the body is
/// given the velocity that takes a point of it (`at`, in its own frame) to the beam's end (`to`), HOLD_RATE of the
/// way a second and no faster than `most`, and keeps HOLD_SPIN of its spin. The body stays one of the game's: its
/// joints draw the others along and are drawn on by them.
#[derive(Clone, Copy)]
struct Beam {
    body: usize,
    at: V3,
    to: V3,
    most: f32,
}
const HOLD_RATE: f32 = 14.0;
const HOLD_SPIN: f32 = 0.5;

/// Tangent plane under a sphere's centre. Velocity is at the support point in world m/s.
#[derive(Clone, Copy)]
struct Surface {
    height: f32,
    normal: V3,
    velocity: V3,
    friction: f32,
}

impl Surface {
    fn flat(height: f32) -> Self {
        Self { height, normal: [0.0, 0.0, 1.0], velocity: [0.0; 3], friction: 0.8 }
    }

    fn gap(self, centre: V3, radius: f32) -> f32 {
        if self.normal[2] == 1.0 {
            // Keep the order of operations of the standing regressions.
            centre[2] - radius - self.height
        } else {
            (centre[2] - self.height) * self.normal[2] - radius
        }
    }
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
            beam: None,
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
    /// Where the point the beam has is now.
    fn beamed(&self) -> V3 {
        let b = self.beam.expect("a beam");
        add(self.pos[b.body], qrot(self.rot[b.body], b.at))
    }
    fn step(&mut self, dt: f32) {
        let floor = Surface::flat(self.floor);
        self.step_on(dt, |_| floor);
    }
    fn step_on(&mut self, dt: f32, surface: impl Fn(V3) -> Surface) {
        if let Some(b) = self.beam {
            let v = capped(scale(sub(b.to, self.beamed()), HOLD_RATE), b.most);
            self.vel[b.body] = v;
            self.spin[b.body] = scale(self.spin[b.body], HOLD_SPIN);
        }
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
                let centre = self.com(i);
                let floor = surface(centre);
                let gap = floor.gap(centre, self.radius[i]);
                let least = (-gap / dt).min(if gap < 0.0 { -gap * 0.2 / dt } else { f32::MAX });
                // The normal impulse supplies the friction budget in the surface frame.
                let relative = sub(self.vel[i], floor.velocity);
                let normal = dot(relative, floor.normal);
                if normal < least {
                    let took = least - normal;
                    let along = sub(relative, scale(floor.normal, normal));
                    self.vel[i] = add(floor.velocity, add(along, scale(floor.normal, least)));
                    let l = length(along);
                    if l > 1e-6 {
                        self.vel[i] = sub(self.vel[i], scale(along, (floor.friction * took).min(l) / l));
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
