/* SPDX-License-Identifier: MIT */
/* Water for the ray tracer (GMod): d3d9.dll's rtxwater_* exports. A game's water module tells the renderer where its
   water lies, how high its waves stand, where white water is made and where drops land. The renderer bends the sunlight
   at those waves (the light net on a floor and on bodies), lays foam on the surface, draws the drops' rings and wets the
   shore. Every call is optional and may come from any thread; what it is given is copied before it returns. Without a
   call nothing runs. Plain C; the loader project keeps a byte-identical copy for the modules that call it. */
#ifndef RTXWATER_API_H
#define RTXWATER_API_H
#include <stdint.h>

#define RTXWATER_API_VERSION 1u

/* The water is a grid of tiles anchored to the world: tile (gx, gy) covers [gx, gx + 1) x [gy, gy + 1) times
   RTXWATER_TILE_SIZE units. Its nodes lie RTXWATER_TILE_SIZE / RTXWATER_TILE_NODES = 4 units apart, node (i, j) at
   (gx * 64 + 4 i, gy * 64 + 4 j). Arrays of nodes are rows of i, j after j: element j * RTXWATER_TILE_NODES + i. */
#define RTXWATER_TILE_SIZE 64.0f
#define RTXWATER_TILE_NODES 16u
#define RTXWATER_TILE_NODE_COUNT 256u
#define RTXWATER_FINE_NODES 32u             /* along a tile's side in rtxwater_WaveTile::fine */
#define RTXWATER_FINE_NODE_COUNT 1024u

#define RTXWATER_MAX_PLANES 256u            /* planes of a surface */
#define RTXWATER_MAX_SURFACE_TILES 1048576u /* tiles of a surface */
#define RTXWATER_MAX_WAVE_TILES 4096u       /* tiles of one rtxwater_SetWaves */
#define RTXWATER_MAX_FINE_TILES 128u        /* of them with fine heights; more are taken by their heights */
#define RTXWATER_MAX_FOAM 256u              /* patches of one rtxwater_AddFoam */
#define RTXWATER_MAX_DROPS 1024u            /* drops of one rtxwater_AddDrops */
#define RTXWATER_MAX_COORDINATE 131072.0f   /* no coordinate or height lies farther out */

/* Results: RTXWATER_OK, or why the call did nothing. A refused call changes nothing. */
enum { RTXWATER_OK = 0, RTXWATER_E_ARGUMENT = 1, RTXWATER_E_LIMIT = 2, RTXWATER_E_MEMORY = 3, RTXWATER_E_NOT_THERE = 4 };

/* A tile of the water at rest. */
typedef struct rtxwater_SurfaceTile {
  int32_t gx, gy;
  uint32_t plane;               /* index into rtxwater_Surface::planes */
  uint32_t mask;                /* index into rtxwater_Surface::masks, or RTXWATER_FULL_TILE when all of it is water */
} rtxwater_SurfaceTile;
#define RTXWATER_FULL_TILE 0xFFFFFFFFu

/* Where the water lies: called once when the surface is laid out, and with tileCount 0 when it goes. */
typedef struct rtxwater_Surface {
  uint32_t structSize;          /* sizeof(rtxwater_Surface) */
  uint32_t planeCount;
  const float* planes;          /* the rest height of each plane */
  uint32_t tileCount;
  uint32_t maskCount;
  const rtxwater_SurfaceTile* tiles;
  const uint32_t* masks;        /* 8 words each, a bit a node: node n is bit n & 31 of word n >> 5, 1 on the water */
} rtxwater_Surface;

/* A tile that carries waves now, or white water. Every pointer may be NULL. */
typedef struct rtxwater_WaveTile {
  int32_t gx, gy;
  float z;                      /* the rest height of its plane */
  uint32_t reserved;            /* 0 */
  const float* heights;         /* RTXWATER_TILE_NODE_COUNT drawn heights over z; NULL for a flat tile */
  const uint8_t* foam;          /* RTXWATER_TILE_NODE_COUNT: white water made at the node since the last call,
                                   0 none to 255 all white. The renderer keeps it and lets it fade. */
  const float* flow;            /* 2 * RTXWATER_TILE_NODE_COUNT, x and y in turn: how fast the water runs along the
                                   surface at the node, units a second. It carries the foam. */
  const float* fine;            /* RTXWATER_FINE_NODE_COUNT heights over z on a grid twice as fine, node (i, j) at
                                   (gx * 64 + 2 i, gy * 64 + 2 j), for a tile near the camera whose waves are too
                                   short for heights. They stand in for heights, which are still wanted. */
} rtxwater_WaveTile;

/* The waves of this moment: every tile that has any near the camera. A tile left out lies flat again. */
typedef struct rtxwater_Waves {
  uint32_t structSize;          /* sizeof(rtxwater_Waves) */
  uint32_t tileSize;            /* sizeof(rtxwater_WaveTile), the step from one tile to the next */
  uint32_t tileCount;
  uint32_t reserved;            /* 0 */
  const rtxwater_WaveTile* tiles;
} rtxwater_Waves;

/* White water at once, where something hit the surface: a disc, or a ring from inner to radius. */
typedef struct rtxwater_Foam {
  float x, y, z;                /* the middle; z is the height of the plane */
  float radius;
  float inner;                  /* 0 for a disc */
  float amount;                 /* 0 to 1 */
} rtxwater_Foam;

/* A drop that lands on the surface: a small ring runs out from it. Finer than the 4 units between two nodes. */
typedef struct rtxwater_Drop {
  float x, y, z;
  float radius;                 /* of the drop, units */
  float speed;                  /* at which it lands, units a second */
} rtxwater_Drop;

typedef struct rtxwater_Stats {
  uint32_t structSize;          /* sizeof(rtxwater_Stats) */
  uint32_t running;             /* 1 while the renderer's water passes run */
  uint32_t surfaceTiles;        /* of the surface it knows */
  uint32_t waveTiles;           /* with waves in the window around the camera, last frame */
  uint64_t surfaces;            /* calls taken since the process started */
  uint64_t waves;
  uint64_t foam;                /* patches */
  uint64_t drops;
  uint64_t refused;             /* calls refused */
} rtxwater_Stats;

#ifdef __cplusplus
extern "C" {
#endif
/* RTXWATER_API_VERSION. */
typedef uint32_t (*rtxwater_GetApiVersionFn)(void);
typedef int (*rtxwater_SetSurfaceFn)(const rtxwater_Surface* surface);
typedef int (*rtxwater_SetWavesFn)(const rtxwater_Waves* waves);
typedef int (*rtxwater_AddFoamFn)(const rtxwater_Foam* foam, uint32_t count);
typedef int (*rtxwater_AddDropsFn)(const rtxwater_Drop* drops, uint32_t count);
typedef int (*rtxwater_GetStatsFn)(rtxwater_Stats* stats);
/* A mesh of flying water that knows where it was: takes what remixapi_CreateMeshBatched takes (meshInfo is a
   remixapi_MeshInfo, mesh a remixapi_MeshHandle) and does the same, but bytes 48 to 59 of each vertex, spare in
   every version of remix_c.h, are the place, as three floats, where that vertex was in the frame before. Each picture
   of a splash is a new mesh with other triangles, so nothing else could tell the renderer how its drops move. Clear
   and white meshes alike get true motion in the first frame they are drawn, none in later ones. Also there without
   rtxwater_GetApiVersion. */
typedef int (*rtxwater_CreateMovingMeshFn)(const void* meshInfo, void** mesh);
#ifdef __cplusplus
}
#endif
#endif
