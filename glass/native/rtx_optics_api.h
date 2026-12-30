/* SPDX-License-Identifier: MIT */
/* Optical materials: d3d9.dll's rtxoptics_* exports. A game says what the things are made of that it draws with certain textures: clear or
   colored glass, water, ice, diamond, frosted glass, or a metal that mirrors. The texture is only a name then, its picture is not used. The ray
   tracer bends and mirrors light at such things as the numbers say, with the colors of the spectrum, and throws the light that they gather onto
   what stands around them (caustics, rtx.gmod.caustics.*).
   A body has to be closed and its triangles have to look outwards; smooth faces need smooth normals. A thing that is not closed is drawn all
   the same, but its light may be wrong.
   Plain C; the modules that call it keep a byte-identical copy. */
#ifndef RTXOPTICS_API_H
#define RTXOPTICS_API_H
#include <stdint.h>

#define RTXOPTICS_API_VERSION 1u
#define RTXOPTICS_MATERIALS 256u /* at most so many at a time */

/* Results: RTXOPTICS_OK, or why the call did nothing. */
enum { RTXOPTICS_OK = 0, RTXOPTICS_E_ARGUMENT = 1, RTXOPTICS_E_NO_DEVICE = 2 };

enum {
  RTXOPTICS_METAL = 1,        /* a mirror or a polished metal. Without it: something that light goes through */
  RTXOPTICS_NO_CAUSTICS = 2   /* its light on other things is left out; it goes straight on, tinted */
};

typedef struct rtxoptics_Material {
  uint32_t structSize;    /* sizeof(rtxoptics_Material) */
  uint32_t flags;         /* RTXOPTICS_* */
  uint64_t texture;       /* XXH64, seed 0, of the largest mip of the color texture that the game draws the thing with, as the renderer has it */
  float refractiveIndex;  /* 1 to 3, for yellow light (588 nm): water 1.333, window glass 1.517, diamond 2.417. Metal: not used */
  float dispersion;       /* the refractive index for blue (486 nm) less that for red (656 nm), 0 to 0.2: water 0.006, window glass 0.008,
                             lead crystal 0.017, diamond 0.025. 0 has no colors; more than nature has is allowed */
  float color[3];         /* sRGB, 0 to 1. Glass: the color that white light has after `distance` in it. Metal: the color that it mirrors */
  float distance;         /* units of the game, more than 0 */
  float roughness;        /* 0 polished, 0.3 frosted, 1 quite dull */
  float wall;             /* units; 0: solid. Else the body is hollow and its walls are this thick, as a bulb's: light goes on straight */
} rtxoptics_Material;

#ifdef __cplusplus
extern "C" {
#endif
/* RTXOPTICS_API_VERSION of the renderer. Missing in older renderers: then nothing of this is there. */
typedef uint32_t (*rtxoptics_GetApiVersionFn)(void);
/* The whole list of materials from now on, in the place of the one before; NULL or 0 forgets them all. Any thread, copied; it counts from the
   next frame on. Call it when something changes, not in every frame. Numbers that are not finite refuse the call; others are limited to what
   is written above. */
typedef int (*rtxoptics_SetMaterialsFn)(const rtxoptics_Material* materials, uint32_t count);
#ifdef __cplusplus
}
#endif
#endif
