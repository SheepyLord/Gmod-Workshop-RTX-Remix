// The life layer (native/life.hpp) over a carrier's pose: whatever Lua says and however the time runs, every bone, weight and
// colour stays inside what a body can do; switched off it leaves nothing behind; at rest it wakes no hair and is drawn no
// oftener than an eye can tell; an error ends it and nothing else.
// Usage: mmdhl_life_tests <model.pmx>...   (models without a face; one with a face of known measures is made here)
#include "hands/system.hpp"
#include "runtime.hpp"
#include "rig.hpp"
#include "life.hpp"
#include "secondary.hpp"
#include "skin_stream.hpp"
#include "jobs.hpp"
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <iostream>
#include "face_fixture.hpp"
#include "wide_main.hpp"
using namespace mmd;
using namespace mmd::life;
using How = mmd::life::Body;    // the model has a Body too
namespace {
int checks = 0;
void check(bool ok, const std::string& what) { if (!ok) throw std::runtime_error(what); ++checks; }
struct Random { uint32_t seed = 1; float operator()() { seed = seed * 1664525u + 1013904223u; return float(seed >> 8) / float(1u << 24); } float operator()(float a, float b) { return a + (b - a) * (*this)(); } unsigned below(unsigned n) { return unsigned((*this)() * float(n)) % n; } };
bool finite(const btTransform& t) { bool ok = std::isfinite(t.getOrigin().length2()); for (int r = 0; r < 3; ++r) ok &= std::isfinite(t.getBasis()[r].length2()) && std::fabs(t.getBasis()[r].length() - 1) < 1e-3f; return ok; }
float degrees(const btMatrix3x3& a, const btMatrix3x3& b) { btQuaternion p, q; a.getRotation(p); b.getRotation(q); return 2 * std::acos(std::min(1.f, std::fabs(p.normalized().dot(q.normalized())))) * SIMD_DEGS_PER_RAD; }
bool same(const std::vector<btTransform>& a, const std::vector<btTransform>& b) { return a.size() == b.size() && !std::memcmp(a.data(), b.data(), a.size() * sizeof(btTransform)); }

// What no call tells: the wants she wears, and the lids one hit hands to the next. An explicit instantiation may name them.
const Wants& worn(const InstanceLife&);
float heldLids(const InstanceLife&);
template <Wants InstanceLife::*Worn, float InstanceLife::*Lids> struct Inside {
    friend const Wants& worn(const InstanceLife& l) { return l.*Worn; }
    friend float heldLids(const InstanceLife& l) { return l.*Lids; }
};
template struct Inside<&InstanceLife::worn_, &InstanceLife::actBlink_>;

// A character that stands (or lies) where it is put, shown at `rate` pictures a second.
float chance_(int k) { return float((unsigned(k) * 2654435761u >> 16) & 1023) / 511.5f - 1; }
struct Stage {
    World host; std::shared_ptr<Model> model; Instance* p = nullptr; std::vector<btTransform> pose; double time = 1; uint64_t frame = 0; bool lived = true;
    explicit Stage(std::shared_ptr<Model> m, uint32_t seed = 7, bool life = true) : model(std::move(m)) {
        host.streamedSkinning = true;
        p = &host.get(host.create(model, {{"backend", "source"}, {"presentationDriven", true}, {"secondaryCollision", 0}})); p->secondary.reset();
        for (const auto& b : p->sourceRig->bones) pose.push_back(b.rest);
        shared() = Frame{}; if (life) p->life = std::make_unique<InstanceLife>(*p, seed);
    }
    InstanceLife& life() { return *p->life; }
    void show(double dt = 1 / 120.) {
        time += dt; p->submitPresentationPose(pose, time, ++frame);
        if (p->life) p->life->step(*p, shared());
        p->evaluate(false); p->evaluate(true); p->poseDirty = true; p->publish(time);
    }
    void run(double seconds, double dt = 1 / 120.) { for (double t = 0; t < seconds; t += dt) show(dt); }
    void swing(int bone, const btQuaternion& turn) {
        const auto& parent = p->life->anatomy().parent; const btVector3 o = pose[size_t(bone)].getOrigin();
        for (size_t i = size_t(bone); i < pose.size(); ++i) { int up = int(i); while (up >= 0 && up != bone) up = parent[size_t(up)]; if (up >= 0) pose[i] = btTransform(turn * pose[i].getRotation(), o + quatRotate(turn, pose[i].getOrigin() - o)); }
    }
    // The arms down, as people have them: at rest a carrier holds them out.
    void hang() {
        const auto& a = p->life->anatomy();
        for (int q = 0; q < 2; ++q) swing(a.bones.upperArm[q], shortestArcQuat((pose[size_t(a.bones.forearm[q])].getOrigin() - pose[size_t(a.bones.upperArm[q])].getOrigin()).normalized(), (a.up * -1 + a.left * (q ? -.22f : .22f)).normalized()));
    }
    btMatrix3x3 body(int bone, const std::vector<btTransform>& at) const { return at[size_t(bone)].getBasis() * p->sourceRig->bones[size_t(bone)].rest.getBasis().transpose(); }
};
}
int wmain(int argc, wchar_t** argv) { try {
    if (argc < 2) throw std::runtime_error("Usage: mmdhl_life_tests <model.pmx>...");
    {
        FaceFixture crafted; for (int l = 0; l < 6; ++l) { FaceFixture::Group g{l ? "g" + std::to_string(l) : std::string("涙"), {}}; for (int k = 0; k < 128; ++k) g.of.push_back({l < 5 ? l + 1 : -1, .01f}); crafted.groups.push_back(g); }
        const auto m = parse(crafted.bytes()); const auto began = std::chrono::steady_clock::now(); const auto face = faceOf(*m); const double took = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - began).count();
        std::cout << "a crafted lattice of expressions is measured in " << took << " ms\n"; check(took < 1000 && !face->has(KeyTears) && face->has(KeyBlink), "a crafted lattice of expressions takes " + std::to_string(took) + " ms, or takes the others with it");
    }
    for (const char* n : {"living", "limp", "driven", "dead", "dance", "posed", "out"}) check(bodyNamed(n) && nameOf(*bodyNamed(n)) == n, "a body's name does not lead to it");
    check(moodNamed("fading") == Fading && moodNamed("held") == Held && eventNamed("press") == Event::Press && eventNamed("gulp") == Event::Gulp && eventNamed("drop") == Event::Drop, "a new word has no meaning");
    check(!bodyNamed("") && !moodNamed("Pain") && !eventNamed("hits") && moodNamed("awake") == Awake && voiceNamed("voice") == Voice::Speech && gripNamed("support") == Grip::Support, "a word that is no name has a meaning");
    { Settings s; check(s.set("feeling", 150) && s.feeling == 1.5f && s.set("resting", 99) && s.resting == 32 && s.set("on", -3) && s.on == 0 && !s.set("speed", 1), "a setting leaves its range");
      check(s.set("breath", 150) && s.breath == 1.5f && s.set("breath", 999) && s.breath == 2 && s.set("breath", -1) && s.breath == 0, "the size of a breath is not a percentage from 0 to 200"); }
    // Active ragdoll preferences reach the current owner. Every choice must affect
    // a measured channel, including on a fallback model without an authored jaw.
    {
        const auto model = parse(FaceFixture{}.bytes());
        Settings p;
        check(p.set("hit_refresh", 5000) && p.refresh == 1.5f && p.set("hit_extend", -23) && !p.extend &&
              p.set("face_pain", 50) && p.pain == .5f && p.set("eye_moveback", -1) && p.moveBack == -.25f &&
              !p.set("eye_speed", std::numeric_limits<double>::quiet_NaN()), "recovery setting ranges");
        constexpr const char* styles[] = {"wince", "grit", "gasp", "shout"};
        std::array<std::array<float, KeyCount>, 4> poses{};
        for (int k = 0; k < 4; ++k) {
            Stage s(model, 391); auto& l = s.life();
            check(shared().settings.set("face_hit_style", k + 1), "unknown forced hit style");
            s.run(.38); l.happen(Event::Hit, .7f, nullptr, 3, 29); s.run(.19);
            const auto first = l.info(true).at("acts").at(0);
            check(first.at("selected") == styles[k] && first.at("style") == k, "forced hit replaced by dynamic");
            poses[size_t(k)] = l.shown();
            for (int j = 0; j < k; ++j) check(poses[size_t(j)] != poses[size_t(k)], "hit choices produced identical morphs");
            s.run(.24); l.happen(Event::Hit, .84f, nullptr, 3, 44); s.show();
            const auto next = l.info(true).at("acts").at(0);
            check(next.at("age") > .4f && next.at("merged") == 1 && next.at("strength") > first.at("strength"),
                  "a burst restarted its first frame");
            s.run(.62); l.happen(Event::Hit, .71f, nullptr, 3, 9); s.show();
            check(l.info(true).at("acts").at(0).at("age") < .02f, "a fresh hit was folded into a previous look");
        }
        {
            Stage s(model, 43); auto& l = s.life(); s.show();
            l.setProfile(3, 1, 1); shared().settings.set("face_hit_style", 1);
            shared().settings.set("hit_hold", 0); shared().settings.set("hit_extend", 180);
            l.happen(Event::Hit, .7f, nullptr, 3, 4);
            const auto first = l.info(true).at("acts").at(0);
            check(first.at("selected") == "gasp", "model hit style lost to default");
            for (int i = 0; i < 4; ++i) { s.run(.075); l.happen(Event::Hit, .51f, nullptr, 3, 4 + i); }
            const float duration = first.at("length").get<float>();
            const auto last = l.info(true).at("acts").at(0);
            check(last.at("merged") == 4 && std::fabs(last.at("length").get<float>() - duration - .18f) < .002f,
                  "repeated hits moved the extension deadline");
            shared().settings.set("hit_refresh", 0); shared().settings.set("hit_hold", 2);
            l.happen(Event::Hit, .7f, nullptr, 3, 4);
            const auto fresh = l.info(true).at("acts").at(0);
            check(fresh.at("merged") == 0 && fresh.at("length").get<float>() > duration + 1.99f, "hold and refresh coupled");
            int previous = -1;
            unsigned stylesSeen = 0;
            for (int count = 0; count < 100; ++count) {
                l.setProfile(0, 1, 1); l.happen(Event::Hit, .7f, nullptr, 3, count);
                const auto hit = l.info(true).at("acts").at(0);
                check(hit.at("requested") == 0 && hit.at("style") < 4, "invalid dynamic selection");
                const int style = hit.at("style").get<int>();
                check(style != previous, "dynamic expression repeated despite alternatives");
                previous = style; stylesSeen |= 1u << style;
            }
            check(stylesSeen == 15, "a fitted style was never selected");
        }
        auto effect = [&](const char* name, Mood mood, int stage, float amount) {
            Stage s(model, 223); auto& l = s.life(); l.setProfile(-1, 1, stage);
            // Breathing has a separate control. A startled face can still draw
            // breath through parted lips when its fear expression is muted.
            shared().settings.breath = 0;
            shared().settings.set(name, amount);
            l.setMood(mood, .70f); s.run(.18);
            const auto& w = l.shown();
            return w[KeyWorry] + w[KeyAngry] + w[KeyDown] + w[KeyI] + w[KeyA] + w[KeyCornerDown];
        };
        for (auto [name, mood] : {std::pair{"face_pain", Pain}, {"face_strain", Strain}, {"face_fear", Fear},
                                  {"face_effort", Effort}, {"face_dying", Pain}, {"face_strength", Pain}, {"face", Pain}}) {
            const bool dying = std::string_view(name) == "face_dying";
            const float zero = effect(name, mood, dying ? 2 : 1, 0), full = effect(name, mood, dying ? 2 : 1, 100);
            check(zero < .005f && full > .20f, std::string("no independent expression setting for ") + name + ": off " + std::to_string(zero) + " full " + std::to_string(full));
            if (dying) check(effect(name, mood, 1, 0) > .2f, "last expression also muted the living");
        }
        {
            Stage s(model); auto& l = s.life(); l.setMood(Pain, .71f); s.run(.5);
            auto held = s.p->morphWeights; l.face(held); s.p->morphWeights = held;
            l.setBody(How::Living, PartHands | PartBreath, .3f);
            l.happen(Event::Hit, 1, nullptr, 3, 79);
            for (int i = 0; i < 64; ++i) {
                s.show(); auto actual = held; l.face(actual); check(actual == held, "an impact wrote over a manual snapshot");
            }
            std::fill(s.p->morphWeights.begin(), s.p->morphWeights.end(), 0.f);
            l.setBody(How::Living, PartAll, .3f); s.run(.45);
            check(l.shown()[KeyWorry] + l.shown()[KeyAngry] > .2f, "resume kept the snapshot's anti-flicker timeout");
        }
        // The saved longest recovery and four extra seconds at the crest are
        // independent controls. Holding a pose longer must not prevent release.
        {
            Stage s(model, 17); auto& l = s.life(); s.show();
            shared().settings.set("pain_time", 45); shared().settings.set("hit_hold", 4);
            shared().settings.set("face_hit_style", 1);
            l.happen(Event::Hit, .75f, nullptr, 3, 19); s.run(4.6, 1. / 60);
            check(l.shown()[KeyWorry] > .5f, "long hold lost before the crest ended");
            s.run(7, 1. / 60); check(l.shown()[KeyWorry] > .10f, "long soreness setting disappeared");
            s.run(47, 1. / 60); check(l.shown()[KeyWorry] < .02f, "long soreness never released");
        }
        for (auto body : {How::Out, How::Dead}) {
            Stage s(model, 114); auto& l = s.life();
            l.setBody(body, partsOf(body), .1f); l.setMood(Awake, 0);
            shared().settings.set("passive_face", 0); shared().settings.set("breath", 0);
            s.run(20, 1. / 60);
            const auto hit = [&](float air) {
                l.happen(Event::Hit, .9f, nullptr, l.anatomy().bones.head, 22, air, .5f);
                s.run(.18, 1. / 60);
                return l.info(true);
            };
            const float jaw = l.info().at("gape").get<float>();
            const auto quiet = hit(0);
            check(quiet.at("settling") == 0 && std::fabs(quiet.at("gape").get<float>() - jaw) < .01f,
                  "the passive face opt-out still applied an impact");
            check(hit(.7f).at("gape").get<float>() > jaw + .1f, "muting impact expressions also muted displaced air");
            s.run(2.5); shared().settings.set("passive_face", 1);
            check(hit(0).at("settling").get<float>() > .5f, "a re-enabled face ignored an impact");
            shared().settings.set("passive_face", 0); s.run(1.2, 1. / 60);
            check(l.info().at("settling").get<float>() < .01f, "a muted pose came back after disabling reactions");
        }
        for (float distance : {0.f, 5000.f}) {
            Stage s(model, 15); auto& l = s.life(); shared().eyeKnown = true;
            shared().eye.setValue(distance, 0, 45); s.run(.5);
            l.speak(std::string(90, char(255)), 30, 5, Voice::Cry, 0);
            float last = 0;
            for (int k = 1; k <= 480; ++k) {
                s.show();
                if (l.info().at("mouth") > .01f) last = float(k) / 120.f;
            }
            check(last > 2.78f && last < 3.14f, "a long envelope ended at " + std::to_string(last));
            l.speak(std::string(90, char(255)), 30, 4, Voice::Cry, 2.8f);
            s.run(.42); check(l.info().at("mouth") == 0.f, "a resumed track ignored its starting age");
        }
        {
            Stage s(model, 71); auto& l = s.life(); const auto& a = l.anatomy();
            shared().settings.set("eye_speed", 6); shared().settings.set("head_yaw", 0);
            shared().settings.set("head_pitch", 0); shared().settings.set("body_follow", 0);
            s.show(); InstanceLife::Look look; look.kind = InstanceLife::Look::Point;
            look.point = a.eyes + a.forward * 50 + a.left * 76; look.interest = 1; l.setLook(look);
            float previous = 0;
            for (int k = 0; k < 40; ++k) {
                s.show(); const auto info = l.info(); const float yaw = info.at("eyeYaw").get<float>();
                check(std::fabs(yaw - previous) <= 6.01f / 120 && info.at("yaw") == 0 && info.at("pitch") == 0,
                      "setting a slower gaze made a head jump");
                previous = yaw;
            }
            check(previous > 1.2f, "a moving gaze did not respond");
            l.setBody(How::Dead, partsOf(How::Dead), .1f);
            shared().settings.set("passive_eyes", 2); shared().settings.set("passive_up", 70);
            shared().settings.set("passive_open", 48); s.run(18, 1. / 60);
            check(l.info().at("lids") < .59f && l.info().at("eyePitch") < -.5f && l.info().at("quiet") == true,
                  "manual eye opening did not settle");
            shared().settings.set("passive_eyes", 6); s.run(6, 1. / 60);
            check(l.info().at("lids") > .96f, "a changed lid target did not wake a sleeping face");
        }
    }
    // An interrupted pose carries its current jaw and lid through the next
    // attack. Even a stall longer than a second leaves the event on its clock.
    {
        Stage s(parse(FaceFixture{}.bytes()), 31); auto& l = s.life();
        s.run(.25); l.setProfile(4, 1, 1);
        l.happen(Event::Hit, .92f, nullptr, l.anatomy().bones.hand[1], 8);
        s.run(.22);
        const float jaw = l.shown()[KeyA], lid = l.info().at("lids").get<float>();
        check(jaw > .3f && lid > .5f && l.info(true).at("acts").at(0).at("side") < 0, "right hit setup");
        l.setProfile(2, 1, 1);
        l.happen(Event::Hit, .7f, nullptr, l.anatomy().bones.forearm[0], 34);
        s.show(1. / 60);
        const auto changed = l.info(true);
        check(l.shown()[KeyA] > .92f * jaw && changed.at("lids").get<float>() > .85f * lid &&
              changed.at("acts").at(0).at("side") > 0, "replacement cleared a visible face");
        s.show(.41);
        check(l.shown()[KeyI] > l.shown()[KeyA] && l.info(true).at("acts").at(0).at("age") > .42f,
              "a long frame delayed a new clench");
        s.show(1.21);
        check(l.info(true).at("acts").at(0).at("age") > 1.62f, "a short absence discarded a live expression");
        s.show(12);
        check(l.info().at("acts").empty(), "expired expression waited for a viewer");
    }
    // One hit breaks into another: the look goes over in the same 0.14 s at every frame rate, the lids keep what they have at
    // any strength of expression, and a second hit in the same frame takes nothing away.
    {
        const auto model = parse(FaceFixture{}.bytes());
        const auto strike = [](InstanceLife& l, int style, float strength = 1) { l.setProfile(style, strength, 1); l.happen(Event::Hit, .9f, nullptr, 3, 8); };
        const auto lids = [](const InstanceLife& l) { return l.info().at("lids").get<float>(); };
        using Look = std::array<float, 7>;                       // how a cry is shaped, and what the lids hold
        constexpr const char* names[] = {"wince", "clench", "round mouth", "left squint", "right squint", "left smile", "right smile"};
        const auto look = [](const Wants& w) { return Look{w.wince, w.grit, w.rounded, w.l[WantShut], w.r[WantShut], w.l[WantSmile], w.r[WantSmile]}; };
        for (auto [first, next] : {std::pair{1, 3}, {2, 3}, {3, 2}, {4, 3}}) {
            std::array<std::array<Look, 5>, 2> seen{};
            for (int fast = 0; fast < 2; ++fast) {
                const int rate = fast ? 240 : 30;
                Stage s(model, 31); auto& l = s.life(); s.run(.25);
                strike(l, first); s.run(.5); seen[fast][0] = look(worn(l)); strike(l, next);
                for (int k = 1; k <= rate * 4 / 30; ++k) { s.show(1. / rate); if (k * 30 % rate == 0) seen[fast][k * 30 / rate] = look(worn(l)); }
            }
            for (size_t k = 0; k < 5; ++k) for (size_t c = 0; c < 7; ++c)
                check(std::fabs(seen[0][k][c] - seen[1][k][c]) < .002f, std::string(names[c]) + " from hit style " + std::to_string(first) + " to " + std::to_string(next) + " after " +
                      std::to_string(k) + "/30 s: " + std::to_string(seen[0][k][c]) + " at 30 pictures a second, " + std::to_string(seen[1][k][c]) + " at 240");
            // 0.067 s of 0.14: smooth(.476) = .464 of the way.
            if (first < 4) check(std::fabs(seen[1][2][first - 1] - .536f * seen[1][0][first - 1]) < .01f, "the last articulation went before the new one came");
        }
        {
            Stage s(model, 31); auto& l = s.life(); s.run(.25);
            strike(l, 4, .5f); s.run(.22); const float was = lids(l), held = heldLids(l);
            strike(l, 2, .5f); s.show(1. / 240);
            check(was > .5f && lids(l) > .95f * was, "at half strength the next hit opened the lids from " + std::to_string(was) + " to " + std::to_string(lids(l)));
            check(held > .99f && heldLids(l) > .99f * held, "the strength of her expressions is already in the lids a hit hands on");
        }
        {
            Stage s(model, 31); auto& l = s.life(); shared().settings.set("hit_refresh", 0); s.run(.25);
            strike(l, 4); s.run(.22); const float was = lids(l);
            strike(l, 2); strike(l, 2); s.show(1. / 240);
            check(was > .8f && lids(l) > .95f * was, "the second hit of a frame opened the lids from " + std::to_string(was) + " to " + std::to_string(lids(l)));
        }
        // On a calm face there is nothing to go over from: two hits in one frame strike as fast as one.
        const auto struck = [&](int hits) {
            Stage s(model, 31); auto& l = s.life(); shared().settings.set("hit_refresh", 0); shared().settings.set("breath", 0); s.run(.25);
            while (hits--) strike(l, 2);
            s.run(.05); return worn(l);
        };
        const Wants one = struck(1), two = struck(2);
        check(one.l[WantSmile] > .15f && std::fabs(one.grit - two.grit) < .001f, "two hits in one frame clench slower than one");
        for (size_t k = 0; k < WantCount; ++k) check(std::fabs(one.l[k] - two.l[k]) < .001f && std::fabs(one.r[k] - two.r[k]) < .001f, "two hits in one frame strike slower than one");
    }
    // A model with a single open vowel, as distinct from a mapped slot
    // which the viewer deliberately disabled. Check the displaced lip vertices
    // on the plain fixture and on one whose authored accents close an open jaw.
    for (bool authored : {false, true}) {
        FaceFixture shape; shape.extra = shape.corrective = authored;
        if (authored) shape.painMouth = FaceFixture::PainMouth::Lips;
        auto bytes = shape.bytes();
        if (!authored) for (const char* name : {"い", "お"}) {
            for (size_t i = 4; i + 3 <= bytes.size(); ++i)
                if (!std::memcmp(bytes.data() + i - 4, "\x03\0\0\0", 4) && !std::memcmp(bytes.data() + i, name, 3))
                    std::memcpy(bytes.data() + i, "zzz", 3);
        }
        const auto model = parse(bytes);
        auto mouth = [&](int style, bool prone, bool muted) {
            Stage s(model, 173); auto& l = s.life();
            const auto& a = l.anatomy();
            check(a.has(KeyA) && (authored || (!a.has(KeyI) && !a.has(KeyO))), "mouth fixture channels");
            if (prone) {
                const btQuaternion q(a.left, SIMD_HALF_PI);
                for (auto& t : s.pose) t = btTransform(q * t.getRotation(), quatRotate(q, t.getOrigin()));
            }
            l.setBody(How::Limp, partsOf(How::Limp), .15f);
            l.setProfile(style, 1.f, 2); shared().settings.breath = 0;
            if (muted) check(!l.setMouthMap(*model, {{KeyA, -1}}), "vowel opt-out");
            s.run(.75);
            l.happen(Event::Hit, .82f, nullptr, a.bones.head, 18);
            const auto lower = model->vertexOffsets.at(size_t(a.morph[KeyA])).at(0).vertex;
            float peak = 0;
            for (int tick = 0; tick < 55; ++tick) {
                if (tick == 28) l.speak(std::string(12, char(212)), 30, 19, Voice::Cry, 0);
                s.show();
                auto visible = s.p->morphWeights; l.face(visible);
                float gap = 0;
                for (size_t k = 0; k < model->vertexOffsets.size() && k < visible.size(); ++k)
                    for (const auto& d : model->vertexOffsets[k]) {
                        if (d.vertex == lower) gap -= d.y * visible[k];
                        if (d.vertex == lower + 3) gap += d.y * visible[k];
                    }
                check(gap >= -.0001f && gap < .20f, "lip geometry inverted or exceeded the fixture aperture");
                if (muted) check(!visible.at(size_t(a.morph[KeyA])), "disabled mouth channel returned");
                if (tick < 28) peak = std::max(peak, gap);
            }
            return peak;
        };
        const float free = mouth(4, false, false), supported = mouth(4, true, false);
        check(free > .04f && supported < free * .70f, "downward jaw ignored support");
        for (int style : {1, 2}) {
            const float narrow = mouth(style, false, false);
            // An authored corrective may exactly seal the jaw.
            check((authored || narrow > .001f) && narrow < free, "narrow fallback disappeared or became a shout");
        }
        if (!authored) check(mouth(2, false, true) < .0001f, "borrowed a disabled opening");
    }
    // The same cry must follow the selected articulation on a measured face.
    // A simultaneous sound must not turn a clench or a gasp into the open shout.
    {
        FaceFixture shape; shape.extra = true; shape.painMouth = FaceFixture::PainMouth::Lips;
        const auto model = parse(shape.bytes());
        auto voice = [&](int style, float amplitude, Voice kind = Voice::Cry, float gain = 100.f) {
            Stage s(model, 391); auto& l = s.life();
            shared().settings.set("face_pain", gain);
            l.setProfile(style, 1, 1);
            s.run(.55);
            l.setMood(Pain, .72f);
            l.happen(Event::Hit, .77f, nullptr, 3, 29);
            l.speak(std::string(30, char(int(amplitude * 255.f))), 30, 11, kind, 0);
            s.run(.28);
            return l.shown();
        };
        const auto shout = voice(4, .75f), grit = voice(2, .75f), wince = voice(1, .75f), gasp = voice(3, .75f);
        auto opened = [](const auto& w) { return w[KeyA] + w[KeyO] + w[KeyE]; };
        check(grit[KeyTeeth] > grit[KeyA] && opened(grit) < .55f * opened(shout), "cry erased clench");
        check(gasp[KeyO] > gasp[KeyA] && gasp[KeyO] > shout[KeyO], "cry erased rounded mouth");
        check(wince[KeyAche] > 0 && opened(wince) < opened(shout), "cry erased a wince");
        check(opened(voice(2, .95f)) > opened(voice(2, .12f)) + .03f, "clenched voice stopped moving");
        check(!voice(2, .75f, Voice::Cry, 0.f)[KeyTeeth], "zero pain still affected the cry");
        const auto speech = voice(2, .75f, Voice::Lips);
        check(speech[KeyTeeth] < grit[KeyTeeth], "automatic clench overrode a shaped track");
        shape.extra = false; shape.painMouth = FaceFixture::PainMouth::None;
        {
            Stage s(parse(shape.bytes()), 120); auto& l = s.life();
            l.setProfile(2, 1, 1); s.run(.5); l.happen(Event::Hit, .9f, nullptr, 3, 13);
            l.speak(std::string(60, char(184)), 30, 3, Voice::Cry, 0); s.run(.27);
            const auto w = l.shown();
            check(!l.facial().has(KeyTeeth) && w[KeyI] > w[KeyA], "missing clench lost the narrow fallback");
        }
    }
    // Some lip shapes close a different mouth that opens the jaw. Apply the
    // complementary opening within the same budget, even after local remaps.
    {
        FaceFixture shape; shape.extra = true; shape.corrective = true;
        shape.painMouth = FaceFixture::PainMouth::Lips;
        const auto model = parse(shape.bytes());
        for (int style : {1, 2}) {
            Stage s(model, 391); auto& l = s.life(); l.setProfile(style, 1, 1);
            s.run(.45); l.happen(Event::Hit, .8f, nullptr, 3, 24); s.run(.24);
            bool used = false;
            for (int step = 0; step < 3; ++step) {
                if (step == 1) l.speak(std::string(12, char(213)), 30, 1, Voice::Cry, 0);
                for (int tick = 0; tick < 36; ++tick) {
                    s.show();
                    const auto& w = l.shown();
                    const float signedGap = w[KeyA] + w[KeyO] + .5f * w[KeyI] - .60f * w[KeyTeeth] - .65f * w[KeyAche];
                    check(signedGap >= -.0001f, "a closing lip shape crossed the open jaw");
                    used |= (style == 1 ? w[KeyAche] : w[KeyTeeth]) > .25f;
                    check(w[KeyA] + w[KeyO] + w[KeyI] + w[KeyTeeth] + w[KeyAche] <= 1.0001f, "corrective over budget");
                }
            }
            check(used, "authored clench or wince discarded");
            check(l.info(true).contains("jawSupport"), "missing measured jaw diagnostic");
            check(!l.setMouthMap(*model, {{KeyA, -1}}), "disabling the jaw reference failed");
            s.run(.16);
            check(!l.shown()[KeyA] && l.facial().jawBase == KeyO, "disabled vowel automatically returned");
            const MouthMap narrow{{KeyA, -1}, {KeyO, -1}};
            check(!l.setMouthMap(*model, narrow), "disabling both broad vowels failed");
            s.run(.19);
            check(!l.shown()[KeyA] && !l.shown()[KeyO] && l.facial().jawBase == KeyI,
                  "narrow reference did not keep both broad vowels off");
            check(.5f * l.shown()[KeyI] + .0001f >= .6f * l.shown()[KeyTeeth] + .65f * l.shown()[KeyAche],
                  "narrow reference did not support the jaw");
            check(!l.setMouthMap(*model, {{KeyA, -1}, {KeyO, -1}, {KeyI, -1}, {KeyU, -1}, {KeyE, -1}}),
                  "all opening channels can be turned off");
            s.run(.16);
            check(l.facial().jawBase == KeyCount && !l.info(true).contains("jawSupport"), "old correction survived a remap");
            check(!l.shown()[KeyTeeth] && !l.shown()[KeyAche] && l.facial().omitted[KeyTeeth] == Omission::NeedsOpening &&
                  l.facial().omitted[KeyAche] == Omission::NeedsOpening && l.facial().has(KeyAcheOpen),
                  "lost an independent mouth, or applied an unsupported corrective");
            check(!l.setMouthMap(*model, {}) && l.facial().has(KeyTeeth) && l.facial().has(KeyAche),
                  "restoring a vowel did not restore complementary shapes");
            check(l.anatomy().has(KeyTeeth) && l.anatomy().has(KeyAche), "changed the model's own selectable face");
            const int teeth = l.anatomy().morph[KeyTeeth], ache = l.anatomy().morph[KeyAche];
            check(l.setMouthMap(*model, {{KeyA, teeth}}) == KeyA && l.facial().has(KeyTeeth),
                  "a known closing corrective became an opening vowel");
            MouthMap swapped{{KeyTeeth, ache}, {KeyAche, teeth}};
            check(!l.setMouthMap(*model, swapped) && l.facial().has(KeyTeeth) && l.facial().morph[KeyTeeth] == ache,
                  "compatible swapped roles were rejected");
            for (auto k : {KeyA, KeyI, KeyO, KeyE, KeyU}) swapped.emplace_back(k, -1);
            check(!l.setMouthMap(*model, swapped) && !l.facial().has(KeyTeeth) && !l.facial().has(KeyAche)
                  && l.facial().has(KeyAcheOpen), "swapping slots lost or misapplied the need for an opening");
            check(!l.setMouthMap(*model, {}) && l.facial().jawBase == KeyA, "remapping was not reversible");
        }
    }
    // Distinguish an authored blink, opening, tired lids, small valid graphics
    // and a graphic whose endpoint is well outside the face.
    {
        FaceFixture fixture; fixture.extra = true;
        const auto model = parse(fixture.bytes()); Stage s(model, 22); auto& l = s.life();
        const auto& a = l.anatomy();
        auto id = [&](std::string_view name) {
            return int(std::find(model->morphNames.begin(), model->morphNames.end(), name) - model->morphNames.begin());
        };
        check(a.has(KeyWide) && a.has(KeyWeary) && a.has(KeyAcheCry) && a.has(KeyTeeth), "a useful measured variant was dropped");
        check(a.has(KeyTears) && a.graphic[0] && !a.has(KeySweat), "graphic endpoint did not stay on this face");
        check(l.info(true).at("omitted").at("sweat") == "overlay outside face", "no omission reason");
        const auto ordinary = a.morph[KeyA];
        check(!l.setMouthMap(*model, {{KeyA, id("custom")}}) && l.facial().morph[KeyA] == id("custom"), "local mapping failed");
        check(l.setMouthMap(*model, {{KeyA, id("outside")}}) == KeyA && l.facial().morph[KeyA] == id("custom"), "bad map replaced a valid selection");
        check(l.setMouthMap(*model, {{KeyA, id("custom")}, {KeyO, id("custom")}}) == KeyO, "duplicate assignment was accepted");
        check(!l.setMouthMap(*model, {{KeyA, -1}}) && !l.facial().has(KeyA) && a.has(KeyA), "mapping wrote to shared geometry");
        check(!l.setMouthMap(*model, {}) && l.facial().morph[KeyA] == ordinary, "mapping could not be cleared");
        l.setMood(Tears, 1); s.run(.4); l.happen(Event::Blink, 1, nullptr, -1, 2); s.run(.32);
        check(!l.shown()[KeyTears], "large graphic appeared without an opt-in");
        l.setProfile(-1, 1, 1, true); s.run(.4);
        check(l.shown()[KeyTears] == 1, "selected fitted graphic did not display");
        l.setProfile(-1, 1, 1, false, 2u | (1u << 2) | (1u << 4)); s.run(.3);
        check(l.shown()[KeyTears] == 1 && l.info(true).at("policy").at("effects").at("blush") == 1,
              "switching off blush or sweat also switched off tears");
        l.setProfile(-1, 1, 1, false, 1u | (2u << 2)); s.run(.3);
        check(!l.shown()[KeyTears] && !l.shown()[KeySweat], "a setting bypassed invalid overlay geometry");
        auto manual = s.p->morphWeights;
        manual[size_t(a.morph[KeyTears])] = .68f; l.face(manual);
        check(manual[size_t(a.morph[KeyTears])] == .68f, "the per-model opt-out took a manual choice");
        l.setMood(Tired, .91f); s.run(.20); bool weary = false, wide = false;
        for (int k = 0; k < 140; ++k) {
            if (k == 12) l.happen(Event::Blink, 1, nullptr, -1, 5);
            if (k == 83) l.happen(Event::Startle, 1, nullptr, -1, 3);
            s.show(); const auto& w = l.shown();
            weary |= w[KeyWeary] > .1f; wide |= w[KeyWide] > .01f;
            check(l.info().at("lids") <= 1.02f && !(w[KeyWide] > 0 && w[KeyWeary] > 0), "contradictory lid shapes stacked");
        }
        check(weary && wide, "the measured eyelids were never used");
    }
    // Regressions from an independent run against the packed runtime. Use the
    // measured lip excursion in the fixture, including authored alternatives.
    {
        FaceFixture fixture; fixture.extra = true; fixture.painMouth = FaceFixture::PainMouth::Lips;
        const auto model = parse(fixture.bytes());
        for (bool remap : {false, true}) {
            Stage scene(model, 71); auto& life = scene.life(); shared().settings.set("breath", 0);
            scene.run(.24); life.speak(std::string(60, char(0x1f)), 30, 5, Voice::Lips, 0); scene.run(.5);
            check(life.shown()[KeyA] > .9f, "test did not start with an open vowel");
            if (remap) {
                check(!life.setMouthMap(*model, {{KeyA, -1}}), "a valid omission was refused");
                check(life.shown()[KeyA] == 0, "an omitted vowel retained its previous weight");
            }
            life.hush(); life.setBody(How::Dead, partsOf(How::Dead), .1f);
            life.setMood(Awake, 0); life.setProfile(-1, 1, 4); scene.run(22, 1. / 30);
            const auto version = life.faceVersion();
            for (int k = 0; k < 120; ++k) scene.show(1. / 60);
            check(life.info().at("quiet") == true && life.faceVersion() == version,
                  "an unused mouth mapping kept the face or uploads awake");
        }
        for (int speed : {5, 20, 55, 240}) {
            Stage scene(model, 71); auto& life = scene.life(); auto& p = shared().settings;
            p.set("eye_speed", speed); p.set("eye_horizontal", 1);
            p.set("head_yaw", 0); p.set("head_pitch", 0); p.set("body_follow", 0);
            const auto& a = life.anatomy(); scene.show();
            InstanceLife::Look look; look.kind = InstanceLife::Look::Point;
            look.point = a.eyes + a.forward * 50 + a.left * 76; look.interest = 1; life.setLook(look);
            float yaw = 0; bool shut = false; int blinks = 0;
            for (int k = 0; k < 360; ++k) {
                scene.show(1. / 60);
                const auto info = life.info();
                const bool now = info.at("lids").get<float>() > .6f;
                blinks += now && !shut; shut = now;
                const float next = info.at("eyeYaw").get<float>();
                check(std::fabs(next - yaw) <= float(speed) / 60 + .001f, "eye tracking exceeded the requested speed");
                yaw = next;
            }
            check(yaw > 20 && blinks >= 1 && blinks <= 3, "one target triggered " + std::to_string(blinks) + " blinks");
        }
        for (const char* control : {"face", "face_strength", "face_dying"}) {
            for (int amount : {0, 50, 100}) {
                Stage scene(model, 45); auto& life = scene.life(); auto& p = shared().settings;
                p.set(control, amount); p.set("feeling", 100); p.set("breath", 0); life.setProfile(-1, 1, 2);
                life.setBody(How::Limp, partsOf(How::Limp), .1f);
                life.setMood(Pain, 1); life.setMood(Sad, 1); life.setMood(Awake, .6f); life.setMood(Fading, .39f);
                scene.run(.5);
                const auto& w = life.shown();
                const float voluntary = w[KeyWorry] + w[KeySmile] + w[KeyAche] + w[KeyAcheOpen] + w[KeySorrow];
                check(amount ? voluntary > .1f : voluntary == 0, std::string("a fading face ignored ") + control);
                check(life.info().at("jaw").get<float>() > .02f, "expression strength also controlled passive jaw weight");
            }
        }
        float previous = 0;
        for (int amount : {0, 10, 50, 100}) {
            Stage scene(model, 114); auto& life = scene.life(); auto& p = shared().settings;
            p.set("passive_mouth_min", amount); p.set("passive_mouth_max", amount); p.set("breath", 0);
            life.setBody(How::Dead, partsOf(How::Dead), .1f);
            life.setProfile(-1, 1, 4); life.setMood(Awake, 0); scene.run(18, 1. / 30);
            auto excursion = [&]() {
                const auto& w = life.shown();
                return .10f * (w[KeyA] + w[KeyO]) + .065f * w[KeyAche] + .104f * w[KeyAcheOpen];
            };
            const float rest = excursion(), oldLid = life.info().at("lids").get<float>();
            life.happen(Event::Hit, 1, nullptr, life.anatomy().bones.head, 22, 0, .5f);
            scene.run(.22, 1. / 60);
            const float peak = excursion();
            check(peak > previous, "larger passive mouth strength reduced lip travel"); previous = peak;
            check(life.info().at("lids").get<float>() < oldLid - .1f, "muting the jaw also muted eyelid recoil");
            scene.run(1, 1. / 60);
            if (amount == 0) {
                check(std::fabs(peak - rest) < .001f && std::fabs(excursion() - rest) < .001f,
                      "an authored lip key bypassed zero jaw displacement");
                life.happen(Event::Press, 1, nullptr, life.anatomy().bones.head, 22, 0, .5f);
                scene.run(.22, 1. / 60);
                check(std::fabs(excursion() - rest) < .001f, "pressure bypassed zero passive jaw displacement");
                life.happen(Event::Hit, 1, nullptr, life.anatomy().bones.head, 29, .8f, .5f);
                scene.run(.18, 1. / 60);
                check(excursion() > rest + .015f, "the jaw slider blocked expelled air");
            }
        }
    }
    // A local remap changes where the automatic voice writes, never the
    // ownership of an authored controller that already has a manual weight.
    {
        FaceFixture fixture; fixture.extra = true; fixture.painMouth = FaceFixture::PainMouth::Lips;
        const auto model = parse(fixture.bytes());
        const int alternate = int(std::find(model->morphNames.begin(), model->morphNames.end(), "custom") - model->morphNames.begin());
        for (int mode : {0, 1, 2}) {
            Stage scene(model, 33); auto& life = scene.life();
            const int original = life.anatomy().morph[KeyA];
            if (mode) check(!life.setMouthMap(*model, {{KeyA, mode == 1 ? alternate : -1}}), "manual map setup");
            shared().settings.set("breath", 0);
            life.setBody(How::Living, PartAll & ~unsigned(PartMood), .3f);
            scene.p->morphWeights[size_t(original)] = 1; scene.run(.3, 1. / 60);
            life.speak(std::string(60, char(mode == 2 ? 0x5f : 0x1f)), 30, 5, Voice::Lips, 0);
            scene.run(.5, 1. / 60);
            auto visible = scene.p->morphWeights; life.face(visible);
            check(life.info(true).at("regions").at("mouth") == 1 && visible[size_t(original)] == 1 &&
                  visible[size_t(alternate)] == 0 && visible[size_t(life.anatomy().morph[KeyO])] == 0,
                  "a remapped voice overrode the original manual vowel");
        }
        for (float seconds : {0.f, 2.f, 28.f}) {
            Stage scene(model, 33); auto& life = scene.life(); auto& p = shared().settings;
            p.set("pain_time", seconds); p.set("breath", 0); p.set("hit_hold", 0);
            life.setMood(Awake, 1); scene.run(.3); life.setMood(Pain, .68f);
            life.happen(Event::Hit, .6f, nullptr, 3, 123); scene.run(5, 1. / 60);
            const float before = life.shown()[KeyWorry];
            life.setMood(Pain, 0); scene.run(.15, 1. / 60); const float now = life.shown()[KeyWorry];
            scene.run(1, 1. / 60);
            check(seconds < 3 ? before == 0 && now == 0 && life.shown()[KeyWorry] == 0 :
                  before > .3f && now <= before + .02f && life.shown()[KeyWorry] < now,
                  "clearing an injury reactivated pain from the previous hit");
            life.setMood(Pain, .86f); scene.run(.4);
            check(life.shown()[KeyWorry] > .45f, "an independent injury inherited an expired timer");
        }
        // Explicit blinks still complete if they arrive as the eyes open again.
        Stage scene(model, 19); auto& life = scene.life(); scene.show();
        life.happen(Event::Blink, 0, nullptr, -1, 77); scene.run(.17, 1. / 120);
        const float lid = life.info().at("lids").get<float>();
        life.happen(Event::Blink, 0, nullptr, -1, 79); scene.show(1. / 240);
        check(std::fabs(life.info().at("lids").get<float>() - lid) < .17f, "reversing a blink caused a jump");
        float most = 0;
        for (int k = 0; k < 40; ++k) { scene.show(); most = std::max(most, life.info().at("lids").get<float>()); }
        check(most > .97f, "an explicit second blink never closed");
    }
    for (bool gazeOnly : {true, false}) {
        FaceFixture fixture; fixture.gazeKeys = true; fixture.gazeOnly = gazeOnly;
        const auto model = parse(fixture.bytes()); Stage s(model, 22); auto& l = s.life();
        const auto& a = l.anatomy();
        check(a.lookMorphs == gazeOnly && a.has(KeyLookL) && a.has(KeyLookR), "wrong gaze fixture");
        shared().settings.set("head_yaw", 0); shared().settings.set("head_pitch", 0);
        shared().settings.set("body_follow", 0);
        s.show(); InstanceLife::Look look; look.kind = InstanceLife::Look::Point;
        look.point = a.eyes + a.forward * 50 + a.left * 76; look.interest = 1; l.setLook(look);
        s.run(1.25, 1. / 60);
        if (gazeOnly) check(l.shown()[KeyLookL] > .3f, "gaze failed to reach the test target");
        const size_t right = size_t(a.morph[KeyLookR]);
        s.p->morphWeights[right] = 1; s.show();
        auto visible = s.p->morphWeights; l.face(visible);
        check(l.info(true).at("regions").at("posedEyes") == true && visible[right] == 1 &&
              visible[size_t(a.morph[KeyLookL])] == 0 && !l.shown()[KeyLookD] && !l.shown()[KeyLookU],
              "the gaze writer opposed a manual eye shape");
        s.p->morphWeights[right] = 0; s.run(.4);
        check(l.info(true).at("regions").at("posedEyes") == false && (!gazeOnly || l.shown()[KeyLookL] > .3f),
              "a released eye shape never resumed tracking");
    }
    for (auto prior : {How::Dead, How::Out}) for (int hold : {0, 4}) {
        FaceFixture fixture; fixture.extra = true;
        const auto model = parse(fixture.bytes()); Stage s(model, 33); auto& l = s.life();
        shared().settings.set("hit_hold", hold); shared().settings.set("face_hit_style", 4);
        shared().settings.set("breath", 0);
        s.run(.2, 1. / 60); l.happen(Event::Hit, 1, nullptr, 3, 33);
        l.setBody(How::Driven, partsOf(How::Driven), .15f); s.run(.25, 1. / 60);
        check(l.info().at("acts").at(0).at("kind") == "hit", "a normal takeover cancelled the hit");
        if (prior == How::Dead) l.happen(Event::Death, .4f, nullptr, 3, 33);
        l.setBody(prior, partsOf(prior), .15f); l.setMood(Awake, 0); s.run(1.75, 1. / 60);
        l.setBody(How::Limp, partsOf(How::Limp), .15f); l.setMood(Awake, 1); s.run(1.6, 1. / 60);
        check(l.info().at("acts").empty() && !l.shown()[KeyAcheCry] && l.shown()[KeyWorry] < .01f,
              "an old shout came back after revival");
    }

    // A passive eye must wake for a changed global switch as well as its own
    // settings. Long target changes must reach their endpoint before sleeping.
    {
        auto model = parse(FaceFixture{}.bytes());
        for (const char* key : {"gaze", "face", "passive_eyes", "eye_moveback"}) {
            Stage s(model, 114); auto& l = s.life(); auto& p = shared().settings;
            auto watch = [&](int count) {
                for (int k = 0; k < count; ++k) { l.see(s.pose, s.time += 1. / 60); l.step(*s.p, shared()); }
            };
            auto angle = [&] {
                auto pose = s.pose; l.pose(pose); const auto eye = size_t(l.anatomy().bones.eye[0]);
                return degrees(pose[eye].getBasis(), s.pose[eye].getBasis());
            };
            p.set("passive_eyes", 2); p.set("passive_up", 100); p.set("passive_open", 70); p.set("breath", 0);
            l.setBody(How::Dead, partsOf(How::Dead), .15f); l.setMood(Awake, 0); l.setProfile(-1, 1, 4);
            watch(25 * 60); check(l.info().at("quiet") == true && angle() > 1, "no settled eye before opt-out");
            const auto revision = p.passiveRevision;
            p.set(key, 0); watch(1);
            check(p.passiveRevision != revision && l.info().at("quiet") == false, std::string("sleeping eye ignored ") + key);
            watch(6 * 60);
            if (std::string_view(key) != "eye_moveback") check(angle() < .05f, "eye was left rotated after disabling gaze");
            check(l.info().at("quiet") == true, "a changed eye did not settle");
            p.set(key, 0); watch(60);
            check(l.info().at("quiet") == true && l.cost() == 0, "unchanged settings woke a sleeping body");
        }
        for (int ms : {50, 2500, 8000}) for (bool rested : {false, true}) {
            Stage s(model, 114); auto& l = s.life(); auto& p = shared().settings;
            auto watch = [&](int count) {
                for (int k = 0; k < count; ++k) { l.see(s.pose, s.time += 1. / 60); l.step(*s.p, shared()); }
            };
            p.set("passive_settle", ms); p.set("breath", 0);
            l.setBody(How::Dead, partsOf(How::Dead), .15f); l.setMood(Awake, 0); l.setProfile(-1, 1, 4);
            if (rested) watch(22 * 60);
            p.set("passive_eyes", 2); p.set("passive_up", 100);
            watch(4 * 60);
            if (ms == 8000) check(!l.info().at("quiet").get<bool>(), "a four-second update preempted an eight-second choice");
            watch(18 * 60);
            const float goal = -l.anatomy().raise, pitch = l.info().at("eyePitch").get<float>();
            check(std::fabs(goal - pitch) < .05f && l.info().at("quiet") == true && l.cost() == 0,
                  "eye did not reach its final resting place at " + std::to_string(ms) + " ms");
        }
    }

    // A rapid loss of consciousness can leave the final voluntary expression
    // visible for several frames. A new blow uses the reported stage immediately.
    {
        FaceFixture fixture; fixture.extra = true;
        const auto model = parse(fixture.bytes());
        for (int stage : {1, 2, 3, 4}) for (float awareness : {0.f, 1.f / 7, 6.f / 7, 1.f}) {
            Stage s(model, 114); auto& l = s.life(); auto& pref = shared().settings;
            pref.set("breath", 0); pref.set("face_hit_style", 4);
            const auto body = stage <= 2 ? How::Limp : stage == 3 ? How::Out : How::Dead;
            l.setBody(body, partsOf(body), .3f); l.setProfile(-1, 1, stage);
            l.setMood(Awake, awareness); l.setMood(Fading, stage >= 3 ? .7f : 0.f); s.run(.20, 1. / 60);
            const float before = l.info().at("moods").at("awake").get<float>();
            l.happen(Event::Hit, 15.f / 31, nullptr, 3, 22, 8.f / 15, .35f);
            s.run(.18, 1. / 60);
            const auto info = l.info(true);
            check(std::fabs(info.at("moods").at("awake").get<float>() - before) < .001f,
                  "a new contact cut short the previous awareness curve");
            if (stage >= 3 || awareness < .2f) {
                check(info.at("acts").empty() && info.at("settling") > .35f && info.at("gape") > .20f,
                      "a new impact during loss of awareness produced a voluntary expression");
                check(l.shown()[KeyA] + l.shown()[KeyO] > .20f && !l.shown()[KeyAcheCry],
                      "the mechanical displacement did not reach the mouth");
            } else check(info.at("acts").size() == 1 && info.at("acts").at(0).at("selected") == "shout" &&
                       info.at("settling") == 0, "a conscious character lost its selected reaction");
        }
        for (auto event : {Event::Hit, Event::Land, Event::Press}) for (bool enabled : {false, true}) {
            Stage s(model, 114); auto& l = s.life(); auto& pref = shared().settings;
            pref.set("gaze", 0); pref.set("breath", 0); pref.set("passive_face", enabled ? 1 : 0);
            l.setBody(How::Out, partsOf(How::Out), .2f); l.setProfile(-1, 1, 3);
            l.setMood(Awake, 1); l.setMood(Fading, .72f); s.run(.2, 1. / 60);
            const float lid = l.info().at("lids").get<float>();
            l.happen(event, .76f, nullptr, 3, 22, 0, 0); s.run(.18, 1. / 60);
            const auto info = l.info();
            check(enabled ? info.at("settling") > .10f && info.at("gape") > .03f &&
                  std::fabs(info.at("lids").get<float>() - lid) > .04f : info.at("settling") == 0 && info.at("gape") == 0,
                  "fading awareness bypassed the contact settings, eyelid motion or jaw response");
            for (const auto& act : info.at("acts"))
                check(act.at("kind") == "press", "a passive contact launched an active gesture");
        }
    }

    // What is measured on a face whose measures are known.
    {
        auto close = [](float a, float b, float e) { return std::fabs(a - b) <= e; };
        const FaceFixture known; const auto m = parse(known.bytes()); const auto f = faceOf(*m);
        check(f == faceOf(*m), "a face is measured twice");
        check(f->has(KeyBlink) && f->has(KeyBlinkL) && f->has(KeyBlinkR) && f->has(KeySmile) && f->has(KeyWorry) && f->has(KeyAngry) && f->has(KeyDown) && f->has(KeyA) && f->has(KeyI) && f->has(KeyO) && f->has(KeyCornerUp) && f->has(KeyCornerDown), "an expression is not found by its name");
        check(!f->has(KeyUp) && !f->has(KeyGlad) && !f->has(KeyU) && !f->has(KeyTears), "a height, or a name without a shape, passes for an expression");
        // Its box leaves the outermost hundredths out, so a coarse disc comes out a little smaller; everything else is told in it.
        const float iris = f->iris; check(iris <= 2 * known.iris + 1e-3f && iris > 1.7f * known.iris, "the iris is " + std::to_string(f->iris) + " high");
        check(close(f->travel[KeyWorry], known.brow / iris, .06f) && close(f->travel[KeyA], known.mouth / iris, .04f) && close(f->travel[KeyI], known.mouth * .5f / iris, .04f), "an expression goes another way than it does");
        check(close(f->lid, (known.openUp + known.openDown) / iris, .12f) && close(f->closes[KeyBlink], 1, .02f) && close(f->closes[KeyBlinkL], 1, .05f) && close(f->closes[KeySmile], 1, .12f), "the lids do not shut: lid " + std::to_string(f->lid) + ", smile " + std::to_string(f->closes[KeySmile]));
        for (int s = 0; s < 2; ++s) {
            const auto& e = f->eye[s]; check(e.there && e.measured && close(e.width, iris, .02f) && close(e.lever, known.lever, .02f) && close(e.middle.x(), s ? -known.eyeX : known.eyeX, .01f), "an eye is not where it is");
            check(e.limit[Eye::Out] >= .15f && e.limit[Eye::Out] <= .451f && std::fabs(e.limit[Eye::Out] - e.limit[Eye::In]) < .11f && e.limit[Eye::Up] <= e.limit[Eye::Down] && e.limit[Eye::Down] <= .451f, "the eyes go " + std::to_string(e.limit[0]) + " " + std::to_string(e.limit[1]) + " " + std::to_string(e.limit[2]) + " " + std::to_string(e.limit[3]));
            // However far she wants to look: enough of the iris shows, and nothing cuts into it.
            for (float yaw = -60; yaw <= 60; yaw += 7.5f) for (float up = -45; up <= 45; up += 7.5f) {
                const auto c = checkEye(*m, s, yaw, up, true); check(c.there && c.seen >= .6f * c.rest && c.cut <= .06f && c.through <= .06f, "an eye that looks " + std::to_string(yaw) + " " + std::to_string(up) + " shows " + std::to_string(c.seen) + " of " + std::to_string(c.rest) + ", cut " + std::to_string(c.cut));
                const auto p = placeEye(e, s, yaw, up); check(p.yaw * yaw >= 0 && p.up * up >= 0 && std::fabs(p.yaw) < 25 && std::fabs(p.up) < 25, "an eye looks another way than she does");
            }
            const auto raw = checkEye(*m, s, 40, 0, false); check(raw.seen < .6f * raw.rest || raw.cut > .06f, "an eye that turns by the angle alone stays whole: the check checks nothing");
        }
        FaceFixture lies; lies.sidesSwapped = true; const auto w = parse(lies.bytes()); const auto g = faceOf(*w); const auto left = [&](const Model& one, const Face& face) { return one.vertices[one.vertexOffsets[size_t(face.morph[KeyBlinkL])].at(0).vertex].position.x() > 0; };
        check(left(*m, *f) && left(*w, *g) && m->morphNames[size_t(f->morph[KeyBlinkL])] != w->morphNames[size_t(g->morph[KeyBlinkL])], "a lid is taken for the other side's");
        FaceFixture whole; whole.whiteApart = false; const auto o = parse(whole.bytes()); const auto h = faceOf(*o); check(h->eye[0].measured && std::fabs(h->eye[0].limit[Eye::Out] - f->eye[0].limit[Eye::Out]) < .11f, "a white of the face's own part is not seen");
    }
    // Real rigs have optional custom expressions. Only a verified lip pair may replace the
    // ordinary mouth. Eye/whole-face shapes with the same name would break the lid budget.
    using Mouth = FaceFixture::PainMouth;
    for (const auto mode : {Mouth::None, Mouth::Lips, Mouth::Single, Mouth::WrongPanel, Mouth::Outside, Mouth::TooLarge}) {
        FaceFixture fixture;
        fixture.painMouth = mode;
        const auto model = parse(fixture.bytes());
        const auto face = faceOf(*model);
        check(face->has(KeyAche) == (mode == Mouth::Lips || mode == Mouth::Single) && face->has(KeyAcheOpen) == (mode == Mouth::Lips),
              "only a mouth-local pain shape may be used");
        if (mode != Mouth::None && mode != Mouth::Lips && mode != Mouth::Single) continue;
        Stage scene(model, 23);
        auto& life = scene.life();
        life.setBody(How::Limp, partsOf(How::Limp), .1f);
        life.setMood(Pain, .8f); life.setMood(Sad, .56f); life.setMood(Breath, .92f); life.setMood(Fading, .19f);
        scene.run(2, 1 / 60.);
        float least = 1, most = 0, minDepth = 1, maxRate = 0, brow = 1, lids = 0;
        int audible = 0;
        for (int k = 0; k < 7 * 60; ++k) {
            scene.show(1 / 60.);
            const auto& w = life.shown(); const auto b = life.breathing();
            const float mouth = mode == Mouth::Lips ? w[KeyAcheOpen] : w[KeyA] + w[KeyO];
            least = std::min(least, mouth); most = std::max(most, mouth);
            minDepth = std::min(minDepth, b.depth); maxRate = std::max(maxRate, b.rate);
            brow = std::min(brow, w[KeyWorry]); lids = std::max(lids, w[KeyBlink] + w[KeySmile]);
            const float open = w[KeyA] + w[KeyI] + w[KeyO] + w[KeyAche] + w[KeyAcheOpen];
            check(open <= 1.00001f && w[KeyCornerUp] < .015f && w[KeyGlad] == 0, "a wounded mouth is doubled or smiling");
            if (b.inhale < .07f || b.exhale < .07f) {
                ++audible;
                check(b.inSeconds > 0 && b.inSeconds < 1.6f && b.outSeconds > 0 && b.outSeconds <= 2.f,
                      "reported a rest instead of an audible breath");
            }
        }
        check(most - least > .15f && brow > .45f && lids > .38f, "no sustained, breathing expression on the ground");
        check(audible > 12 && minDepth > .79f && maxRate > 31 && maxRate <= 47, "early breath cues " + std::to_string(audible) + ", depth " + std::to_string(minDepth) + ", rate " + std::to_string(maxRate));
        if (mode == Mouth::Lips) {
            const auto total = [&]() {
                const auto& w = life.shown();
                return w[KeyA] + w[KeyI] + w[KeyO] + w[KeyPress] + w[KeyTeeth] + w[KeyAche] + w[KeyAcheOpen];
            };
            const auto pair = [&]() { return life.shown()[KeyAche] + life.shown()[KeyAcheOpen]; };
            const float before = pair();
            life.setBody(How::Living, partsOf(How::Living), .3f);
            scene.run(.1, 1 / 60.);
            check(pair() > .60f * before, "the face snapped to a different expression while getting up");
            scene.run(2.6);
            check(pair() < .02f, "the upright NPC kept the entire downed expression");
            life.setBody(How::Limp, partsOf(How::Limp), .3f);
            shared().settings.breath = 0; shared().settings.idle = 0;
            scene.run(2.5);
            float still = life.shown()[KeyAcheOpen];
            for (int j = 0; j < 180; ++j) {
                scene.show(1. / 60.);
                check(std::fabs(life.shown()[KeyAcheOpen] - still) < .015f, "a hidden breath animated the lips");
            }
            shared().settings.breath = 1;
            shared().eyeKnown = true; shared().pixels = 420;
            shared().eye = life.anatomy().eyes + life.anatomy().forward * 620;
            for (int j = 0; j < 240; ++j) {
                if (j % 17 == 0) life.speak(std::string(12, char(238)), 37, uint32_t(j), j % 2 ? Voice::Grit : Voice::Cry, 0);
                scene.show(1. / 60.);
                check(total() <= 1.00001f, "independent pixel thresholds doubled the mouth");
            }
            shared() = Frame{};
        }
        life.setMood(Fading, .55f); life.setMood(Breath, .30f); life.setMood(Awake, .74f);
        scene.run(8, 1 / 60.);
        const auto waning = life.breathing();
        check(waning.rate < maxRate - 5 && waning.depth < minDepth, "deep breaths did not diminish");
        life.setBody(How::Out, partsOf(How::Out), .3f); life.setMood(Fading, .88f);
        scene.run(6, 1 / 60.);
        check(life.shown()[KeyAche] < .01f && life.shown()[KeyAcheOpen] < .01f && life.shown()[KeyWorry] < .02f,
              "a conscious expression survives the release");
        if (mode == Mouth::Lips) {
            // While a previous grimace is still fading, the passive pose must keep both lip keys.
            life.setBody(How::Limp, partsOf(How::Limp), 0);
            life.setMood(Awake, 1.f); life.setMood(Pain, .8f); life.setMood(Fading, .54f);
            scene.run(2);
            life.setBody(How::Out, partsOf(How::Out), .2f); life.setMood(Fading, .72f);
            life.happen(Event::Hit, .77f, nullptr, life.anatomy().bones.spine[3], 106);
            scene.run(1.1);
            const auto& mouth = life.shown();
            check(mouth[KeyAche] + mouth[KeyAcheOpen] > .32f, "a fading awake gesture erased a fresh passive impact");
        }
        life.happen(Event::Hit, .8f, nullptr, life.anatomy().bones.head, 14, .65f, .5f);
        scene.run(.44);
        life.happen(Event::Wake, .7f, nullptr, -1, 72);
        life.setBody(How::Limp, partsOf(How::Limp), .25f);
        scene.run(.63);
        check(life.info().at("settling").get<float>() == 0 && life.info().at("breath").get<float>() > .7f,
              "the revived body carried an impact or lost its waking breath");
        life.setBody(How::Dead, partsOf(How::Dead), .1f); scene.run(3, 1 / 60.);
        check(life.breathing().inhale > 20 && life.breathing().inSeconds == 0, "a dead body cues a breath");
    }

    // A shot must still read after the spring rebounds. Measure the displayed keys rather than
    // the requested jaw, and exercise the same timing at several frame rates.
    for (int fps : {24, 60, 144}) {
        Stage scene(parse(FaceFixture{}.bytes()), 29);
        auto& life = scene.life();
        life.setBody(How::Dead, partsOf(How::Dead), 0); scene.run(10, 1. / fps);
        const auto rest = life.shown();
        const btVector3 d(-1, .1f, 0);
        life.happen(Event::Press, .32f, &d, life.anatomy().bones.spine[3], 8);
        scene.run(.14, 1. / fps);
        life.happen(Event::Hit, .61f, &d, life.anatomy().bones.spine[3], 92);
        float minMouth = 1, minLid = 1;
        for (int j = 0; j < 3 * fps; ++j) {
            scene.show(1. / fps);
            if (j < fps / 4 || j > 2 * fps) continue;
            const auto& w = life.shown();
            minMouth = std::min(minMouth, w[KeyA] + w[KeyO] - rest[KeyA] - rest[KeyO]);
            minLid = std::min(minLid, std::fabs(w[KeyBlink] - rest[KeyBlink]));
        }
        check(minMouth > .10f && minLid > .065f, "post-hit pose dropped during the hold at " + std::to_string(fps) + " Hz");
        scene.run(12, 1. / fps);
        check(life.info().at("quiet").get<bool>() && life.info().at("settling").get<float>() == 0, "a passive hit never stops");
        life.happen(Event::Hit, 1.f, &d, life.anatomy().bones.head, 106); scene.run(.32);
        life.setBody(How::Limp, partsOf(How::Limp), .15f); life.setMood(Awake, 1); scene.run(.7);
        check(life.info().at("settling").get<float>() == 0, "revival left the old impact active");
    }
    for (int f = 0; f < argc; ++f) {
        const bool face = f == 0; const std::string label = face ? std::string("a face: ") : utf8(fs::path(argv[f]).filename().wstring()) + ": ";
        auto model = parse(face ? FaceFixture{}.bytes() : readFile(argv[f]));
        {
            Stage s(model); const auto& a = s.life().anatomy(); const auto& b = a.bones;
            check(b.body() && a.rest.size() == s.pose.size() && std::fabs(a.left.dot(a.up)) < 1e-4f && std::fabs(a.forward.length() - 1) < 1e-4f && a.height > 10, label + "the body is not found");
            check(a.yaw >= 0 && a.yaw <= 26 && a.raise >= 0 && a.raise <= 26 && a.lower >= 0 && a.lower <= 26 && a.iris > .02f && a.lid >= .2f, label + "the eyes turn too far");
            check(a.has(KeyBlink) == face && a.fingers[0].size() == (face ? 15u : a.fingers[0].size()) && a.fingers[0].size() == a.fingers[1].size(), label + "the face or the fingers are not found");
            for (size_t i = 0; i < KeyCount; ++i) check(a.morph[i] < 0 || (a.travel[i] > 0 && std::isfinite(a.travel[i])), label + "an expression has no travel");
            // A thumb's two outer joints bend across the hand, towards the index finger, where its pad faces, not to the palm; its base counts
            // from the pose it is modelled in, wherever the wrist's joint lies; and nobody's relaxed thumb is turned back from that pose.
            for (int q = 0; q < 2; ++q) for (size_t n = 0; n + 2 < a.fingers[q].size(); ++n) if (const auto& j = a.fingers[q][n]; j.finger == 0 && j.link == 0) {
                const auto place = [&](size_t k) { return a.rest[size_t(a.fingers[q][k].bone)].getOrigin(); }; const btVector3 across = a.palm[q].cross(a.along[q]) * (q ? 1.f : -1.f), way = (place(n + 2) - place(n + 1)).normalized();
                for (size_t k = 1; k < 3; ++k) { const btVector3 goes = a.fingers[q][n + k].axis.cross(way), best = (across - way * way.dot(across)).normalized(); check(goes.dot(best) > .94f, label + "a thumb bends beside the way its pad faces, joint " + std::to_string(k) + ": " + std::to_string(goes.dot(best))); }
                check(j.bind == 0, label + "a thumb's base is bent " + std::to_string(j.bind * SIMD_DEGS_PER_RAD) + " degrees in the pose it is modelled in");
                for (size_t k = 0; k < 3; ++k) check(a.fingers[q][n + k].rest >= a.fingers[q][n + k].bind, label + "a relaxed thumb is turned back, joint " + std::to_string(k));
            }
        }
        if (face) {
            // A snapshot is taken before group expansion, then held under changing input. The jaw, blink,
            // eye highlights and speech must not combine with a second copy of that expression on the next step.
            Stage s(model);
            auto& l = s.life();
            l.setBody(How::Out, partsOf(How::Out), .2f);
            l.setMood(Awake, 0);
            l.setMood(Fading, .8f);
            s.run(3);
            const auto captured = s.p->livedMorphs();
            check(captured != s.p->morphWeights, label + "no visible expression to copy");
            check(l.shown()[KeyCornerDown] < .22f, label + "the resting jaw pinches into a full frown");
            s.p->morphWeights = captured;
            l.setBody(How::Dead, PartHands | PartBreath, .1f);
            l.happen(Event::Hit, .8f, nullptr, l.anatomy().bones.head, 90);
            for (int k = 0; k < 240; ++k) { s.show(1 / 60.); check(s.p->livedMorphs() == captured, label + "a live channel overwrote a pose"); }
            std::fill(s.p->morphWeights.begin(), s.p->morphWeights.end(), 0.f);
            l.setBody(How::Dead, partsOf(How::Dead), .1f); s.run(2);
            check(s.p->livedMorphs() != s.p->morphWeights, label + "resuming a face did not restore its live weights");
        }
        // Anything at all, at any pace: a body stays a body.
        for (uint32_t seed = 1; seed <= 6; ++seed) {
            Stage s(model, seed * 1009); Random r; r.seed = seed * 77; const auto& a = s.life().anatomy(); const auto& b = a.bones; const std::vector<btTransform> rest = s.pose;
            shared().eye = btVector3(60, 20, 60); shared().eyeKnown = true;
            const How kinds[] = {How::Living, How::Limp, How::Living, How::Driven, How::Dead, How::Dance, How::Posed};
            How kind = How::Living; float feet = 0;
            for (int k = 0; k < 3000; ++k) {
                auto& l = s.life();
                if (r() < .03f) switch (r.below(10)) {
                    case 9: if (r() < .8f) l.reachFor(int(r.below(3)) - 1, int(r.below(unsigned(rest.size()))), r(.3f, 5), r()); else l.letGo(); break;
                    case 0: l.setMood(Mood(r.below(MoodCount)), r()); break;
                    case 1: l.happen(Event(r.below(unsigned(Event::Count))), r(), nullptr, int(r.below(60)) - 1, int(r.below(256))); break;
                    case 2: { const btVector3 d(r(-1, 1), r(-1, 1), r(-1, 1)); l.happen(Event::Hit, r(), &d, int(r.below(unsigned(rest.size()))), int(r.below(256))); break; }
                    case 3: { InstanceLife::Look look; look.kind = InstanceLife::Look::Kind(r.below(4)); look.point = btVector3(r(-90, 90), r(-90, 90), r(-20, 110)); look.index = int(r.below(80)); look.interest = r(-1, 1); look.seconds = r() < .5f ? 0.f : r(0, 3); l.setLook(look); break; }
                    case 4: kind = kinds[r.below(7)]; l.setBody(kind, r() < .7f ? partsOf(kind) : r.below(512), r()); break;
                    case 5: { std::string e; for (unsigned i = r.below(90) + 1; i; --i) e += char(r.below(256)); l.speak(e, r(5, 120), r.below(9999), Voice(r.below(unsigned(Voice::Count))), r() < .3f ? r(0, 4) : 0.f); break; }
                    case 6: l.setHands(Grip(r.below(unsigned(Grip::Count))), Grip(r.below(unsigned(Grip::Count)))); break;
                    case 7: shared().settings.set("feeling", r(0, 150)); shared().settings.set("idle", r(0, 150)); break;
                    default: l.setTemper(Temper(r.below(TemperCount)), r()); break;
                }
                shared().places = {{int(r.below(80)), btVector3(r(-90, 90), r(-90, 90), r(0, 100)), r() < .5f}};
                // A slow walk of the whole body, and a clock that stands, runs, stumbles and goes back.
                const btTransform move(btQuaternion(btVector3(0, 0, 1), std::sin(float(k) * .01f) * 2), btVector3(float(k) * .05f, 0, std::sin(float(k) * .1f)));
                for (size_t i = 0; i < rest.size(); ++i) s.pose[i] = move * rest[i];
                const float pace = r(); if (pace < .01f) s.time -= r(0, 5);
                s.show(pace < .02f ? 0 : pace < .03f ? 9 : pace < .2f ? r(0, .15f) : 1 / 120.);
                check(!l.failed(), label + "the layer gave up: " + l.info().at("error").get<std::string>());
                bool fine = true; for (const auto& t : s.p->presentationBones) fine &= finite(t); check(fine, label + "a bone is not a bone any more");
                for (float w : s.p->livedMorphs()) check(std::isfinite(w) && w >= -.21f && w <= 1, label + "an expression leaves its range");
                { const auto& w = l.shown(); const float smile = w[KeySmile] * std::max(a.closes[KeySmile], .5f); for (int q = 0; q < 2; ++q) { const Key side = q ? KeyBlinkR : KeyBlinkL, wink = q ? KeySmileR : KeySmileL; const float all = w[KeyBlink] + w[side] * (a.has(side) ? a.closes[side] : 0.f) + smile + w[wink] * (a.has(wink) ? a.closes[wink] : 0.f); check(all <= 1.02f, label + "an eye shuts past shut: " + std::to_string(all)); } }
                const auto& now = s.p->presentationBones;
                const float head = degrees(s.body(b.head, now), s.body(b.head, s.pose)), trunk = degrees(s.body(b.spine[3], now), s.body(b.spine[3], s.pose)), away = (now[size_t(b.pelvis)].getOrigin() - s.pose[size_t(b.pelvis)].getOrigin()).length();
                check(head < 150 && trunk < 100 && away < 10.f * a.height / 65, label + "the body is bent further than a body bends");
                if (s.frame > 1) for (int side = 0; side < 2; ++side) if (b.foot[side] >= 0) feet = std::max(feet, (now[size_t(b.foot[side])].getOrigin() - s.pose[size_t(b.foot[side])].getOrigin()).length());
                const auto info = l.info(); const float ey = info.at("eyeYaw").get<float>(), ep = info.at("eyePitch").get<float>(), v = info.at("breath").get<float>();
                check(std::fabs(ey) <= 1.5f * a.yaw + .5f && ep >= -1.5f * a.raise - .5f && ep <= 1.5f * a.lower + .5f, label + "an eye turns further than this model's eyes turn");
                check(v >= -.3f && v <= 1.6f, label + "more breath than a chest holds");
                check(std::isfinite(s.p->snapshot->minimum.length2()) && std::isfinite(s.p->snapshot->maximum.length2()), label + "a vertex is nowhere");
            }
            check(feet < 1.2f * a.height / 65, label + "a foot leaves the ground it stands on by " + std::to_string(feet));
        }
        // The same facts to two characters of one seed: the same life. Another seed: another one.
        {
            auto live = [&](uint32_t seed) { Stage s(model, seed); std::vector<btTransform> all; s.life().setMood(Pain, .4f); s.run(1); const btVector3 d(1, 0, 0); s.life().happen(Event::Hit, .8f, &d, 4, 9); for (int k = 0; k < 200; ++k) { s.show(); all.push_back(s.p->presentationBones[6]); } return all; };
            const auto a = live(5), b = live(5), c = live(6); check(same(a, b), label + "one seed has two lives"); check(!same(a, c), label + "two seeds have one life");
        }
        // Taken away it leaves nothing: neither a turn nor an expression.
        {
            Stage s(model); s.life().setMood(Pain, 1); s.run(2); check(!same(s.p->presentationBones, s.pose), label + "a life moves nothing");
            for (auto& w : s.p->morphWeights) w = .25f;
            s.life().leave(); s.run(.6); check(s.life().gone(), label + "a life does not end"); s.show();
            check(same(s.p->presentationBones, s.pose), label + "a life leaves a turn behind"); check(s.p->livedMorphs() == s.p->morphWeights, label + "a life leaves an expression behind");
            const auto palette = s.p->palette; s.p->life.reset(); s.show(); s.show(); check(palette == s.p->palette, label + "a life leaves a breath behind");
            Stage never(model, 7, false); never.run(.1); never.p->morphWeights = s.p->morphWeights; never.show(); check(never.p->palette == s.p->palette, label + "a character that had a life differs from one that never had");
        }
        // A dance keeps its face and its body to the last bit.
        {
            Stage s(model); s.life().setMood(Pain, 1); s.life().setBody(How::Dance, partsOf(How::Dance), 0); s.run(.5); const btVector3 d(1, 0, 0); s.life().happen(Event::Hit, 1, &d, 4, 1);
            for (int k = 0; k < 240; ++k) { for (size_t i = 0; i < s.p->morphWeights.size(); ++i) s.p->morphWeights[i] = .5f + .5f * std::sin(float(k) * .1f + float(i)); s.show(); check(same(s.p->presentationBones, s.pose) && s.p->livedMorphs() == s.p->morphWeights, label + "a dance is changed"); }
        }
        // A ragdoll at rest: the hair's anchors stand still, and the breath in the chest is drawn at most 22 times a second.
        {
            Stage s(model); s.life().setBody(How::Limp, partsOf(How::Limp) & ~unsigned(PartHead | PartEyes | PartHands), 0); s.run(2);
            const auto before = s.p->presentationBones; size_t drawn = 0; float most = 0;
            for (int k = 0; k < 600; ++k) { const auto held = s.p->snapshot->sequence; s.show(1 / 120.); drawn += s.p->snapshot->sequence != held && s.p->changedBones > 0; most = std::max(most, s.life().info().at("swell").get<float>()); check(same(before, s.p->presentationBones), label + "a breath at rest moves a bone the hair hangs from"); }
            check(drawn > 20 && drawn <= 22 * 5 + 5, label + "a breath at rest is drawn " + std::to_string(drawn) + " times in five seconds"); check(most > .3f, label + "a ragdoll at rest does not breathe");
            s.life().allowRest(false); s.run(1); const auto quiet = s.p->snapshot->sequence; for (int k = 0; k < 240; ++k) s.show(); size_t idle = 0; for (int k = 0; k < 120; ++k) { const auto held = s.p->snapshot->sequence; s.show(); idle += s.p->changedBones == 0; (void)held; } check(idle == 120 && s.p->snapshot->sequence >= quiet, label + "one of too many at rest still breathes");
        }
        // From three metres on it is drawn half as often, and further off the arms lie still.
        {
            const auto drawn = [&](float away, bool& arms) { Stage s(model); auto& l = s.life(); l.setBody(How::Limp, PartBreath, 0); shared().eyeKnown = true; shared().pixels = 1876; shared().eye = l.anatomy().eyes + l.anatomy().forward * away; s.run(3); size_t n = 0; arms = false; for (int k = 0; k < 1200; ++k) { const auto held = s.p->snapshot->sequence; s.show(); n += s.p->snapshot->sequence != held && s.p->changedBones > 0; arms = arms || l.info().at("shoulder").get<float>() > .02f; } return n; };
            bool near_ = false, far_ = false; const size_t a = drawn(60, near_), b = drawn(260, far_); check(near_ && !far_ && b < a * 7 / 10 && b > 10, label + "a breath is drawn " + std::to_string(a) + " times from near and " + std::to_string(b) + " times from far");
        }
        // A breath moves the chest's bones and what rides on them, and no other.
        {
            Stage s(model); s.life().setBody(How::Limp, PartBreath, 0); s.run(3); const auto with = s.p->palette; const auto& a = s.life().anatomy(); const float v = s.life().info().at("swell").get<float>();
            Stage none(model, 7, false); none.run(.1); check(std::fabs(v) > .01f && with.size() == none.p->palette.size(), label + "no breath to look at");
            std::vector<uint8_t> chest(model->bones.size() + 1, 0); for (const auto& b : a.swell) chest[size_t(b.bone)] = 1; for (const auto& r : a.riders) chest[size_t(r.bone)] = 1; for (int b : a.drape) chest[size_t(b)] = 2;
            size_t moved = 0; for (size_t b = 0; b * 12 < with.size(); ++b) { const bool same = !std::memcmp(&with[b * 12], &none.p->palette[b * 12], 48); moved += !same && chest[b] == 1; check(same || chest[b], label + "a breath moves a bone outside the chest"); }
            check(moved == a.swell.size() + a.riders.size(), label + "a breath leaves a part of the chest behind");
            // A ribbon from the neck that lies on the chest goes along with it, or the chest would come through; hair down the back stays. Far off
            // hers stays asleep where she lies.
            if (face) {
                int ribbon = -1, back = -1; for (size_t b = 0; b < model->bones.size(); ++b) { if (model->bones[b].name == "リボン先") ribbon = int(b); if (model->bones[b].name == "後ろ髪") back = int(b); }
                const auto place = [&](const std::vector<float>& palette, int b) { const float* m = &palette[size_t(b) * 12]; const auto& p = model->bones[size_t(b)].position; return btVector3(m[0] * p.x() + m[1] * p.y() + m[2] * p.z() + m[3], m[4] * p.x() + m[5] * p.y() + m[6] * p.z() + m[7], m[8] * p.x() + m[9] * p.y() + m[10] * p.z() + m[11]); };
                check(ribbon >= 0 && back >= 0 && a.drape.size() == 3, label + "the ribbon is not found"); float went = 0, chestWent = 0; for (int k = 0; k < 600; ++k) { s.show(); if (const float v = s.life().info().at("chest").get<float>(); v > chestWent) { chestWent = v; went = (place(s.p->palette, ribbon) - place(none.p->palette, ribbon)).dot(a.forward); } check((place(s.p->palette, back) - place(none.p->palette, back)).length() < 1e-3f, label + "hair down the back goes with the chest"); }
                check(went > .6f * chestWent && went < 1.3f * chestWent, label + "a ribbon on the chest goes " + std::to_string(went) + " of " + std::to_string(chestWent));
                // What lies on her breast goes as far as the cloth under it, though it hangs on a bone deeper in; and hair that hangs far before
                // her goes no further than the chest itself.
                int flower = -1; for (size_t b = 0; b < model->bones.size(); ++b) if (model->bones[b].name == "花") flower = int(b);
                float flowerWent = 0, far_ = 0, on = 0; chestWent = 0;
                for (int k = 0; k < 600; ++k) {
                    s.show(); const float v = s.life().info().at("chest").get<float>(); if (v <= chestWent) continue;
                    chestWent = v; flowerWent = (place(s.p->palette, flower) - place(none.p->palette, flower)).dot(a.forward); const btVector3 lies = place(none.p->palette, ribbon);
                    const auto at = [&](float ahead) { float out = 0; s.life().swell([](int, const InstanceLife::Rows&) {}); s.life().drape([&](int) { return lies + a.forward * ahead * (a.height / 65); }, [&](int, const InstanceLife::Rows& m) { out = btVector3(m[3], m[7], m[11]).length(); }); return out; };
                    on = at(0); far_ = at(30);
                }
                check(flower >= 0 && flowerWent > .75f * chestWent && flowerWent < 1.2f * chestWent, label + "a flower on the breast goes " + std::to_string(flowerWent) + " of " + std::to_string(chestWent));
                check(on > .6f * chestWent && far_ > 0 && far_ < 1.4f * chestWent, label + "hair far before the chest goes " + std::to_string(far_) + " where the chest goes " + std::to_string(chestWent) + " and hair on it " + std::to_string(on));
                shared().eyeKnown = true; shared().eye = a.eyes + a.forward * 400; s.run(2); check((place(s.p->palette, ribbon) - place(none.p->palette, ribbon)).length() < 1e-3f, label + "far off her hair does not sleep"); shared().eyeKnown = false;
            }
            // Her shoulders are drawn up with it, and the elbows stay where they lie.
            float most = 0; for (int k = 0; k < 900; ++k) { s.show(); most = std::max(most, s.life().info().at("shoulder").get<float>()); }
            check(most > .025f * a.height / 65 && most < .12f * a.height / 65, label + "the shoulders of one who lies rise by " + std::to_string(most));
            for (int q = 0; q < 2; ++q) if (a.bones.forearm[q] >= 0) {
                const btVector3 elbow = s.p->presentationBones[size_t(a.bones.forearm[q])].getOrigin(), joint = s.p->presentationBones[size_t(a.bones.upperArm[q])].getOrigin();
                const auto goes = [&](const InstanceLife::Rows& m, const btVector3& at) { return (btVector3(m[0] * at.x() + m[1] * at.y() + m[2] * at.z() + m[3], m[4] * at.x() + m[5] * at.y() + m[6] * at.z() + m[7], m[8] * at.x() + m[9] * at.y() + m[10] * at.z() + m[11]) - at).length(); };
                s.life().swell([&](int bone, const InstanceLife::Rows& m) { for (const auto& w : a.swell) if (w.bone == bone && w.part == Anatomy::ArmL + q) check(goes(m, elbow) < .01f && goes(m, joint) > 0, label + "an elbow moves with a breath"); });
            }
        }
        // Whoever is dead is not a doll that froze: the jaw hangs as gravity has it, a push moves the face and the eyes for several
        // seconds, somebody's foot presses air out of the chest, a nerve closes a finger. And after each of them nothing of her is
        // worked out any more, until she is touched or turned over.
        {
            Stage s(model); auto& l = s.life(); const auto& a = l.anatomy(); const auto& b = a.bones; const float size = a.height / 65; const auto stood = s.pose;
            const auto num = [&](const char* k) { return l.info().at(k).get<float>(); }; const auto quiet = [&] { return l.info().at("quiet").get<bool>(); };
            const auto lay = [&](float degrees_) { const btQuaternion q(a.left, degrees_ * SIMD_RADS_PER_DEG); for (size_t i = 0; i < stood.size(); ++i) s.pose[i] = btTransform(q * stood[i].getRotation(), quatRotate(q, stood[i].getOrigin())); };
            l.happen(Event::Death, 1, nullptr, -1, 3); s.run(4); l.setBody(How::Dead, partsOf(How::Dead), .3f); s.run(17); check(quiet(), label + "the dead are worked out for ever"); const float hangs = num("jaw"); check(hangs > .08f && hangs < .3f, label + "the jaw of one who hangs upright does not hang: " + std::to_string(hangs));
            const auto held = s.p->snapshot->sequence; float cost = 0; for (int k = 0; k < 240; ++k) { s.show(); cost += float(l.cost()); } check(cost == 0, label + "a quiet body costs something"); (void)held;
            lay(90); s.run(3); const float prone = num("jaw"), lids = num("lids"); check(prone < .03f, label + "the floor does not shut the mouth: " + std::to_string(prone)); if (face) check(lids > .93f, label + "on her face her eyes stand open");
            if (face) {
                // A floor supports the jaw. It does not support the eyebrows or the free eyelid.
                l.happen(Event::Hit, .65f, nullptr, b.spine[3], 12);
                s.run(1.8);
                check(num("gape") > .035f && num("gape") < .14f && num("lids") < .95f,
                      "a face-down impact either vanished or moved the jaw through the floor");
                s.run(11);
                check(quiet(), "the prone impact did not settle");
            }
            lay(-90); s.run(4); const float supine = num("jaw"); check(supine > .12f && supine < .3f, label + "on her back the mouth stays shut: " + std::to_string(supine)); s.run(5); check(quiet(), label + "turned over she never rests again");
            // Moving the beam is silent. It must not even wake the native worker.
            for (Event kind : {Event::Lift, Event::Release, Event::Drop}) {
                const auto before = l.shown(); l.happen(kind, 1, nullptr, b.spine[3], 13); s.run(.25);
                check(quiet() && before == l.shown(), label + "a physics gun move started an impact");
            }
            // A pulse stays readable for longer than the initial kick but returns to a finite, quiet resting pose.
            for (Event kind : {Event::Hit, Event::Land, Event::Press}) {
                const auto before = l.shown(); const btVector3 d(-1, .4f, 0); const float mouth0 = num("gape"), lids0 = num("lids"), yaw0 = num("eyeYaw"), down0 = num("eyePitch"); l.happen(kind, kind == Event::Press ? .35f : .55f, &d, b.spine[3], 40 + int(kind), .5f, .5f); check(!quiet(), label + "a blow leaves her frozen");
                float mouth = 0, lids = 0, eyes = 0; for (int k = 0; k < 72; ++k) { s.show(); mouth = std::max(mouth, num("gape") - mouth0); lids = std::max(lids, std::fabs(num("lids") - lids0)); eyes = std::max(eyes, std::hypot(num("eyeYaw") - yaw0, num("eyePitch") - down0)); }
                const bool strong = kind == Event::Hit || kind == Event::Land; if (face) check(mouth > (strong ? .25f : .1f) && mouth < 1 && lids > (strong ? .2f : .08f), label + std::string(nameOf(kind)) + ": her mouth opens by " + std::to_string(mouth) + " of an iris, her lids move by " + std::to_string(lids));
                if (b.eye[0] >= 0) check(eyes > (strong ? 3.f : 1.f) && eyes < 34, label + std::string(nameOf(kind)) + ": her eyes roll by " + std::to_string(eyes));
                s.run(.4); const auto settling = l.shown(); s.run(4.6); const auto still = l.shown(); s.run(.4);
                if (face && strong) { float tail = 0; for (size_t k = 0; k < KeyCount; ++k) tail = std::max(tail, std::fabs(settling[k]-still[k])); check(tail > .015f, label + "an impact ends before it can be seen"); }
                float moves = 0, other = 0; for (size_t k = 0; k < KeyCount; ++k) { moves = std::max(moves, std::fabs(l.shown()[k] - still[k])); other = std::max(other, std::fabs(l.shown()[k] - before[k])); } if (face) { check(moves < .05f, label + std::string(nameOf(kind)) + ": the face never settled, it still moves by " + std::to_string(moves)); if (kind == Event::Hit) check(other > .01f, label + "a blow leaves the face as it was"); }
                for (Key k : {KeyWorry, KeyWorryL, KeyWorryR, KeyAngry, KeyAngryL, KeyAngryR, KeySmile, KeyTeeth}) check(l.shown()[k] < .02f, label + "the face of the dead hurts");
                for (int k = 0; k < 60 * 12 && !quiet(); ++k) s.show(1 / 60.); check(quiet(), label + "after a blow she never rests again");
            }
            if (face) {
                const auto opens = [&](int bone, int seed) { const float from = num("gape"); const btVector3 d(-1, 0, 0); l.happen(Event::Hit, .6f, &d, bone, seed); float most = 0; for (int k = 0; k < 60; ++k) { s.show(); most = std::max(most, num("gape") - from); } s.run(3); return most; };
                float leg = 0, head = 0; for (int k = 0; k < 6; ++k) { leg += opens(b.calf[0], 60 + k); head += opens(b.head, 70 + k); } check(leg < .5f * head && leg > .05f * head, label + "a shot in the leg opens the mouth by " + std::to_string(leg / 6) + ", one in the head by " + std::to_string(head / 6));
                // A whole magazine adds up to no more than a face can do.
                for (int k = 0; k < 60; ++k) { const btVector3 d(chance_(k), chance_(k + 99), chance_(k + 50)); l.happen(Event::Hit, 1, &d, b.head, k, 1, .2f); s.show(); s.show(); check(num("gape") <= 1.6f && num("lids") >= .1f && num("lids") <= 1.05f && std::fabs(num("eyeYaw")) < 45 && std::fabs(num("eyePitch")) < 40, label + "a volley tears the face apart"); } s.run(2.5);
            }
            // The air goes out of her: the chest goes down with it and comes back, the mouth is open as long as it sounds.
            {
                for (int k = 0; k < 60 * 12 && !quiet(); ++k) s.show(1 / 60.); const float mouth0 = num("gape"); l.happen(Event::Land, .02f, nullptr, -1, 5, .8f, 1.2f); float low = 0, open = 9; for (int k = 0; k < 120; ++k) { s.show(); low = std::min(low, num("chest")); if (k > 20 && k < 70) open = std::min(open, num("gape") - mouth0); } check(low < -.2f * size && low > -.9f * size, label + "the air that goes out moves her chest by " + std::to_string(low)); if (face) check(open > .1f, label + "her mouth shuts while the air goes out: " + std::to_string(open));
                s.run(2.6); check(std::fabs(num("chest")) < .1f * size, label + "without air her chest stays down: " + std::to_string(num("chest")));
            }
            for (int k = 0; k < 60 * 12 && !quiet(); ++k) s.show(1 / 60.);
            // A foot on her chest.
            l.happen(Event::Press, 1, nullptr, b.spine[3], 3); float low = 0; for (int k = 0; k < 60; ++k) { s.show(); low = std::min(low, num("chest")); } check(low < -.2f * size && low > -.8f * size, label + "a foot on the chest moves it by " + std::to_string(low)); s.run(1.4); check(std::fabs(num("chest")) < .12f * size, label + "the chest stays down: " + std::to_string(num("chest")));
            // Nerves.
            if (!a.fingers[0].empty()) {
                s.run(6); const auto curl = [&](int q) { std::array<float, 5> out{}; for (const auto& j : a.fingers[size_t(q)]) { const int up = a.parent[size_t(j.bone)]; const auto& now = s.p->presentationBones; out[size_t(j.finger)] += degrees(now[size_t(up)].getBasis().transpose() * now[size_t(j.bone)].getBasis(), btMatrix3x3::getIdentity()); } return out; };
                const auto still = curl(0), other = curl(1); l.happen(Event::Nerve, 1, nullptr, b.hand[0], 9); std::array<float, 5> most{}; for (int k = 0; k < 40; ++k) { s.show(); const auto now = curl(0); for (size_t q = 0; q < 5; ++q) most[q] = std::max(most[q], std::fabs(now[q] - still[q])); }
                int moved = 0; float furthest = 0; for (float v : most) { moved += v > 12; furthest = std::max(furthest, v); } check(furthest > 40 && furthest < 130, label + "a nerve closes a finger by " + std::to_string(furthest) + " degrees"); check(moved >= 1 && moved <= 2, label + "a nerve of a hand moves " + std::to_string(moved) + " fingers"); check(std::fabs(curl(1)[1] - other[1]) < 1, label + "a nerve moves the other hand"); s.run(1.5); check(std::fabs(curl(0)[1] - still[1]) < 3 && std::fabs(curl(0)[2] - still[2]) < 3, label + "a finger stays closed");
                // In the absence of a Lua finger controller a forearm impact has a staggered, local hand response.
                l.happen(Event::Hit, .8f, nullptr, b.forearm[0], 25);
                float leftPeak = 0, rightPeak = 0;
                for (int k = 0; k < 120; ++k) {
                    s.show(1 / 60.); const auto left = curl(0), right = curl(1);
                    for (size_t q = 0; q < 5; ++q) {
                        leftPeak = std::max(leftPeak, std::fabs(left[q] - still[q]));
                        rightPeak = std::max(rightPeak, std::fabs(right[q] - other[q]));
                    }
                }
                check(leftPeak > 12 && leftPeak < 95 && rightPeak < 2, label + "a local hit moved the wrong fingers");
                check(std::fabs(curl(0)[2] - still[2]) < 3, label + "the affected fingers did not let go");
                l.happen(Event::Stiff, .8f, nullptr, -1, 2); s.run(1); const auto fist = curl(0); int drawn = 0; for (size_t q = 1; q < 5; ++q) drawn += std::fabs(fist[q] - still[q]) > 25; check(drawn == 4, label + "stiff hands are drawn in with " + std::to_string(drawn) + " fingers"); s.run(5.5); check(std::fabs(curl(0)[2] - still[2]) < 4, label + "stiff hands do not open again");
            }
            for (int k = 0; k < 60 * 12 && !quiet(); ++k) s.show(1 / 60.); check(quiet(), label + "after her nerves she never rests again");
        }
        // One who is out: she breathes, and nothing else is hers. Her lids hang half shut, her eyes follow nobody, a blow finds the same flesh as in the
        // dead; and from down to out to dead nothing of her face jumps.
        {
            Stage s(model, 8); auto& l = s.life(); const auto& a = l.anatomy(); const auto num = [&](const char* k) { return l.info().at(k).get<float>(); }; float jump = 0, lids = 0; const auto watch = [&](double t) { for (double k = 0; k < t; k += 1 / 60.) { s.show(1 / 60.); const float now = num("lids"); if (lids > 0 && num("lids") < 1.2f) jump = std::max(jump, std::fabs(now - lids)); lids = now; } };
            InstanceLife::Look look; look.kind = InstanceLife::Look::Point; look.point = a.eyes + a.forward * 40 + a.left * 60; look.interest = 1; look.seconds = 60; l.setLook(look); l.setBody(How::Limp, partsOf(How::Limp), 0); l.setMood(Pain, .4f); l.setMood(Fading, .7f); s.run(3); l.setMood(Awake, 1);
            l.setBody(How::Out, partsOf(How::Out), .5f); l.setMood(Fading, .8f); lids = 0; watch(4); jump = 0; float least = 9, most = 0, deep = -9, shallow = 9, yaw = 0; for (int k = 0; k < 900; ++k) { s.show(1 / 60.); least = std::min(least, num("lids")); most = std::max(most, num("lids")); deep = std::max(deep, num("chest")); shallow = std::min(shallow, num("chest")); yaw = std::max(yaw, std::fabs(num("eyeYaw"))); }
            if (face) check(least > .3f && most < .92f, label + "the lids of one who is out lie between " + std::to_string(least) + " and " + std::to_string(most)); check(deep-shallow > .055f && deep-shallow < .32f, label + "breath outside the fainted range: " + std::to_string(deep-shallow)); if (a.bones.eye[0] >= 0) check(yaw < 6, label + "the eyes of one who is out look by " + std::to_string(yaw)); check(!l.info().at("quiet").get<bool>(), label + "one who is out is taken for dead");
            for (Key k : {KeyWorry, KeyWorryL, KeyWorryR, KeyAngry, KeyAngryL, KeyAngryR}) check(l.shown()[k] < .02f, label + "the face of one who is out hurts");
            const float mouth0 = num("gape"); const btVector3 d(0, 1, 0); l.happen(Event::Hit, .55f, &d, a.bones.head, 4, .3f, .3f); float mouth = 0; for (int k = 0; k < 60; ++k) { s.show(1 / 60.); mouth = std::max(mouth, num("gape") - mouth0); } if (face) check(mouth > .25f, label + "a blow does nothing to the face of one who is out: " + std::to_string(mouth)); s.run(3);
            lids = 0; jump = 0; l.happen(Event::Death, 1, nullptr, -1, 3); watch(.5); l.setBody(How::Dead, partsOf(How::Dead), .3f); watch(4); if (face) check(jump < .12f, label + "her lids jump by " + std::to_string(jump) + " when she dies"); l.setBody(How::Limp, partsOf(How::Limp), .3f); l.setMood(Awake, 1); s.run(3); if (face) check(num("lids") < .6f, label + "one who comes back keeps her eyes shut");
        }
        // The breath she holds under water: full and still, lips shut; it jerks when it wants out; the last gulp ends it. And the breath of
        // one who goes: quick and shallow, then one small one now and then.
        {
            Stage s(model); auto& l = s.life(); const auto num = [&](const char* k) { return l.info().at(k).get<float>(); }; l.setBody(How::Limp, partsOf(How::Limp), 0); s.run(3); l.setMood(Held, .3f); s.run(1.5);
            float low = 9, high = -9; for (int k = 0; k < 360; ++k) { s.show(); low = std::min(low, num("breath")); high = std::max(high, num("breath")); } check(low > .88f && high < 1.1f && l.breathing().inhale > 20, label + "a breath that is held goes from " + std::to_string(low) + " to " + std::to_string(high)); if (face) check(l.shown()[KeyA] < .03f, label + "she holds her breath with an open mouth");
            l.setMood(Held, 1); s.run(1); low = 9; for (int k = 0; k < 720; ++k) { s.show(); low = std::min(low, num("breath")); } check(low < .88f && low > .6f, label + "the breath does not want out: " + std::to_string(low));
            l.setMood(Held, 0); s.run(1.2); check(num("breath") < .5f || l.breathing().inhale < 5, label + "she never lets go of her breath"); l.setMood(Held, 1); s.run(1); l.happen(Event::Gulp, 1, nullptr, -1, 4); s.run(.3); if (face) check(l.shown()[KeyA] > .15f, label + "the last gulp has a shut mouth"); s.run(2.5); check(l.info().at("moods").at("awake").get<float>() < .05f, label + "after the last gulp she is awake");
            const auto count = [&](float fading) { Stage t(model, 21); t.life().setBody(How::Limp, partsOf(How::Limp), 0); t.life().setMood(Fading, fading); t.run(4, 1 / 60.); int n = 0; bool up = false; float top = 0; for (int k = 0; k < 60 * 60; ++k) { t.show(1 / 60.); const float v = t.life().info().at("breath").get<float>(); top = std::max(top, v); if (!up && v > .12f) { up = true; ++n; } if (up && v < .06f) up = false; } return std::pair{n, top}; };
            const auto quick = count(.3f), last = count(1); check(quick.first > 20 && quick.first < 32 && quick.second < .65f, label + "one who begins to go breathes " + std::to_string(quick.first) + " times a minute, " + std::to_string(quick.second)); check(last.first >= 6 && last.first <= 11 && last.second < .4f, label + "one who is nearly gone breathes " + std::to_string(last.first) + " times a minute, " + std::to_string(last.second));
        }
        // Where her mouth is.
        {
            Stage s(model); btVector3 at, way; check(!s.life().mouth(at, way), label + "a mouth nobody has posed is somewhere"); s.show(); const auto& a = s.life().anatomy(); check(s.life().mouth(at, way) && (at - s.life().eyes()).dot(a.up) < -.3f && (at - s.life().eyes()).dot(a.up) > -8 * a.height / 65 && way.dot(a.forward) > .9f && std::fabs(way.length() - 1) < 1e-3f, label + "the mouth is not below the eyes");
        }
        // At ease the ribcage moves more than the shoulders. Out of breath the rhythm still changes. Check actual
        // displacement on the rig, including amplification down a hanging arm.
        {
            struct Seen { float shoulder = 0, chest = 0, hand = 0, tilt = 0, jerk = 0, in = 0, out = 0, rest = 0, every = 0, varies = 0; int breaths = 0; };
            const auto watch = [&](float labour, float percent, uint32_t seed) {
                Stage s(model, seed); s.hang(); auto& l = s.life(); const auto& a = l.anatomy(); const auto& b = a.bones; const float size = a.height / 65; auto& set = shared().settings; set.idle = 0; set.set("breath", percent);
                l.setBody(How::Living, PartBreath, 0); l.setMood(Breath, labour); s.run(8, 1 / 60.);
                Seen out; std::vector<float> up; btVector3 last(0, 0, 0), before(0, 0, 0); const double dt = 1 / 60.; float low = 1e9f, high = -1e9f;
                for (int k = 0; k < 60 * 60; ++k) {
                    s.show(dt); const auto& now = s.p->presentationBones; const auto way = [&](int bone) { return (now[size_t(bone)].getOrigin() - s.pose[size_t(bone)].getOrigin()) / size; };
                    const btVector3 shoulder = (way(b.upperArm[0]) + way(b.upperArm[1])) * .5f; up.push_back(shoulder.dot(a.up)); low = std::min(low, up.back()); high = std::max(high, up.back());
                    out.chest = std::max(out.chest, l.info().at("chest").get<float>() / size); out.hand = std::max(out.hand, way(b.hand[0]).dot(a.left)); out.tilt = std::max(out.tilt, degrees(s.body(b.head, now), s.body(b.head, s.pose)));
                    const btVector3 head = way(b.head) + shoulder; if (k > 1) out.jerk = std::max(out.jerk, float((head - last * 2 + before).length() / (dt * dt))); before = last; last = head;
                }
                // Breath by breath: from one bottom over the top to the next.
                const float line = low + (high - low) * .3f; std::vector<float> tops; size_t from = 0; bool above = false; float top = 0; size_t topAt = 0;
                std::vector<std::pair<size_t, float>> peaks; for (size_t k = 1; k < up.size(); ++k) { if (!above && up[k] > line) { above = true; top = 0; from = k; } if (above && up[k] > top) { top = up[k]; topAt = k; } if (above && up[k] < line * .9f) { above = false; peaks.push_back({topAt, top}); } } (void)from;
                for (const auto& [at, h] : peaks) { tops.push_back(h); out.shoulder += h; }
                out.breaths = int(peaks.size()); if (peaks.size() < 3) return out;
                out.shoulder /= float(peaks.size()); out.every = float(peaks.back().first - peaks.front().first) * float(dt) / float(peaks.size() - 1); for (float h : tops) out.varies += std::fabs(h - out.shoulder) / out.shoulder / float(tops.size());
                size_t rising = 0, falling = 0, resting = 0; for (size_t k = peaks.front().first; k < peaks.back().first; ++k) { const float d = (up[k] - up[k - 1]) / float(dt), quick = out.shoulder * .06f; if (d > quick) ++rising; else if (d < -quick) ++falling; else if (up[k] < out.shoulder * .2f) ++resting; }
                const float all = float(peaks.back().first - peaks.front().first); out.in = float(rising) / all; out.out = float(falling) / all; out.rest = float(resting) / all;
                return out;
            };
            const auto told = [](const Seen& v) { return "shoulder " + std::to_string(v.shoulder) + ", breastbone " + std::to_string(v.chest) + ", hand " + std::to_string(v.hand) + ", head turned " + std::to_string(v.tilt) + ", jerk " + std::to_string(v.jerk) + ", in " + std::to_string(v.in) + ", out " + std::to_string(v.out) + ", rest " + std::to_string(v.rest) + ", every " + std::to_string(v.every) + " s, varies " + std::to_string(v.varies) + ", breaths " + std::to_string(v.breaths); };
            const Seen ease = watch(0, 100, 7), run = watch(1, 100, 7), off = watch(0, 0, 7), twice = watch(0, 200, 7);
            if (f <= 1) std::cout << label << "at ease " << told(ease) << "\n" << label << "out of breath " << told(run) << "\n";
            check(ease.breaths >= 9 && ease.breaths <= 20 && ease.shoulder > .08f && ease.shoulder < .18f, label + "at ease " + told(ease));
            check(ease.chest > .14f && ease.chest < .4f && ease.chest > ease.shoulder && ease.hand < .13f && ease.tilt < .7f, label + "at ease " + told(ease));
            check(ease.in < ease.out && ease.rest > .06f && ease.varies > .04f && ease.jerk < 12, label + "at ease " + told(ease));
            check(run.shoulder > 2.1f * ease.shoulder && run.shoulder < 4.5f * ease.shoulder && run.shoulder < .6f && run.hand < .35f && run.every < .55f * ease.every && run.jerk < 80 && run.tilt < 6, label + "out of breath " + told(run) + "; at ease " + told(ease));
            check(off.shoulder == 0 && off.chest == 0 && off.hand == 0 && off.tilt < .1f, label + "switched off she breathes on: " + told(off));
            check(twice.shoulder > 1.7f * ease.shoulder && twice.shoulder < 2.1f * ease.shoulder, label + "twice the size is " + told(twice));
        }
        // Wherever on the map she is: from the first picture on a life moves nothing further than a breath and a look do, and so does one that
        // begins to breathe again somewhere else. (Her chest once swelled from the map's middle in the first picture of every life.)
        for (How kind : {How::Living, How::Limp, How::Dance}) for (const btVector3& far_ : {btVector3(3000, -2000, 100), btVector3(-15500, 15000, -2000)}) {
            Stage s(model), none(model, 7, false); for (auto* one : {&s, &none}) for (auto& b : one->pose) b.getOrigin() += far_;
            s.life().setBody(kind, partsOf(kind), 0); const float size = s.life().anatomy().height / 65;
            const auto apart = [&] { float most = 0; const auto a = s.p->readVertices(), b = none.p->readVertices(); for (size_t i = 0; i < a->size(); ++i) most = std::max(most, (btVector3((*a)[i].x, (*a)[i].y, (*a)[i].z) - btVector3((*b)[i].x, (*b)[i].y, (*b)[i].z)).length()); return most; };
            for (int k = 0; k < 40; ++k) { s.show(); none.show(); const float d = apart(); check(d < 9 * size, label + "in picture " + std::to_string(k) + " of a life (" + std::string(nameOf(kind)) + ") a vertex is off by " + std::to_string(d)); }
            s.life().setBody(kind, 0, 0); for (int k = 0; k < 60; ++k) { s.show(); none.show(); } for (auto* one : {&s, &none}) for (auto& b : one->pose) b.getOrigin() += btVector3(400, 0, 0);
            s.show(); none.show(); s.life().setBody(kind, partsOf(kind), 0); for (int k = 0; k < 40; ++k) { s.show(); none.show(); const float d = apart(); check(d < 9 * size, label + "in picture " + std::to_string(k) + " after she began to breathe again a vertex is off by " + std::to_string(d)); }
        }
        // When something else takes her body (a blow gives it to the physics) and when she has it back, how she held herself goes and comes
        // softly: the game's pose the same, nothing of her may jump. (Bent over in fear, a hand once went 18 units in one picture.)
        for (Mood mood : {Awake, Pain, Fear}) for (How other : {How::Driven, How::Limp, How::Dead, How::Posed, How::Dance}) {
            Stage s(model, 11); s.hang(); auto& l = s.life(); const float size = l.anatomy().height / 65; l.setBody(How::Living, partsOf(How::Living), 0); if (mood != Awake) l.setMood(mood, .7f); s.run(4, 1 / 60.);
            auto last = s.p->presentationBones; float jump = 0, went = 0; const auto from = last; const auto watch = [&](int pictures) { for (int k = 0; k < pictures; ++k) { s.show(1 / 60.); const auto& now = s.p->presentationBones; for (size_t b = 0; b < now.size(); ++b) { jump = std::max(jump, (now[b].getOrigin() - last[b].getOrigin()).length() / size); went = std::max(went, (now[b].getOrigin() - from[b].getOrigin()).length() / size); } last = now; } };
            l.setBody(other, partsOf(other), .3f); watch(40); const float away = jump; l.setBody(How::Living, partsOf(How::Living), .3f); watch(60);
            check(away < 2.6f && jump < 2.6f, label + "from living to " + std::string(nameOf(other)) + " with the mood " + std::string(nameOf(mood)) + " she jumps by " + std::to_string(away) + ", back by " + std::to_string(jump) + " of " + std::to_string(went));
        }
        // The same with a body the physics has: it starts from the game's pose and falls, turning; what is drawn over it may not jump either.
        for (Mood mood : {Awake, Fear}) {
            Stage s(model, 11); s.hang(); auto& l = s.life(); const float size = l.anatomy().height / 65; l.setBody(How::Living, partsOf(How::Living), 0); if (mood != Awake) l.setMood(mood, .7f); s.run(4, 1 / 60.); const btVector3 blow(-1, 0, 0); l.happen(Event::Hit, .8f, &blow, l.anatomy().bones.spine[3], 5); s.run(.1, 1 / 60.);
            const auto stood = s.pose; const btVector3 middle = stood[0].getOrigin(); const auto over = [&] { std::vector<btVector3> out; for (size_t b = 0; b < s.pose.size(); ++b) out.push_back(s.pose[b].getBasis().transpose() * (s.p->presentationBones[b].getOrigin() - s.pose[b].getOrigin())); return out; };
            auto last = over(); l.setBody(How::Driven, partsOf(How::Driven), .3f); float jump = 0;
            for (int k = 1; k <= 60; ++k) {
                const float t = float(k) / 60; const btQuaternion turn(btVector3(0, 1, 0), 1.5f * t); const btVector3 fall(60 * t, 0, -std::min(30.f, 193 * t * t)); for (size_t b = 0; b < stood.size(); ++b) s.pose[b] = btTransform(turn * stood[b].getRotation(), middle + fall + quatRotate(turn, stood[b].getOrigin() - middle));
                s.show(1 / 60.); const auto now = over(); for (size_t b = 0; b < now.size(); ++b) jump = std::max(jump, (now[b] - last[b]).length() / size); last = now;
            }
            check(jump < 2.8f, label + "taken over by the physics with the mood " + std::string(nameOf(mood)) + " she jumps by " + std::to_string(jump) + " against her body"); float left = 0; for (const auto& v : last) left = std::max(left, v.length() / size); check(left < 4, label + "a second after the take-over she still stands " + std::to_string(left) + " beside her body");
        }
        // Somebody else has her from now on, and its first pictures come before its own pose does: it stands in the model's rest, turned as it was
        // made. Her last pose stays till then. A real pose is never kept back, a rest that stays is drawn after a moment, and without a
        // new owner nothing is left out.
        for (int way = 0; way < 4; ++way) {
            Stage s(model, 5); s.hang(); s.run(1, 1 / 60.); const auto real = s.pose; const auto held = s.p->presentationBones; const btVector3 middle = real[0].getOrigin(); const auto differs = [&](const std::vector<btTransform>& a, const std::vector<btTransform>& b) { float out = 0; for (size_t i = 0; i < a.size(); ++i) out = std::max(out, (a[i].getOrigin() - b[i].getOrigin()).length()); return out; };
            std::vector<btTransform> rest; const btQuaternion turned(btVector3(0, 0, 1), -1.5708f); for (const auto& b : s.p->sourceRig->bones) rest.push_back(btTransform(turned * b.rest.getRotation(), middle + quatRotate(turned, b.rest.getOrigin() - s.p->sourceRig->bones[0].rest.getOrigin())));
            if (way != 3) s.p->handOver(77);
            if (way == 1) { auto other = real; for (auto& t : other) t.getOrigin() += btVector3(5, 0, 0); s.pose = other; s.show(1 / 60.); check(differs(s.p->presentationBones, held) > 4 && !s.p->heldPoses, label + "a real pose of the new owner is kept back"); continue; }
            s.pose = rest; s.show(1 / 60.); const float first = differs(s.p->presentationBones, held);
            if (way == 3) { check(first > 10 && !s.p->heldPoses, label + "a rest is left out though nobody took her"); continue; }
            check(first == 0 && s.p->heldPoses == 1, label + "the rest of a body without a pose is drawn, " + std::to_string(first) + " units off");
            if (way == 0) { s.show(1 / 60.); check(differs(s.p->presentationBones, held) == 0, label + "the second picture of a rest is drawn"); s.pose = real; s.show(1 / 60.); check(differs(s.p->presentationBones, held) < 1 && s.p->heldPoses == 2, label + "after the rest she does not go on where she was"); s.pose = rest; s.show(1 / 60.); check(differs(s.p->presentationBones, held) > 10, label + "once she has a pose a rest is left out"); }
            else { int pictures = 1; while (pictures < 60) { s.show(1 / 60.); ++pictures; if (differs(s.p->presentationBones, held) > 10) break; } check(pictures > 6 && pictures <= 10, label + "a rest that stays is drawn after " + std::to_string(pictures) + " pictures");
                // (And one whose last pose is older than that is drawn as she is at once.)
                s.pose = real; s.show(1 / 60.); s.p->handOver(78); s.time += .3; s.pose = rest; const auto before = s.p->heldPoses; s.show(1 / 60.); check(s.p->heldPoses == before && differs(s.p->presentationBones, held) > 10, label + "a pose of long ago is kept"); }
        }
        // The one too many who lies loses her breath softly and gets it back softly; one who stands keeps hers; and a breath let go drops no head.
        for (How kind : {How::Living, How::Limp}) {
            Stage s(model, 3); auto& l = s.life(); l.setBody(kind, partsOf(kind), 0); s.run(5, 1 / 60.); float step = 0, before = l.info().at("chest").get<float>(); const float size = l.anatomy().height / 65; bool any = false;
            for (int k = 0; k < 600; ++k) { l.allowRest(k % 200 < 100); s.show(1 / 60.); const float now = l.info().at("chest").get<float>(); step = std::max(step, std::fabs(now - before)); any = any || (kind == How::Living && k % 200 > 150 && now > .1f * size); before = now; }
            check(step < .16f * size, label + "the chest of one too many jumps by " + std::to_string(step)); check(kind != How::Living || any, label + "one who stands loses her breath when others breathe");
        }
        // (Who lies still is looked at 22 times a second: her mood falls by a third in one of these steps, her chin may not.)
        for (uint32_t seed = 1; seed <= 8; ++seed) {
            Stage s(model, seed); auto& l = s.life(); const auto& b = l.anatomy().bones; l.setBody(How::Limp, partsOf(How::Limp), 0); l.setMood(Held, .9f); s.run(5 + .31 * seed); l.setMood(Held, 0); btMatrix3x3 last = s.p->presentationBones[size_t(b.head)].getBasis(); float most = 0;
            for (int k = 0; k < 36; ++k) { s.show(); const auto now = s.p->presentationBones[size_t(b.head)].getBasis(); most = std::max(most, degrees(now, last)); last = now; }
            if (std::getenv("TELL")) std::cout << "chin, seed " << seed << ": " << most << " degrees in a picture\n"; check(most < 1.8f, label + "let go of her breath her head drops by " + std::to_string(most) + " degrees in a picture");
        }
        // Fingers at rest curl, from wherever the game's animations leave them. An animation that moves them leads them, a tool's pose on
        // a body that does not move itself stays, and so does a hand that Lua says is another's.
        {
            Stage s(model); const auto& a = s.life().anatomy();
            if (!a.fingers[0].empty()) {
                const int bone = a.fingers[0][4].bone, parent = a.parent[size_t(bone)]; const btQuaternion was = s.pose[size_t(bone)].getRotation();
                const auto local = [&](const std::vector<btTransform>& p) { return (p[size_t(parent)].inverse() * p[size_t(bone)]).getBasis(); };
                const auto bend = [&](float angle) { s.pose[size_t(bone)].setRotation(was * btQuaternion(btVector3(0, 1, 0), angle)); };
                shared().settings.idle = 0; s.run(3); const btMatrix3x3 rest = local(s.p->presentationBones); check(degrees(rest, local(s.pose)) > 4, label + "a hand at rest is flat");
                bend(.15f); s.run(3); check(degrees(local(s.p->presentationBones), rest) < 1, label + "a hand the game leaves elsewhere does not rest as another: " + std::to_string(degrees(local(s.p->presentationBones), rest)));
                for (int k = 0; k < 300; ++k) { bend(.4f * std::sin(k * .035f)); s.show(); } check(degrees(local(s.p->presentationBones), local(s.pose)) < .5f, label + "a finger an animation moves is not left to it");
                bend(1.2f); s.run(3); check(degrees(local(s.p->presentationBones), local(s.pose)) < .1f, label + "fingers the game has put round a gun are moved"); bend(.15f); s.run(3); check(degrees(local(s.p->presentationBones), rest) < 1, label + "a hand does not come back to rest when the gun is gone");
                bend(.5f); s.run(3); s.life().setHands(Grip::Leave, Grip::Auto); s.run(1.5); check(degrees(local(s.p->presentationBones), local(s.pose)) < .1f, label + "a hand of another's is moved");
                s.life().setHands(Grip::Auto, Grip::Auto); s.life().setBody(How::Limp, partsOf(How::Limp), 8); s.run(1.5); check(degrees(local(s.p->presentationBones), local(s.pose)) < .1f, label + "a posed hand is moved");
            }
        }
        // A blow is seen from four metres, a volley folds nobody up, and she comes back; what she feels shows in how she stands.
        {
            Stage s(model, 5); const auto& a = s.life().anatomy(); const auto& b = a.bones; const float size = a.height / 65;
            if (b.neck >= 0 && b.spine[2] >= 0 && b.foot[0] >= 0) {
                shared().settings.idle = 0; s.life().setMood(Awake, 1); s.run(4); auto neck = [&] { return s.p->presentationBones[size_t(b.neck)].getOrigin(); };
                auto lean = [&] { return degrees(s.body(b.spine[3], s.p->presentationBones), btMatrix3x3::getIdentity()); };
                const btVector3 still = neck(), way = -a.forward;
                for (const float strength : {.35f, .9f}) {
                    float most = 0; s.life().happen(Event::Hit, strength, &way, b.spine[2], 3);
                    for (int k = 0; k < 70; ++k) { s.show(); most = std::max(most, (neck() - still).length()); }
                    check(most > (strength < .5f ? 3.5f : 6.f) * size && most < 20 * size, label + "a blow of " + std::to_string(strength) + " moves her by " + std::to_string(most / size)); s.run(5); check((neck() - still).length() < 1.2f * size, label + "she does not come back from a blow: " + std::to_string((neck() - still).length() / size));
                }
                float most = 0; for (int k = 0; k < 30; ++k) { s.life().happen(Event::Hit, 1, &way, b.spine[2], k); for (int q = 0; q < 10; ++q) { s.show(); most = std::max(most, lean()); } }
                check(most < 80, label + "a volley folds her by " + std::to_string(most)); s.run(8); check(lean() < 8, label + "she stays folded: " + std::to_string(lean()));
                for (const Mood m : {Pain, Fear, Sad, Tired}) { s.life().setMood(m, 1); s.run(4); check(lean() > 4 && lean() < 28, label + "a feeling does not show in how she stands: " + std::to_string(lean())); s.life().setMood(m, 0); s.run(5); }
                check(lean() < 2, label + "she keeps the bearing of a feeling that is over");
            }
            shared() = Frame{};
        }
        // A hand goes to a wound: the palm on it, no bone longer than it is, and back without a trace. None that holds something, none
        // that cannot get there.
        if (face) {
            Stage s(model); const auto& a = s.life().anatomy(); const auto& b = a.bones; shared().settings.idle = 0; shared().settings.breath = 0; s.life().setBody(How::Living, 0, 0); s.run(.5);
            auto length = [&](const std::vector<btTransform>& p, int i, int j) { return (p[size_t(i)].getOrigin() - p[size_t(j)].getOrigin()).length(); };
            check(!s.life().reachFor(-1, b.foot[0], 3, 1) && !s.life().reachFor(0, b.upperArm[0], 3, 1), label + "a hand reaches a foot, or its own arm");
            s.life().setHands(Grip::Grip, Grip::Grip); check(!s.life().reachFor(-1, b.spine[2], 3, 1), label + "a hand lets a weapon go"); s.life().setHands(Grip::Grip, Grip::Auto);
            const btVector3 blow(0, 1, 0); s.life().happen(Event::Hit, .4f, &blow, b.spine[2], 5); s.run(4);
            check(s.life().reachFor(-1, b.spine[2], 2, 1), label + "no hand goes to the belly");
            double most = 0; auto before = s.p->presentationBones[size_t(b.hand[1])].getOrigin();
            for (int k = 0; k < 480; ++k) {
                s.show(); const auto& now = s.p->presentationBones; const auto at = now[size_t(b.hand[1])].getOrigin(); most = std::max(most, double((at - before).length())); before = at;
                check(std::fabs(length(now, b.upperArm[1], b.forearm[1]) - length(s.pose, b.upperArm[1], b.forearm[1])) < .02f && std::fabs(length(now, b.forearm[1], b.hand[1]) - length(s.pose, b.forearm[1], b.hand[1])) < .02f, label + "an arm grows");
                if (k == 200) { const btVector3 palm = at + (s.body(b.hand[1], now) * a.along[1]) * a.palmWay[1], wound = now[size_t(b.spine[2])].getOrigin(), way = palm - wound; const btVector3 faces = s.body(b.hand[1], now) * a.palm[1]; check(way.length() < 9 * a.height / 65 && way.length() > 3 * a.height / 65 && faces.dot(way.normalized()) < -.5f, label + "the palm is not on the wound: " + std::to_string(way.length())); check((now[size_t(b.hand[0])].getOrigin() - s.pose[size_t(b.hand[0])].getOrigin()).length() < .5f, label + "the hand with the weapon moves"); }
            }
            check(most < 2.2f * a.height / 65, label + "a hand jumps " + std::to_string(most)); s.life().setHands(Grip::Auto, Grip::Auto); s.run(1); check((s.p->presentationBones[size_t(b.hand[1])].getOrigin() - s.pose[size_t(b.hand[1])].getOrigin()).length() < .01f, label + "a hand stays where the wound was");
            // Across to the other arm, and to the belly: in front of the trunk all the way, never through it.
            s.hang();
            s.run(1);
            for (const int bone : {b.upperArm[0], b.upperArm[1], b.forearm[0], b.spine[1]}) for (int from = 0; from < 2; ++from) {
                const btVector3 way = from ? btVector3(.8f, bone == b.upperArm[1] ? -.6f : .6f, 0) : btVector3(1, 0, 0); if (!s.life().reachFor(-1, bone, 2, .8f, &way)) { check(bone == b.forearm[0], label + "no hand goes across to bone " + std::to_string(bone)); continue; }   // (a forearm that hangs may be too far)
                float deepest = 0; for (int k = 0; k < 330; ++k) {
                    s.show(); const auto& now = s.p->presentationBones; const btVector3 hips = now[size_t(b.pelvis)].getOrigin(), spine = now[size_t(b.neck)].getOrigin() - hips; const float size = a.height / 65;
                    for (int q = 0; q < 2; ++q) for (float u : {0.f, .25f, .5f, .75f, 1.f}) {
                        const btVector3 at = now[size_t(b.forearm[q])].getOrigin().lerp(now[size_t(b.hand[q])].getOrigin(), u); const float along = (at - hips).dot(spine) / spine.length2(); if (along < 0 || along > .95f) continue;
                        const btVector3 r = at - (hips + spine * along); const float x = r.dot(a.forward) / (4.2f * size), y = r.dot(a.left) / (5.6f * size); deepest = std::max(deepest, 1 - std::sqrt(x * x + y * y));
                    }
                }
                check(deepest < .25f, label + "a forearm goes through her, " + std::to_string(deepest) + " deep, to bone " + std::to_string(bone)); s.life().letGo(); s.run(1.5);
            }
            // To the side of her head, and to her neck from behind: the palm on it each time, with the head where it is by then.
            for (const auto& [bone, way] : {std::pair{b.head, btVector3(.1f, -1, .1f)}, {b.head, btVector3(.1f, 1, .1f)}, {b.neck, btVector3(-1, -.3f, 0)}}) {
                s.life().setMood(Curious, 1); const int q = way.y() < 0 ? 1 : 0; check(s.life().reachFor(-1, bone, 2, .25f, &way), label + "no hand goes to her head"); s.run(1.6);
                const auto& now = s.p->presentationBones; const btVector3 palm = now[size_t(b.hand[q])].getOrigin() + (s.body(b.hand[q], now) * a.along[q]) * a.palmWay[q], from = palm - now[size_t(bone)].getOrigin();
                const btVector3 n = (bone == b.head ? s.body(b.head, now) : btMatrix3x3::getIdentity()) * (a.forward * way.x() + a.left * way.y() + a.up * way.z()).normalized();
                check(from.dot(n) > 1.5f * a.height / 65 && (s.body(b.hand[q], now) * a.palm[q]).dot(n) < -.7f, label + "the palm is not where her head is"); s.life().letGo(); s.run(2);
            }
            shared() = Frame{};
        }
        // Her weight goes from leg to leg over feet that stay, and not while she walks or with everything set to rest.
        {
            Stage s(model, 11); const auto& b = s.life().anatomy().bones; const float size = s.life().anatomy().height / 65;
            if (b.foot[0] >= 0 && b.calf[0] >= 0 && b.thigh[0] >= 0) {
                float left = 0, right = 0, foot = 0, fastest = 0; btVector3 before(0, 0, 0);
                auto hips = [&] { return s.p->presentationBones[size_t(b.pelvis)].getOrigin() - s.pose[size_t(b.pelvis)].getOrigin(); };
                for (int k = 0; k < 120 * 90; ++k) {
                    s.show(); const btVector3 h = hips(); const float y = h.dot(s.life().anatomy().left) / size; left = std::max(left, y); right = std::min(right, y); if (k > 5) fastest = std::max(fastest, (h - before).length() * 120 / size); before = h;
                    for (int q = 0; q < 2; ++q) foot = std::max(foot, (s.p->presentationBones[size_t(b.foot[q])].getOrigin() - s.pose[size_t(b.foot[q])].getOrigin()).length());
                }
                check(left > .5f && right < -.5f && left < 2 && right > -2, label + "her weight does not go from leg to leg: " + std::to_string(left) + " " + std::to_string(right)); check(foot < .25f * size, label + "a foot slides under her weight by " + std::to_string(foot)); check(fastest < 3, label + "her weight jumps: " + std::to_string(fastest));
                for (int k = 0; k < 600; ++k) { for (auto& t : s.pose) t.getOrigin() += btVector3(0, -.7f, 0); s.show(); if (k > 480) check(hips().length() < .12f * size, label + "her weight goes from leg to leg while she walks"); }
                shared().settings.idle = 0; s.run(3); s.show(); check(hips().length() < .01f, label + "she does not stand still when she is to"); shared() = Frame{};
            }
        }
        // Bones a carrier does not have, whatever asks for them.
        { Stage s(model); s.run(.1); const btVector3 d(1, 0, 0); for (int bone : {int(s.pose.size()) - 1, int(s.pose.size()), 63, 255}) { s.life().happen(Event::Hit, 1, &d, bone, 5); check(!s.life().reachFor(-1, bone, 1, 1) || size_t(bone) < s.pose.size(), label + "a hand reaches a bone she does not have"); s.life().setLook({InstanceLife::Look::Self, btVector3(0, 0, 0), bone, .8f, 1}); s.run(.3); for (const auto& t : s.p->presentationBones) check(finite(t), label + "a bone she does not have breaks her"); } }
        // At rest with all her parts: one clock, and only what one could see; beyond the nearest few nothing but the lids; and
        // nothing at all for who is posed, dead for a while or switched off.
        {
            // Seen from four metres on a picture of 1080 lines.
            Stage s(model); shared().eyeKnown = true; shared().pixels = 720; shared().eye = s.p->sourceRig->bones[0].rest.getOrigin() + btVector3(150, 0, 30); s.life().setBody(How::Limp, partsOf(How::Limp), 0); s.run(10); size_t bones = 0, faces = 0; const int frames = 120 * 30;
            auto before = s.p->presentationBones; auto face = s.life().faceVersion();
            for (int k = 0; k < frames; ++k) { s.show(); bones += !same(before, s.p->presentationBones); before = s.p->presentationBones; faces += face != s.life().faceVersion(); face = s.life().faceVersion(); }
            std::cout << label << "at rest the skeleton changes in " << bones * 100 / size_t(frames) << " % of the frames, the face in " << faces * 100 / size_t(frames) << " %\n";
            check(bones > 10 && bones < size_t(frames) / 9, label + "at rest the skeleton changes in " + std::to_string(bones) + " of " + std::to_string(frames) + " frames");
            s.life().allowRest(false); s.run(2); before = s.p->presentationBones; face = s.life().faceVersion(); faces = 0;
            for (int k = 0; k < frames; ++k) { s.show(); faces += face != s.life().faceVersion(); face = s.life().faceVersion(); check(same(before, s.p->presentationBones), label + "one who may not move at rest moves"); }
            check(faces > 5 || !s.life().anatomy().has(KeyBlink), label + "one who may not move at rest does not even blink");
            for (int way = 0; way < 3; ++way) {
                Stage q(model, uint32_t(20 + way)); q.life().setBody(way == 0 ? How::Posed : way == 1 ? How::Dead : How::Living, way == 0 ? 0u : partsOf(way == 1 ? How::Dead : How::Living), .2f); if (way == 2) shared().settings.on = 0;
                q.run(20); for (int k = 0; k < 100; ++k) { q.show(); check(q.life().cost() == 0, label + "who is to do nothing costs " + std::to_string(q.life().cost()) + " ms, case " + std::to_string(way)); }
                shared() = Frame{}; q.life().setBody(How::Living, partsOf(How::Living), .1f); q.life().setMood(Awake, 1); q.run(1); check(q.life().cost() > 0 && !same(q.p->presentationBones, q.pose), label + "she does not come back to life, case " + std::to_string(way));
            }
        }
        // A hand that lies on a wound lies still on it, wherever the blow came from and however her trunk sways.
        if (face) {
            Random q; q.seed = 4711; int laid = 0; float turned = 0, went = 0;
            for (uint32_t seed = 1; seed <= 40; ++seed) {
                Stage s(model, seed); const auto& b = s.life().anatomy().bones; s.hang(); s.run(.6, 1 / 60.); const int places[] = {b.pelvis, b.spine[0], b.spine[1], b.spine[2], b.spine[3], b.clavicle[0], b.clavicle[1], b.neck, b.upperArm[0], b.upperArm[1], b.thigh[0], b.thigh[1]};
                const int bone = places[q.below(12)]; const float around = q(0, 6.283f); const btVector3 way(std::cos(around), std::sin(around), q(-.3f, .3f)); s.life().happen(Event::Hit, .5f, &way, bone, int(seed)); s.run(.8, 1 / 60.);
                if (!s.life().reachFor(-1, bone, 7, .8f)) continue;
                ++laid; const auto still = s.pose; auto step = [&](int k) { s.pose = still; s.swing(b.spine[1], btQuaternion(btVector3(0, 0, 1), .07f * std::sin(k * .045f)) * btQuaternion(btVector3(1, 0, 0), .05f * std::sin(k * .031f))); s.show(1 / 60.); };
                for (int k = 0; k < 100; ++k) step(k);
                auto hand = [&](int h) { return s.p->presentationBones[size_t(bone)].inverse() * s.p->presentationBones[size_t(b.hand[h])]; }; btTransform before[2] = {hand(0), hand(1)}; const bool right = s.life().info().at("hands").at("right").at("reach").get<float>() > .5f;
                for (int k = 100; k < 380; ++k) { step(k); const btTransform now = hand(right); turned = std::max(turned, degrees(now.getBasis(), before[right].getBasis())); went = std::max(went, (now.getOrigin() - before[right].getOrigin()).length() * 65 / s.life().anatomy().height); before[right] = now; }
            }
            check(laid > 25 && turned < 6 && went < .6f, label + "of " + std::to_string(laid) + " hands on a wound one turns by " + std::to_string(turned) + " degrees or goes " + std::to_string(went) + " units in a frame");
        }
        // Who lies still turns her head evenly, not in the steps of her slow clock.
        {
            const float pixels = 938, away = 80; int turns = 0, coarse = 0; std::string which;
            for (uint32_t seed = 1; seed <= 8; ++seed) {
                Stage s(model, seed); const auto& a = s.life().anatomy(); const auto& b = a.bones; shared().eyeKnown = true; shared().pixels = pixels; shared().eye = a.eyes + a.forward * away; s.life().setBody(How::Limp, partsOf(How::Limp), 0); s.run(3);
                const float lever = 10 * a.height / 65 * pixels / away * SIMD_RADS_PER_DEG;
                for (int side = 0; side < 4; ++side) {
                    InstanceLife::Look l; l.kind = InstanceLife::Look::Point; l.point = a.eyes + a.forward * 80 + a.left * (side & 1 ? 60.f : -60.f); l.interest = .9f; s.life().setLook(l); auto before = s.p->presentationBones[size_t(b.head)]; const auto since = before; std::vector<float> steps;
                    for (int k = 0; k < 144; ++k) { s.show(); const auto now = s.p->presentationBones[size_t(b.head)]; steps.push_back(degrees(now.getBasis(), before.getBasis()) * lever); before = now; }
                    if (degrees(before.getBasis(), since.getBasis()) * lever < 4) continue;
                    float even = 0, most = 0; for (size_t i = 0; i + 12 <= steps.size(); ++i) { float sum = 0; for (int j = 0; j < 12; ++j) sum += steps[i + size_t(j)]; even = std::max(even, sum / 12); } for (float x : steps) most = std::max(most, x);
                    ++turns; if (most > 3 * even && most > 2) { ++coarse; which += " (seed " + std::to_string(seed) + ", look " + std::to_string(side) + ":"; for (size_t i = 0; i < steps.size(); ++i) if (steps[i] > 0) which += " " + std::to_string(i) + "=" + std::to_string(steps[i]).substr(0, 4); which += ")"; }
                }
            }
            check(turns > 4 && coarse == 0, label + "of " + std::to_string(turns) + " turns of a resting head " + std::to_string(coarse) + " go in steps" + which); shared() = Frame{};
        }
        // Who died far away is as dead as any other when one comes near.
        if (!Stage(model).life().anatomy().fingers[0].empty()) {
            float closed[2]; for (int far_ = 0; far_ < 2; ++far_) {
                Stage s(model); const auto& a = s.life().anatomy(); shared().eyeKnown = true; shared().pixels = 938; shared().eye = btVector3(far_ ? 6000.f : 80.f, 0, 60); s.life().setBody(How::Dead, partsOf(How::Dead), .3f); s.run(25); shared().eye = btVector3(80, 0, 60); s.run(6);
                const size_t i = size_t(a.fingers[0][4].bone), up = size_t(a.parent[i]); closed[far_] = degrees((s.p->presentationBones[up].inverse() * s.p->presentationBones[i]).getBasis(), (s.pose[up].inverse() * s.pose[i]).getBasis()); shared() = Frame{};
            }
            check(std::fabs(closed[0] - closed[1]) < 2, label + "the hand of one who died far away is off by " + std::to_string(closed[1] - closed[0]) + " degrees");
        }
        // Who got her life far away and is then approached, at any frame.
        for (int far_ = 1; far_ < 18; ++far_) {
            Stage s(model); shared().eyeKnown = true; shared().pixels = 700; shared().eye = btVector3(6000, 0, 60); s.run(far_ / 120. - .001); shared().eye = btVector3(80, 0, 60); s.run(1);
            for (const auto& t : s.p->presentationBones) check(finite(t), label + "she breaks when one comes near"); shared() = Frame{};
        }
        // One layer after another: no face of the old one is left.
        {
            Stage s(model); s.life().setMood(Pain, 1); s.run(2); (void)s.p->livedMorphs(); s.p->life = std::make_unique<InstanceLife>(*s.p, 8); s.p->life->setBody(How::Posed, 0, 0);
            check(s.p->livedMorphs() == s.p->morphWeights, label + "a new life begins with the old one's face");
        }
        // Physical fingers have her hands for themselves.
        {
            Stage s(model); s.p->hands = std::make_unique<hands::InstanceHands>(*s.p);
            if (s.p->hands->usable()) { s.run(1.5); const auto& a = s.life().anatomy(); for (const auto& j : a.fingers[0]) { const size_t i = size_t(j.bone), p = size_t(a.parent[i]); check(degrees((s.p->presentationBones[p].inverse() * s.p->presentationBones[i]).getBasis(), (s.pose[p].inverse() * s.pose[i]).getBasis()) < .1f, label + "the layer moves a physical finger"); } }
            s.p->hands.reset();
        }
        // A standing foot that the game lets tremble stands still; a step and a walk are followed.
        {
            Stage s(model, 3); const auto& b = s.life().anatomy().bones; const float size = s.life().anatomy().height / 65;
            if (b.foot[0] >= 0 && b.calf[0] >= 0 && b.thigh[0] >= 0) {
                s.run(2); const btVector3 stood = s.pose[size_t(b.foot[0])].getOrigin(); auto foot = [&] { return s.p->presentationBones[size_t(b.foot[0])].getOrigin(); }; btVector3 before = foot(); float most = 0;
                for (int k = 0; k < 600; ++k) { s.pose[size_t(b.foot[0])].setOrigin(stood + (k / 40 % 2 ? btVector3(.3f, .25f, .15f) * size : btVector3(0, 0, 0))); s.show(); most = std::max(most, (foot() - before).length() / size); before = foot(); }
                check(most < .03f, label + "a standing foot jumps by " + std::to_string(most));
                for (int k = 0; k < 60; ++k) { s.pose[size_t(b.foot[0])].setOrigin(stood + btVector3(0, .07f * float(k), 0) * size); s.show(); } check((foot() - s.pose[size_t(b.foot[0])].getOrigin()).length() < 1.3f * size, label + "a step is not followed");
                s.pose[size_t(b.foot[0])].setOrigin(stood); s.run(1);
                Stage plain(model, 3, false); plain.time = s.time; plain.pose = s.pose; plain.run(.2); s.run(.2);     // (the pose is smoothed on its way in: against one without a life)
                for (int k = 0; k < 240; ++k) { for (auto* one : {&s, &plain}) { for (auto& t : one->pose) t.getOrigin() += btVector3(0, 0, k < 120 ? 1.4f : -1.4f) * size; one->show(); } const float behind = (foot() - plain.p->presentationBones[size_t(b.foot[0])].getOrigin()).length() / size; check(behind < .3f, label + "a lift leaves her foot behind by " + std::to_string(behind) + ", frame " + std::to_string(k)); }
                for (int k = 0; k < 240; ++k) { for (auto& t : s.pose) t.getOrigin() += btVector3(0, -.7f, 0) * size; s.show(); if (k > 120) check((foot() - s.pose[size_t(b.foot[0])].getOrigin()).length() < .3f * size, label + "a foot stays behind her walk"); }
            }
        }
        // Out of sight for a while: she is as she is by then, not as she was when one looked away.
        {
            Stage s(model); s.life().setMood(Pain, 1); const btVector3 d(1, 0, 0); s.life().happen(Event::Hit, 1, &d, 4, 3); s.run(.3); s.life().setMood(Pain, 0); s.show(40); s.show();
            const auto info = s.life().info(); check(info.at("moods").at("pain").get<float>() == 0 && info.at("acts").empty(), label + "a pain waits until somebody looks");
        }
        // An error ends the layer, not the character.
        {
            Stage s(model); s.life().setMood(Pain, 1); s.run(1); s.life().fail("a test"); s.show(); check(same(s.p->presentationBones, s.pose) && s.p->livedMorphs() == s.p->morphWeights && s.p->snapshot, label + "a failed life still shows");
        }
        // What a face shows: each feeling its own, pain shuts the lids from below as well, a blink always shuts, and a smile and a
        // blink never go past shut.
        if (face) {
            shared() = Frame{}; const auto shut = [](const Stage& s) { const auto& w = s.p->life->shown(); const auto& c = s.p->life->anatomy().closes; return w[KeyBlink] + std::max(w[KeyBlinkL] * c[KeyBlinkL], w[KeyBlinkR] * c[KeyBlinkR]) + w[KeySmile] * c[KeySmile]; };
            Stage s(model); shared().settings.idle = 0; auto& l = s.life(); const auto& w = l.shown();
            l.setMood(Pain, 1); s.run(1.2); check(w[KeyWorry] * l.anatomy().travel[KeyWorry] > .25f && w[KeySmile] > .15f && w[KeyCornerDown] > 0, label + "pain does not show");
            l.setMood(Pain, 0); s.run(14); l.setMood(Joy, 1); s.run(2); check(w[KeyCornerUp] > .5f && w[KeySmile] > .3f && w[KeyWorry] < .05f && w[KeyCornerDown] < .05f, label + "joy does not show, or pain stays");
            for (Mood m : {Pain, Joy, Tired}) { l.setMood(Joy, 0); l.setMood(m, 1); s.run(8); l.happen(Event::Blink, 0, nullptr, -1, 1); float most = 0; for (int k = 0; k < 60; ++k) { s.show(); most = std::max(most, shut(s)); } check(most > .97f && most < 1.03f, label + "a blink shuts to " + std::to_string(most)); l.setMood(m, 0); }
            s.run(12); l.setMood(Awake, 0); s.run(5); check(shut(s) > .97f, label + "asleep her eyes are open"); l.setMood(Awake, 1); s.run(4);
            // Somebody else's face stays theirs, and is given back.
            s.p->morphWeights[size_t(l.anatomy().morph[KeyAngry])] = .5f; l.setMood(Pain, 1); s.run(1); check(w[KeyWorry] < .02f && w[KeySmile] > .1f, label + "the brows somebody holds are moved, or the lids nobody holds are not"); s.p->morphWeights[size_t(l.anatomy().morph[KeyAngry])] = 0; s.run(4); check(w[KeyWorry] > .2f, label + "brows that were given back do nothing");
            // Lips to a sound, and to a track of shapes: shut where it says so.
            l.setMood(Pain, 0); s.run(12); l.speak(std::string(60, char(230)), 30, 3, Voice::Cry, 0); s.run(.5); check(w[KeyA] * l.anatomy().travel[KeyA] > .12f, label + "a cry with a shut mouth"); l.hush(); s.run(.5); check(w[KeyA] < .1f, label + "a mouth that stays open");
            std::string track; for (int k = 0; k < 100; ++k) track += char(k % 20 < 10 ? 0x1f : 0x60); l.speak(track, 50, 0, Voice::Lips, 0); float open = 0, closed = 1; for (int k = 0; k < 200; ++k) { s.show(); if (k > 60) { open = std::max(open, w[KeyA]); closed = std::min(closed, w[KeyA]); } } check(open > .5f && closed < .06f, label + "lips do not meet: " + std::to_string(open) + " " + std::to_string(closed));
            // Far off nothing small is written: the same second of a feeling costs fewer changes.
            auto writes = [&](float pixels) { Stage q(model, 5); shared().eye = btVector3(60, 0, 60); shared().eyeKnown = true; shared().pixels = pixels; q.life().setMood(Pain, .7f); q.run(1); const auto v = q.life().faceVersion(); q.run(10); return q.life().faceVersion() - v; };
            const auto near_ = writes(4000), far_ = writes(120); check(far_ < near_ && near_ < 700, label + "changes near and far: " + std::to_string(near_) + ", " + std::to_string(far_)); std::cout << label << "a hurt face changes in " << near_ * 100 / 1200 << " % of the frames close by, in " << far_ * 100 / 1200 << " % far off\n"; shared() = Frame{};
        }
        // Breaths in time for whoever plays their sound.
        {
            Stage s(model); s.run(2); int in = 0; for (int k = 0; k < 2400; ++k) { const auto b = s.life().breathing(); check(b.rate > 5 && b.rate < 60 && b.inhale >= 0 && b.inhale < 12 && b.exhale >= 0 && b.exhale < 14, label + "a breath is due at an impossible time"); if (b.inhale < 1 / 120.) ++in; s.show(); }
            check(in >= 3 && in <= 9, label + std::to_string(in) + " breaths in twenty seconds at ease");
        }
        // What it costs, on one thread.
        {
            Stage s(model); s.life().setMood(Fear, .5f); s.run(1); double ms = 0; for (int k = 0; k < 2000; ++k) { s.show(); ms += s.life().cost(); }
            // And on the game's thread: the pose of a frame with her life on it, and without.
            Stage plain(model, 7, false); plain.run(1); double took[2] = {0, 0}; int which = 0;
            for (Stage* one : {&s, &plain}) { for (int k = 0; k < 2000; ++k) { one->time += 1 / 120.; if (one->p->life) one->p->life->step(*one->p, shared()); const auto began = std::chrono::steady_clock::now(); one->p->submitPresentationPose(one->pose, one->time, ++one->frame); took[which] += std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now() - began).count(); } ++which; }
            std::cout << label << "a step of the layer takes " << ms / 2000 * 1000 << " us, a pose with it " << took[0] / 2000 << " us, without " << took[1] / 2000 << " us\n";
        }
    }
    shutdownJobs(); std::cout << checks << " checks of the life layer passed\n"; return 0;
} catch (const std::exception& e) { std::cerr << "FAIL " << e.what() << "\n"; shutdownJobs(); return 1; } }
