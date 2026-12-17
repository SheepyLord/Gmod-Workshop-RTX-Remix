#pragma once
// Physical fingers: building a character's hands from its PMX and carrier (hand_model.cpp); the solver is core.hpp.
#include "core.hpp"
#include "../runtime.hpp"
#include "../rig.hpp"
#include <memory>

namespace mmd::hands {
// Builds both hands from the model and its carrier's bone choice. Never throws for a hand it cannot
// build: that hand's `problem` says why.
std::shared_ptr<const HandModel> buildHandModel(const Model&, const Rig&);
// Per PMX bone: 1 when the hair and clothing physics move it (directly or through a parent), soft body parts excepted.
std::vector<uint8_t> physicsMovedBones(const Model&);
}
