// SPDX-License-Identifier: GPL-2.0-only
#pragma once

// Rigid models on the engine's hardware path (r_hwskin_rigid, the twenty-fifth native patch).
//
// The RTX package's session settings hold mat_softwareskin 1. In a start with cheats on (a map from the console or the
// command line) studiorender therefore skinned every model on the CPU each frame and drew it from a dynamic vertex
// buffer in world space. A model of one bone (a $staticprop: every static prop and most props) has nothing to skin:
// the hardware path draws it from its static vertex buffer with the bone's matrix as the world matrix, which is how
// every model is drawn in a start from the main menu, where GMod's New Game puts mat_softwareskin back to 0. On a
// prop-dense map (gm_frutiger_aero, 3,738 static props) the skinning took most of the render thread, and the runtime
// hashed every prop's rewritten vertices again each frame.
namespace RigidDraw {

// studiorender's config (CStudioRender::m_pRC) byte 0x24, bit 1: bSoftwareSkin, which R_StudioDrawMesh and
// R_StudioDrawDynamicMesh read for each mesh.
constexpr int ConfigSoftwareSkinByte = 0x24;
constexpr unsigned char SoftwareSkinBit = 0x02;

// The software-skin byte a model's draw runs with. engineByte is the value the engine set, before any draw of ours
// changed it. A model of exactly one bone draws without the software-skin bit while the switch is on; every other
// model, and one whose bone count is unknown (-1), keeps the engine's byte.
constexpr unsigned char DrawByte(bool enabled, int modelBones, unsigned char engineByte) {
    return (enabled && modelBones == 1) ? static_cast<unsigned char>(engineByte & ~SoftwareSkinBit) : engineByte;
}

} // namespace RigidDraw
