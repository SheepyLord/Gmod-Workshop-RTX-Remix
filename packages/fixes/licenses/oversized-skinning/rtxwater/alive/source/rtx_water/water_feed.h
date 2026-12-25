// SPDX-License-Identifier: GPL-2.0-only
// What the renderer is told of the water beyond its meshes: where it lies, how high its waves
// stand, where white water is made and where drops land (rtx_water_api.h, MIT, the renderer's own
// header, kept here byte for byte), and how wet things are that the game draws itself
// (rtx_wet_api.h, the same). The functions are plain exports of the renderer's d3d9.dll, looked up
// by name: an older renderer has none of them, and the water is drawn as before.
#pragma once

#include "rtx_water_api.h"
#include "rtx_wet_api.h"

#include <windows.h>

struct WaterFeed {
	rtxwater_SetSurfaceFn setSurface = nullptr;
	rtxwater_SetWavesFn setWaves = nullptr;
	rtxwater_AddFoamFn addFoam = nullptr;
	rtxwater_AddDropsFn addDrops = nullptr;
	rtxwater_CreateMovingMeshFn createMovingMesh = nullptr;
	rtxwet_SetFn setWet = nullptr;
	rtxwet_SetBodyFn setWetBody = nullptr;
	rtxwet_SetZonesFn setWetZones = nullptr;   // from version 2 on: where on a thing it is wet

	void find(HMODULE renderer) {
		*this = {};
		const auto get = [&](const char* name) { return renderer ? GetProcAddress(renderer, name) : nullptr; };
		createMovingMesh = reinterpret_cast<rtxwater_CreateMovingMeshFn>(get("rtxwater_CreateMovingMesh"));
		const auto wet = reinterpret_cast<rtxwet_GetApiVersionFn>(get("rtxwet_GetApiVersion"));
		if (const uint32_t known = wet ? wet() : 0) {
			setWet = reinterpret_cast<rtxwet_SetFn>(get("rtxwet_Set"));
			setWetBody = reinterpret_cast<rtxwet_SetBodyFn>(get("rtxwet_SetBody"));
			if (known >= 2) setWetZones = reinterpret_cast<rtxwet_SetZonesFn>(get("rtxwet_SetZones"));
		}
		const auto version = reinterpret_cast<rtxwater_GetApiVersionFn>(get("rtxwater_GetApiVersion"));
		if (!version || version() < RTXWATER_API_VERSION) return;
		setSurface = reinterpret_cast<rtxwater_SetSurfaceFn>(get("rtxwater_SetSurface"));
		setWaves = reinterpret_cast<rtxwater_SetWavesFn>(get("rtxwater_SetWaves"));
		addFoam = reinterpret_cast<rtxwater_AddFoamFn>(get("rtxwater_AddFoam"));
		addDrops = reinterpret_cast<rtxwater_AddDropsFn>(get("rtxwater_AddDrops"));
	}
	// The renderer knows water from glass by its category.
	bool knowsWater() const { return setSurface && setWaves; }
	bool showsWet() const { return setWet && setWetBody; }
};
