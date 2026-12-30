/* SPDX-License-Identifier: MIT */
/* Simulated fire, smoke, steam and dust: d3d9.dll's rtxfluid_* exports. A game says where matter comes from, where something blows up and
   who walks through it. The renderer simulates the matter, lights it with the scene and lets fire light the scene. While it simulates a source
   it can leave the game's own sprites of that effect out of the traced picture; without room, switched off or without path tracing they are
   drawn as ever, so nothing in the game has to be taken away or given back.
   Every call is optional, may come from any thread and is copied before it returns. Without a call nothing runs. Units are the game's, z is up.
   Plain C; the modules that call it keep a byte-identical copy. */
#ifndef RTXFLUID_API_H
#define RTXFLUID_API_H
#include <stdint.h>

#define RTXFLUID_API_VERSION 1u
#define RTXFLUID_MAX_SOURCES 96u  /* named by the caller at a time */
#define RTXFLUID_MAX_BLASTS 32u   /* waiting for the next picture */
#define RTXFLUID_MAX_BODIES 48u
#define RTXFLUID_MAX_SPRITES 256u
#define RTXFLUID_MAX_COORDINATE 131072.0f

/* Results: RTXFLUID_OK, or why the call did nothing. */
enum {
  RTXFLUID_OK = 0,
  RTXFLUID_E_ARGUMENT = 1, /* a pointer, size or number that makes no sense */
  RTXFLUID_E_LIMIT = 2,    /* more than the list holds */
  RTXFLUID_E_OFF = 3       /* rtx.gmod.fluid.enable is off, or the renderer has no path tracer */
};

/* What comes out of a source. */
enum {
  RTXFLUID_FIRE = 0,       /* flames that burn upwards, with a little smoke */
  RTXFLUID_SMOKE = 1,      /* warm smoke that rises and spreads */
  RTXFLUID_STEAM = 2,      /* white, thrown out along `velocity`, gone soon */
  RTXFLUID_DUST = 3,       /* heavy and earthy, settles */
  RTXFLUID_KINDS = 4
};

enum {
  RTXFLUID_SOURCE_SOOTY = 1u,  /* fire: with thick black smoke, as oil or tyres have */
  RTXFLUID_SOURCE_NO_LIGHT = 2u, /* fire: throws no light on the room (the game does that itself) */
  RTXFLUID_SOURCE_ON_BODY = 4u /* it is around something solid, as flames are on a crate: the thing's own surface does not hold it */
};

/* A place that matter comes from, for as long as it is told again at least every two seconds, or for `seconds`. */
typedef struct rtxfluid_Source {
  uint32_t structSize;  /* sizeof(rtxfluid_Source) */
  uint32_t kind;
  uint32_t flags;
  float from[3];        /* the ends of the place's middle line: a burning body has one for the trunk and one for each limb. */
  float to[3];          /* The same point twice is a ball, or a round spot on the ground */
  float radius;
  float velocity[3];    /* with which it leaves, units a second; 0,0,0: as such matter does by itself */
  float strength;       /* 1 as made; how much of it. 0 lets the source go out */
  float color[3];       /* linear, times the kind's own: 1,1,1 leaves it. Smoke of a coloured grenade: its colour */
  float opacity;        /* 1 as made, 0 is taken as 1 */
  float seconds;        /* it ends by itself after this long; 0: when it is told no longer */
  float hideRadius;     /* sprites named by rtxfluid_SetSprites whose middle lies this near are left out while this source is simulated; 0: none */
} rtxfluid_Source;

enum {
  RTXFLUID_BLAST_NO_FIRE = 1u,
  RTXFLUID_BLAST_NO_SMOKE = 2u,
  RTXFLUID_BLAST_NO_DUST = 4u,  /* in the air, over water */
  RTXFLUID_BLAST_NO_EMBERS = 8u,
  RTXFLUID_BLAST_WAVE_ONLY = 16u /* nothing of its own: only pushes what is there */
};

/* Something blows up, once. */
typedef struct rtxfluid_Blast {
  uint32_t structSize;  /* sizeof(rtxfluid_Blast) */
  uint32_t flags;
  float position[3];
  float normal[3];      /* of the ground or wall it stands on, unit; 0,0,0: in the air */
  float radius;         /* how far its fire reaches: a hand grenade about 130 */
  float strength;       /* 1 as made */
  float dustColor[3];   /* linear, of the ground there; 0,0,0: a pale earth */
  float hideRadius;     /* as above, for four seconds */
} rtxfluid_Blast;

/* A body, or a part of one, that is in the matter's way and takes it along. All of them in one call, in each frame they move. */
typedef struct rtxfluid_Body {
  float from[3];
  float to[3];
  float radius;
  float velocity[3];
} rtxfluid_Body;

/* What became of a source. */
enum {
  RTXFLUID_STATE_NONE = 0,      /* not known, ended */
  RTXFLUID_STATE_WAITING = 1,   /* told, no picture since */
  RTXFLUID_STATE_SIMULATED = 2,
  RTXFLUID_STATE_NO_ROOM = 3    /* too far, too many or switched off: the game's own effect is all there is */
};

typedef struct rtxfluid_Stats {
  uint32_t structSize;      /* sizeof(rtxfluid_Stats) */
  uint32_t running;         /* 1 while matter is simulated */
  uint32_t volumes;         /* boxes with matter in them */
  uint32_t cells;           /* of all boxes together */
  uint32_t sources;         /* simulated now */
  uint32_t lights;          /* that fire throws into the room */
  uint32_t hiddenSprites;   /* draws left out of the last picture */
  uint32_t lowered;         /* 0: as set; 1 to 3: how far it was lowered to keep its time */
  uint64_t memoryBytes;     /* of video memory */
  float gpuMilliseconds;    /* of the last picture that was measured, all parts */
  float matter;             /* smoke, steam and dust in all boxes, any measure: for tests */
  uint64_t refused;         /* calls refused since the start */
  float viewMilliseconds;   /* of gpuMilliseconds: for the picture, the rest is for the simulation */
  uint32_t reserved;
} rtxfluid_Stats;

#ifdef __cplusplus
extern "C" {
#endif
/* RTXFLUID_API_VERSION. Missing in older renderers. */
typedef uint32_t (*rtxfluid_GetApiVersionFn)(void);
/* Tells or changes the source of that id (any number but 0, the caller's own); NULL ends it: what it made drifts on. */
typedef int (*rtxfluid_SetSourceFn)(uint32_t id, const rtxfluid_Source* source);
typedef int (*rtxfluid_ExplodeFn)(const rtxfluid_Blast* blast);
/* Replaces the list. It is forgotten half a second after the last call. `size` is sizeof(rtxfluid_Body). */
typedef int (*rtxfluid_SetBodiesFn)(const rtxfluid_Body* bodies, uint32_t count, uint32_t size);
/* The textures of sprites that sources and blasts may replace, by the renderer's hash of them. Replaces the list. */
typedef int (*rtxfluid_SetSpritesFn)(const uint64_t* hashes, uint32_t count);
/* One of RTXFLUID_STATE_*. */
typedef int (*rtxfluid_GetSourceStateFn)(uint32_t id);
/* How fast the matter's time goes: 1 as the game's, 0 while the game stands still. Forgotten a second after the last call. */
typedef int (*rtxfluid_SetTimeScaleFn)(float scale);
/* Forgets all sources and matter: a new map. */
typedef int (*rtxfluid_ClearFn)(void);
typedef int (*rtxfluid_GetStatsFn)(rtxfluid_Stats* stats);
#ifdef __cplusplus
}
#endif
#endif
