# Changelog

Notable changes to this repo. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versions follow the loader's CMake project version once it ships; until then everything is under
`Unreleased`, grouped by milestone.

## [Unreleased]

### Surface Material (PBR) v2 (2027-01-02)

- **Weapons and Source PBR characters look like their real materials instead of plastic or chrome.** Standard Source
  Phong models with `*_e` exponent maps and `$alphatest` (such as Silver Palace characters) are no longer hijacked by
  the BlueFlyTrap PseudoPBR handler as solid metal, translucent glass on those models goes to the glass shader instead
  of becoming opaque metal, and standard CS:GO / ARC9 Phong weapons using `Arc9EnvMapTint` are no longer crushed to
  glossy toy plastic. The converter now reads `$phongexponenttexture`, `$phongboost`, `$phongalbedotint`,
  `$phongfresnelranges`, `$phongwarptexture`, `$envmaptint`, `$parallaxmap`, `$selfillummask`, and `$envmapsphere`,
  preserves author normal/exponent detail up to 2048 px, and renders dark gunmetal steel with realistic metallic
  response alongside matte grips (ADR 0796).
- **Clearer PBR on walls, props, and non-PBR character outfits, with skin protected.** Surfaces are judged per texel
  rather than collapsed to a single global class, bump-less character clothing is converted while anime/character faces,
  eyes, and skin stay untouched, and `Stockings` and `Gem` surface classes are added. Remix `AperturePBR_Opacity`
  channels now include calibrated parallax height (`displace_in`, tiling world masonry/floors or explicit
  `$parallaxmap`), `$selfillum` emission (`enable_emission = 1`), brushed/fabric/hair anisotropy, and thin-film
  iridescence, with new `Style` (`Subtle` / `Vivid` / `Aggressive`, `rtx_pbr_style`) and `Height / POM`
  (`rtx_pbr_height`) settings (ADR 0796).
- **UV-island segmentation, model-aware refinement, and in-game Sub-Region PBR Editor.** Model textures are segmented
  by their `.mdl/.vvd/.vtx` UV islands and bone weights (`head`, `hands`, `feet`, `legs`, `torso`) to automatically
  refine neural outputs: small metallic accessories (buckles, zippers, rivets, rails) snap coherently without blurry
  edges, large cloth islands despeckle cleanly, head-bone skin stays smooth while hair avoids false metal, same-island
  RGB-guided edge snapping aligns roughness and metallic onto native 1K/2K painted edges without cross-island bleed,
  and 6-pass output PBR gutter dilation prevents BC4/BC5 and mipmap seam halos. Aim at any surface and click **Edit
  sub-regions (UV / color)...** (or run `rtx_pbr_regions` / `rtx_pbr_uv`) to mark individual UV islands, HSV color
  ranges (magic wand), or UV rectangles as chrome, gold, gunmetal, leather, stockings, cloth, gem, emissive, or
  untouched original skin; rules save in a few kilobytes (`~gmod_topbr/surface_regions.json`) and reload live
  (ADR 0797).
- **4 GiB / Auto BC4+BC5 disk cache.** Legacy ToPBR normals and roughness/metallic/height maps now compress to BC5/BC4
  instead of uncompressed RGBA8, uniform roughness textures are omitted cleanly as constants, and the default cache
  limit rises from 512 MB to 4096 MB (with `0` selecting automatic 5% of free disk space, 2–16 GB) (ADR 0796).
- **Cross-GPU DINOv2 DirectML AI engine (`rtx_pbr_gpu`).** Adds an optional MIT native inference bridge
  (`gpu_pbr/rtx_surface_gpu.dll`) powered by ONNX Runtime + DirectML (NVIDIA, AMD, and Intel DX12 GPUs, zero PyTorch
  dependency) running a ViT-L-distilled DINOv2-ViT-B/14-reg multi-head semantic + native 448x448 vivid-normal /
  roughness / metallic / height / skin model (fusing native 448x448 neural normals, resolution-invariant `-∇height`
  bevels, and native-resolution high-pass micro-detail). The DirectML session releases automatically when idle (0 MB
  idle VRAM) and falls back seamlessly to the CPU network when absent or disabled (ADR 0798).

### GMod MCP field game and attach support (2027-01-01)

- **For developers.** `tools/gmod_mcp` (ADR 0795) now supports driving the user's own field install when explicitly
  requested (`allow_field: true`), both by attaching to an already-running game (`gmod_attach` / `gmod_detach`,
  leaving the game open on disconnect and unloading v2 Lua bridge hooks cleanly, even without `-condebug`) and by
  starting the field game visibly through `gmod_start` (`copy: "field"`, Workshop on, user display settings and
  `config.cfg` preserved, `SteamAppId=4000` passed via environment instead of writing `steam_appid.txt`).

### Repairs after the review of the character round (2027-01-01)

- **A fatal injury stays fatal.** Choosing Passive for a dying character
  still lets go at once, but the end comes as it would have, and Wake opens
  only after the character has been brought back to life. An add-on that
  reacts to a blow or to a change of stage can no longer undo a death in
  that moment.
- **Lifts and trains.** A character that loses the floor of a fast lift for
  a single step is carried again at once, without a shove. A platform that
  starts or stops moves it once, not twice. It falls in the next tick when
  its floor is taken away, and a stopped lift that still reports its old
  speed no longer pushes it. Getting up waits until a slow lift has come to
  rest, and nobody is raised above the floor on landing.
- **Hands and grips.** Dropping a character with the Physics Gun always lets
  go of it, even in the middle of a hard landing. A shot in the same instant
  as the pickup counts first. Two characters steady each other as soon as
  one of them is put down.
- **Taking over an NPC.** When another add-on removes the NPC or its body
  meanwhile, the other one is left as it was. A resting NPC that you wake
  while the Dynamic Active Ragdoll is off falls again when it is hit, and
  switching it on meanwhile works. A ragdoll that is already being removed is
  not stood up.
- **Saves and copies.** The health of a standing ragdoll survives any order
  of loading. A drowned NPC comes back unconscious with its body. Bringing a
  swimmer back to life gives it its strength back.
- **Weight and joints.** A load that was laid on a character from far away
  and already lies still when you come near now weighs on it. A weld added
  or removed later is noticed. Joints keep working after a part of the body
  was replaced. The arm that does not touch the forehead keeps its own
  wrist, and the joint readout says "awkward" only when it shows a number.
- **What a load weighs.** A prop that is welded in place, a vehicle and a
  prop with a player on it now press on a character with their own weight.
  Before, that weight was added again for every point they touched: a welded
  45 kg plate on five points pressed with 225 kg and squeezed the breath to
  match. Loose props were already right.
- **Faces and voices.** A pained face passes into the next one at the same
  pace at every frame rate, and the lids no longer jerk open at a reduced
  expression strength. A body keeps its own voice and lips when its NPC is
  no longer sent to you, and both end when the voice is taken away. A single
  sleeper under a load can be heard breathing. Body contact volume at 0 is
  silence for dragging too.
- **Multiplayer.** A new NPC on a reused entity number can no longer take the
  model of a living character, and a new body is never left invisible. After
  a graphics switch a changed character drops its old model before it is
  drawn. Rain ends when your own map add-on takes over the Standard sky. On
  a host with an older version you get one RTX menu, one material scan and a
  working 3D audio page. A server's scripts cannot reach the 3D audio module.
- **Water.** Waves and foam fade out at the bank where a map's water ends at
  the waterline, as in the canals of Half-Life 2, and where a beach rises
  steeply behind it. A full puddle that gets its last drip under another one
  comes back to the top within half a second.
- **For developers.** `overlay.py` leaves out every part's sources, and
  `character_perf.py` samples for exactly the time asked.

### Reusing a character slot in multiplayer (2027-01-01)

- An imported NPC can now appear on both players' screens when the game
  reuses an entity number. A new ragdoll keeps its own character menu
  even if the same number belonged to an NPC's temporary body. Changing
  graphics mode is no longer needed to recover the missing model or controls.
- A client-created ragdoll keeps the actor's face scale and flex weights
  when an older face helper supplies only the expression data.

### Several contacts during one fall (2027-01-01)

- When the chest and both feet hit in quick succession, a lighter
  contact no longer erases the harder landing. The character and nearby
  witnesses can react once. A genuine second fall still counts.
- A character keeps the injury when an add-on changes its behaviour
  during the pain response. Standing up at that instant cannot reset
  a fatal injury. Deliberate revival remains available afterwards.
- A Physics Gun release can no longer start a throw for a player or
  an NPC that is already leaving the scene.

### Keep a character through a graphics switch (2027-01-01)

- Switching between RTX and Source can refresh the game's whole view of
  the server. A character still there keeps its pose, moving hair and
  facial expression. Its voice and contact sounds can continue. Removing
  the character still releases its model and shadow.
- Up close, a sleeping character can still breathe quietly under a partial
  load. A stopped chest or submerged mouth stays silent. Resting volume
  and the distance at which you can hear it are unchanged.

### 3D audio on a listen server (2027-01-01)

- A host and a guest can each use the Sound page and their own 3D audio
  settings. Joining a host with the same package keeps one audio controller
  per player. If the sound module is missing, the game still plays its sounds.
- A guest who chose to reapply saved Remix settings applies them once.
  The spawn menu also registers each of those pages once when rebuilt.
- Characters outside in the rain on another player's server follow the
  weather the guest sees. A local Modern House sky can still take charge.
- A guest keeps steady eye whites, transparent details and hidden model
  outlines when local scripts start. Imported hair and painted shadows
  share the same per-frame work limit as in single-player.

### Feet after a step and the joint readout (2027-01-01)

- A standing ragdoll that takes a recovery step can settle closer to
  the floor. When both feet have left a flat, stationary support, their
  upward swing no longer makes the controller raise its estimate of
  the floor. The body keeps the momentum of the push. After a pickup
  or a moving floor, the check waits for both feet to settle again.
- The joint readout identifies overstrain from pain in the joint it
  names. A recovering elbow with a mildly awkward angle no longer shows
  overstrain because of a small residual or pain in another limb.

### Character access after a hit (2027-01-01)

- Picking up a character as its head hits the ground keeps the chance
  of a faint. Changing state after a hit keeps the contact cue. If a
  second part lands harder after a copy, the original can react to the
  stronger landing without paying twice for the first.
- A spinning limb can contribute to a hard landing even if its centre
  is moving slowly. Swinging a limb on a resting body still cannot
  turn that movement alone into a damaging fall.
- An add-on that removes a temporary body during setup no longer takes
  the original NPC with it. A body awaiting removal stops accepting
  new commands. Copies made during prop protection checks leave the
  original landing decision with its current owner.
- A pending hit can change who controls a character. If you click a
  state or standing action just as that happens, the server checks your
  access again. The hit still counts if the action is refused.
- A character that enters a scene, starts a dance or gets attached to
  something during setup keeps its animation. A cancelled takeover
  discards its temporary body. Removing the NPC during a permission
  check also cancels the request.
- If an object lands on a crowded pile as other objects leave, its weight
  can keep a character down immediately. A standing player still counts
  when all the contact slots are occupied.
- Copying a character as one foot hits the floor keeps the injury so far.
  If the torso then lands harder, the original character still feels the
  difference. Repeated contact with the same planted foot stays one impact.

### Moving supports (2026-12-31)

- A character riding a moving platform can stay with it when the game
  and the physics engine take different time steps. Stepping off the edge
  or losing the floor still breaks contact.
- Generated standing poses leave room for the forearms and hands. An arm
  that started inside the torso could swing out violently on the first step.
  A pose you made with the tools remains yours.
- An injury the game accepted on landing now follows the character through
  an immediate copy, pickup or change of state. A lift removed during
  contact keeps the velocity it had when the character landed.
- Switching to active control as the feet land no longer lets a short
  bounce charge the same fall twice. A later genuine fall can still hurt.
- Changing a limb or support leaves the remaining contacts working. A
  sleeping body stops reporting strain from a missing joint. Muting body
  sounds keeps the effects of a fast turn on the character.
- An NPC can switch from animation to physics without the game pushing it
  away from its own body. A stationary character can regain control on
  the spot, and an actual impact still moves it.
- If a prop protection hook fails or refuses the temporary body during
  setup, the NPC stays in control. Resetting the collision owner keeps
  the original player permissions.

### Character effects, water and rendering (2026-12-31)

- **Alt+X and the spawn menu switch the whole scene together.** Raytracing
  Enabled now waits for the game's materials and a rendered view. Both
  controls show the result. The switch lasts for the current session.
- **One impact keeps its colour.** Spray, mist, liquid and matching stains
  share a palette choice. Separate pellets, other add-ons and the game's
  surface sounds still work. Turning off a blood family stops its live flow.
- **Wet shoes and drops share the ground.** Two characters can feed the
  same puddle. Marks move with a platform, stop at edges and dry after
  the character leaves.
- **The lake has a gentler tint.** Shallow water blends into the bank.
  Waves ease near shore, protected pools keep still floors and highlights
  move more smoothly on large seas. Custom water choices stay available.

### Character physics and Life (2026-12-31)

- **Right-click an imported character and open Character > State.** Sleep lasts until Wake.
  Faint wears off after the character can recover safely. Passive stops voluntary movement
  without taking health. You can fully end the life of an independent ragdoll. An NPC
  and its temporary body stop at Passive. Put down releases the standing controller.
  Bring to life starts a new life and clears injuries.
- **Changing characters drops the previous character's unsent reactions.** Restarting
  Life while holding a body after a fatal injury also keeps that body at rest.
- **Put down keeps the character's remaining health.** Taking control again or
  making a copy respects injuries the game already accepted. A swimmer keeps
  the effort spent while Life was off. Wake explains when rescue is needed.
- A character can brush a hand across the forehead, look around or get up
  without a brief movement causing a pain reaction. Pinning or loading
  the joint still matters.
- **Feet follow a moving support.** A character can step, use a reachable wall or fall
  when the floor disappears. The Physics Gun keeps its grip while other limbs hang or
  find support. A low ceiling or a pinned limb can delay standing up.
- **A load can hold someone down.** Several props can pin a body together. A standing
  player keeps control. Two nearby characters in contact can briefly use a free hand
  for support and let go when separated.
- **A strained joint can hurt without taking health.** Awkward positions build discomfort
  over time. Changing the pose lets it fade. Expressions, glances and the way a bent
  limb settles depend on the character, the available movement and what just happened.
- **A hard landing counts once.** The speed into the surface matters. A fall can
  contribute to a living ragdoll's injuries when the host allows it. A confirmed
  nonfatal head hit can cause a faint. The host can adjust the chance from 0 to
  100 percent. It starts at 15 percent.
- **Swimmers tire.** When the last stroke ends, the water still supports the body.
  Breath and effort recover separately. A submerged mouth interrupts recovery, even
  when the character has a hand on the bank. Use on the chest can help once supported.
- **Dragging sounds change under the body.** Weight, contact speed and surface affect
  the scrape. Voices follow the head, stop with the action and leave the game's
  original sounds available when a replacement cannot play.

### The map's own lamps on gm_brmovie_complete, Garry's Mall 2, Site 19 and gm_br_pitfalls (2026-12-31)

- **On some maps RTX did not get the map's own lamps as lights. Now it does:** 3,308 on gm_brmovie_complete, where it got none.
  The other RTX features that read the map work there too, such as the material categories. How much of it you see
  depends on the room: in the store of gm_brmovie_complete, whose ceiling lights glow by themselves, it is little.
- **It concerned you if you do not subscribe to NikNaks, or play on a server that does not send it.** The RTX fixes then read
  the map themselves, and they refused a map whose compiler had left unused pieces in the file. The console said "The RTX
  fixes' map reader could not read maps/...: edge vertex index". With NikNaks nothing changes.
- We know of gm_brmovie_complete, gm_gmall_2, gm_br_pitfalls, rx_site19_cn_beta_final and rx_site19_cn_gamma_final. They
  were made with the compiler VBSP++, and other maps made with it can have the same. The 518 maps on our computer that
  could be read before are read exactly as before
  ([ADR 0512](docs/decisions/0512-an-edge-no-face-uses-does-not-cost-the-map.md)).

### A smaller download (2026-12-30)

- **The RTX package is 40 % smaller, with everything still in it: 2.3 GB instead of 3.9.** The renderer's shaders, the textures of the
  built-in materials and the night sky are now stored packed, and the renderer unpacks what it needs. Nothing was taken out and the
  picture is the same. On your disk it takes about 5 GB instead of 8.5, and updates of the renderer download about half as much
  ([ADR 0750](docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)).
- To change one of these textures, put a DDS file of the same name where it was, for example in
  `rtx-remix\mods\!hl2_pbr_rtx_shipped_2k\textures`. Your file is used, and it stays there: until now the loader put the package's back.
  The originals are in the `textures-1.usdz` of each mod, which any zip program that knows Zstandard opens.

### A dance camera that fits the dancer, and glass that falls through grass (2026-12-30)

- **The camera of an imported dance fits the dancer's size.** "Auto camera height" filmed ordinary MMD characters from about 8 units too low. A
  character at another size kept the original distance, so a large one filled the picture and a small one got lost in it. Now the camera moves
  closer or farther away and higher or lower with the dancer's size, and the picture stays as its author framed it. If you had set a camera offset
  by hand to make up for this, set it back to 0 ([issue 89](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/89),
  [ADR 0742](docs/decisions/0742-an-imported-camera-is-taken-as-large-as-the-dancer.md)).
- **Broken glass no longer lies in the air over grass.** It came to rest on things that only look solid: the grass on Modern House, and tarps,
  posters and rows of trees on some other maps. Now it falls through whatever you and your props go through
  ([issue 90](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/90),
  [ADR 0743](docs/decisions/0743-what-the-game-lets-through-holds-no-broken-glass.md)).

### A shorter switch on large maps (2026-12-30)

- **Switching between RTX and Vanilla (Source) stops the game for much less time on large maps.** On gm_frutiger_aero it was 14
  seconds to Vanilla and 9 back. Now it is about 3 and 2. The files of such a map are packed, and the game unpacked the
  same ones again at every switch, one after the other. Now several processors do it together, only while you switch, and
  nothing of it stays in memory.
- Maps with many props switch faster too, packed or not. The game worked out the light on every prop up to four times in a
  switch, and now does it once. The picture stays the same.

### Another graphics preset while you play (2026-12-30)

- **Choosing another graphics preset no longer ends the game.** "Graphics preset" on the RTX tab, and the preset in the renderer's own menu, could crash a
  running game on NVIDIA cards. Both can now be changed at any time
  ([ADR 0731](docs/decisions/0731-the-radiance-caches-buffers-live-as-long-as-the-frames-that-use-them.md)).

### Warm light in the shade (2026-12-30)

- **The shade keeps the light that bounces into it.** With RTX on an NVIDIA card, walls, doorways and faces in the shade could turn
  dark and blue when you were close to a character with see-through parts, such as fine hair, and stay so after a look around the map. The light that sunlit
  ground and walls throw into the shade was lost. Now it stays
  ([ADR 0730](docs/decisions/0730-the-radiance-cache-learns-the-light-itself.md)).

### Quicker work on the project (2026-12-30)

- Repaired: a build without a given number of jobs took every processor, because the script that answers for the person at the computer
  did not start. `check.ps1 --only` says so when no test has the name.
- Nothing changes in the game. A change is now checked by the tests it can break and tried in the game within seconds instead of minutes,
  no check and no package is made twice from the same files, and the maintainer's computer stays usable meanwhile.
- The first build of a new renderer tree takes over the shaders another tree has compiled, if they would come out the same. The renderer that
  players get still compiles all of its own.
### 3D audio

- Sounds come from where they are, in front, behind, above and below: with headphones through measured heads, with
  loudspeakers from the right side. A wall dulls what is behind it by what it is made of and how thick it is, an open
  door lets a voice come round the corner, and a hall, a tiled room, a corridor and an open field each sound like
  themselves. Only what this computer plays changes; nothing goes to a server. Music, menus and voice chat stay as
  they are.
- **RTX Remix > Sound > 3D audio** has the switch, a test sound that circles you, three heads and their size, the
  strength of rooms and walls, and which kinds of sounds take part.

### RTX flashlight shadows

- Spawned models cast clearer shadows from the player and MMD flashlights. Both panels have a
  **Cast RTX shadows** checkbox, on by default for the player flashlight. The MMD flashlight
  starts with it off for softer light. Your saved settings still apply.
  Adjust the beam up, down, left or right by up to 45 degrees. At zero, a centred light follows
  your crosshair or the dancer you track. The game's own renderer keeps its original lighting.
- A forward offset no longer puts the focused light beyond a nearby prop in your crosshair.
  Both lights leave room for the emitter so it does not draw a dark circle on the prop.
  The flashlight debug beam shows where the light points, and both lights handle a brief
  wait for collision checks when a map starts.

### Surface materials for every map, prop and weapon

- The game's own textures now have relief, shine and metal in RTX: walls, floors, props, weapons, your hands, characters and
  vehicles. Glazed tiles reflect softly while their joints stay dull, corrugated steel and brick have depth, and what is unclear
  stays exactly as the game shows it. It is on by default, needs no download and hardly any video memory, costs about
  0.2 ms of a 10 ms frame at 4K (RTX 5090), and a map's surfaces are ready within a second or two while it loads.
- **Weapons, machines and props are closer to their real materials.** A second small network learned from 26,000 texture sheets of 3D models and
  from add-ons that bring real PBR maps. Bright steel, gold and brass on guns and gear are metal now, also where their author left no mask, and
  weapons are as smooth as they should be; plastic, rubber, wood and worn paint stay dull. Dark steel and all that is unclear stay as the game shows
  them ([ADR 0674](docs/decisions/0674-a-second-network-that-knows-weapons-and-props.md)).
- New page **Surface materials (PBR)** under Utilities > RTX Remix: choose where it applies (map, props, weapons, hands,
  characters, vehicles, everything else), how strong relief, shine and metal are, the detail and a disk limit. Look at a surface
  to see what it was taken for, and correct it.
- It replaces "Map and prop PBR (ToPBR)", which changed few surfaces and could write 1 GB of files in a session. Those files
  go when you press **Delete what other maps left** on that page. A Remix mod made for a texture still always wins.

### Foam on the water (2026-12-30)

- **RTX Water has real foam.** Splashes leave white water that opens into holes and lace, breaks into strings of bubbles
  and fades away. From close by you see the bubbles, and from afar it is just as white.
- **Foam comes where water breaks:** on waves that fall over, at shores, piers and rocks that waves reach, around whatever
  stands in the water, and behind swimmers, boats and things you drag. It drifts with the water and gathers in quiet
  corners. Calm water stays clean, as before.
- **Choose how the water foams** on the RTX Water page (**Utilities > RTX > RTX Water**): None, Subtle, Natural or
  **Stormy sea**, which raises rough water with whitecaps as far as you can see. **Foam in detail** sets how long foam lasts,
  where it comes from, the size of its holes and how dense it looks.
- Foam lasts longer in the sea and in dirty water than in a pool. Where the water has waves its shores have surf.
- **Pools stay calm.** RTX Water looks at each water of a map by itself. Swimming pools, fountains, tanks and flooded rooms stay
  flat and keep no foam, even with waves chosen. Lakes, rivers and the sea stay alive. No wind blows under a roof.
  The page shows what was found, and you can correct the water you look at: Automatic, Pool, Lake, River or Sea
  ([ADR 0713](docs/decisions/0713-each-water-of-a-map-by-itself.md)).
- Water at rest costs nothing more. ([ADR 0710](docs/decisions/0710-foam-covers-a-share-of-the-water-and-opens-by-holes.md),
  [0711](docs/decisions/0711-the-renderer-makes-foam-where-water-breaks.md),
  [0712](docs/decisions/0712-foam-is-set-by-one-choice-or-in-detail.md))

### Light through glass, lenses and mirrors (2026-12-30)

- **Glass bends light, and you see where it goes.** A lens gathers the sun into a bright spot with coloured rims, a prism throws a
  rainbow on the wall, a cut diamond scatters flashes, red glass colours the floor, and a mirror draws the sun as a warm patch that
  lights the room. It works with the sun, the moon, lamps and flashlights, and you see it through glass and in mirrors too.
- **New tool Glass & Optics** (tool gun, Glass Rewrite). Left click turns a prop into clear glass, crystal, diamond, ice, water,
  coloured or frosted glass, a mirror, gold or copper, reload turns it back. Right click puts down prisms, lenses, a ball, a cut gem
  or a magnifying glass at any size.
- The glass settings have a group **Light through glass**: quality or off, how bright, how much rainbow, and whether lamps do it as
  well. It costs nothing where there is no such glass; on a fast card a few pieces cost well under a millisecond a frame.
  ([ADR 0680](docs/decisions/0680-light-through-glass-is-followed-from-the-lamps.md),
  [0681](docs/decisions/0681-optical-things-are-made-with-one-tool.md))
- **Steadier speed at the water.** A lake at 4K no longer costs an extra 0.7 ms a frame in some versions of the renderer
  ([ADR 0682](docs/decisions/0682-the-g-buffer-passes-end-before-the-clouds-begin.md)).

### Fire, smoke and blood under RTX (2026-12-30)

- **Explosions, fire, smoke and steam are simulated under RTX.** Grenades, barrels, rockets, fires on the map, burning things and people,
  chimneys, steam pipes, smoke grenades and rocket trails become matter that burns, rolls up, goes round walls and out through doors, is
  pushed by people and by other blasts, and drifts away. Fire lights the room and makes shadows move, embers fly, smoke throws its own
  shadow, and mirrors show all of it.
- **Blood is a liquid under RTX.** A hit throws threads that stretch and tear into drops. Drops splash, run down walls, slow, stop and drip
  from edges. The amount is the one you had.
- New page **Fire, smoke and blood** in the RTX Remix tab, under **Water and glass**: a switch for explosions, fire, smoke and blood each,
  how fine it is (by your graphics card, or low to ultra), how much, how long smoke stays, how bright flames are and how much light they
  throw, and embers. The large switch is on **New effects** as well.
- Switched off, or with Vanilla (Source), the game's own effects are back at once. It works on every server, because your computer simulates
  it for you alone. Smoke hides things from your eyes only.
- On a fast card (RTX 5090) at 4K a fire makes a frame 0.4 milliseconds longer than the game's own flat one does, and six fires with explosions all the
  time make it 1.1 longer. When the simulation takes more than 2 milliseconds it does less by itself. It uses no memory while nothing burns.

### RTX map packs on servers with an anti-cheat (2026-12-29)

- **You can reload your map's RTX lighting from the spawn menu.** Open **RTX Remix** in the
  menu bar and choose **Reload gm_construct RTX**, for example. In single-player the console
  command still works.
- On servers, the package removes the need for a reload command that Nova Defender could
  mistake for a cheat. This covers all 26 affected map packs in one update
  ([ADR 0660](docs/decisions/0660-a-map-packs-reload-command-stays-off-servers.md)).
- Rebuilding the menu keeps your pack selected and preserves the five-second wait between
  reloads. If you switch to Vanilla during a reload, the game waits for the pack to restart
  ([ADR 0664](docs/decisions/0664-one-map-reload-per-click.md)).
- When you and the host have the same map pack, its RTX settings pause in Vanilla and return
  with path tracing ([ADR 0666](docs/decisions/0666-pause-the-guests-map-pack.md)).
- If one pack fails to reload, the console names it and the other packs still reload.
  Packs that register their action again keep it on the menu in multiplayer.

### Every change is released by a person (2026-12-29)

- **Changes are pull requests on GitHub now, and only a person merges them.** Until now an agent could send a change to
  players by itself once the tests had passed ([ADR 0661](docs/decisions/0661-only-a-person-merges-to-main.md)).

### Vanilla (Source) with the game's own shaders

- **With RTX path tracing off, the map now draws with the game's own DirectX 9 shaders:** normal
  maps, reflecting and refracting water, glass, mirrors, bloom, colour correction and screen
  effects. Until now this view used the game's compatibility shaders. The line under the checkbox
  says **SM 3.0** or **DX9**. Water follows your own Water detail setting.
- **The first switch on a map now stops the game for two to four seconds, later ones for less than
  one,** because the game reads all its materials again. The last picture stays on the screen
  meanwhile. The map, your props, characters and textures stay too. So does what add-ons had set on
  materials: the picture in a weapon's scope, text screens, tints, edited walls and blood colours.
  These times are from the test copy. With 882 add-ons mounted, Agency and Construct took
  5.2 to 5.6 seconds to switch to Vanilla and about two seconds to return. Maps with compressed
  content can take longer.
- **Choose RTX Remix or Vanilla (Source) on the main menu** before you start a map. Every start of
  the game begins with RTX. This panel and the diagnostics panel each have a close button, and both
  come back the next time you start the game (#66).
- **Vanilla has its own upscaler, quality and frame generator** under **Q > RTX Remix > Remix
  settings > Common Remix settings**, and remembers them. They start with **Follow RTX**: DLSS or
  FSR at full resolution (DLAA or FSR Native AA) when RTX uses one of the two, and the same frame
  generator. When RTX uses another upscaler or none, Vanilla has none until you choose one.
- **Anti-aliasing (MSAA) turns itself off** with RTX Remix, DLSS, FSR and frame generation. It is
  never turned back on for you, and your saved video setting stays as it is. With all of them off,
  Vanilla keeps the MSAA you choose. Water waves remain visible at 4x MSAA. Choosing an
  upscaler or a frame generator after enabling MSAA now turns it off automatically.
- Cracked windows, broken glass, holes in imported clothing, waves and wet marks carry over from one
  to the other. So do bullet marks on the map. Marks on props and characters used to go at a switch.
  Now the same bullet marks and blood return on the same models when model decals are enabled.
  Clearing them still works.
- A cleared material flag no longer interrupts the restoration of other add-ons' textures or
  tints. Ordinary add-ons with RTX or Remix in a filename keep their edits in Vanilla too.
- An updated host gives guests their own mirror view. Vanilla guests see the map's mirrors
  even when the host uses RTX. Switching as a guest still has a 20-second delay between changes.
- In Vanilla, tempered glass breaks into falling plates and loose pieces, and waves bend the
  reflections of the map's own water. A hole in imported clothing shows the layer underneath, with a
  skin-coloured lining where the model has no body under the fabric.
- **What belongs to path tracing steps aside and comes back with it:** RT lights, the RTX sky and
  weather, PBR materials and lens effects. Map remasters rest while Vanilla shows the map's own
  light, sky and mirrors. They return complete, also on a map you started in Vanilla. Only Site 19
  RTX does not rest yet. ARC9 and MW Base weapons use their own sights, scopes and camos.
- On another player's server there are 20 seconds between two switches, and the panel counts them
  down. A choice that still waits holds for the next map.
- If an update of Garry's Mod keeps RTX from working, the main menu and the RTX Remix tab ask for
  one restart. After it RTX works again. Vanilla's shaders return once the package knows the update.

### Fixed with RTX path tracing on

- **Large rooms are complete.** On some maps parts of the floor, the walls and the ceiling were
  invisible with RTX. Large groups now draw in parts even if the triangle count wraps (#67).
- **A colour covers the whole model.** With RTX the Color tool and a material's own tint (`$color2`)
  coloured many models only in spots. Player models still show your player colour on their clothes
  alone. Reloading a material also picks up changes to its tint and pupil settings (#68).
- Models that add-ons create on your client keep their custom materials and tints in RTX,
  including changes to individual material slots (#68).
- Clearing a model's tint or pupil setting restores its default (#68).
- **Eyes have the irises that the game gives them.** Those of cartoon characters were about half as
  wide as they should be. People's are now a little wider than before. Pupils open as far as the model
  wants, and a Vortigaunt's eyes are red all over again (#68).
- **The map no longer goes off and on with First-Person Body**, alone or together with GCorder. RTX
  took the map for the sky whenever the add-on drew your body from a little beside the camera (#65).
  Weapons and translucent effects drawn just after a depth clear no longer make that decision.
- Add-ons that draw the game's Sobel effect themselves, such as a tactical map on the HUD, no longer
  crash the game. RTX skips Sobel even during a renderer switch and draws the rest of the HUD (#71).

### Fixed with RTX path tracing off

- Linked Seamless Portals show the other side. They were invisible and still teleported.
- Lamps from the Lamp tool light the scene, and so do the MMD flashlight and its rim light.
- Imported props that you made see-through with the Color tool, or gave a render effect such as
  Hologram, are drawn. They were invisible.
- Panes of the package's glass no longer turn into dark boards.
- The light on props and characters that move changes at the game's own speed. It took five times as
  long.
- The green box at the first spawn point is gone.
- As a guest in another RTX player's game, turning RTX off now reaches everything the package does
  for RTX, and turning it on again no longer leaves some visibility settings changed.

### RTX with less memory and steadier frames

- **Less system memory:** 1.3 GB less on a map with nothing spawned (2.8 instead of 4.1). The
  renderer no longer prepares thousands of draw states that a path traced game never uses, takes
  memory in small blocks and gives back what lies idle. A map's start opens only the few effect
  materials that need a change, instead of all of them (1,251 without add-ons, 2,255 with 835).
- **Less video memory:** 0.2 to 0.3 GB less at 4K on an RTX 5090. The Enhanced sky's shaders no longer
  make the graphics driver set so much aside, which saves less on smaller cards. The large pictures
  of the main menu and the loading screen go after a minute without use. While Vanilla draws, the path
  tracer gives most of its memory back.
- **Faster clouds:** the Standard sky computes its clouds only where you see the sky. At 4K this saves
  about 1 ms a frame on a map where a few windows show the sky.
- **Steadier frame times:** with Reflex on, long and short frames could take turns where the
  processor sets the pace, mostly at lower resolutions. They no longer do. On gm_csgoagency at 1080p
  this also gives 5 % more frames a second, and more when another program uses the graphics card.
- DLSS Frame Generation waits for complete frames of the scene before it starts, so the first frames
  after a load are shown as they are.
- On the Poolrooms, **Mist on the map: Remix fog near you** no longer fills the halls with thick
  fog.
- Copies of one prop look alike again. Some model textures are made not to repeat, about one in
  fifteen of the game's own. When several such props were drawn one after the other, all but the
  first repeated it.
- When new things come into view, their material files are read once instead of twice while a frame
  is drawn.
- Starting a second copy of the game no longer freezes the first one for a second or two, turns what
  add-ons have painted black or ends it while it loads a map.

### Active ragdolls, dance playback and camera effects

- Moving a knocked-down NPC no longer makes walking sounds. Guinaifen and other
  imported NPCs can return to their animation as soon as they have their feet
  under them and room to stand. Killing one while it is down keeps the same
  hair and clothing simulation and the bullet holes already on the body.
  An arm caught at a ledge eases back into the standing pose.
- In the Animation Player, you can turn the face toward the camera separately
  from the eyes. Set the strength in percent, the turn limit in degrees and
  the turn speed. Auto camera height adapts to taller and shorter dancers.
  Z offset override keeps the dancer on the floor even through jumps and
  raised stages, and adjusts the camera too.
  A dancer killed during playback no longer leaves a solid obstacle.
- Choosing your own music now checks its timing against the dance's original
  track on your computer. A clear match fills in your offset. You can still
  edit it, or switch off automatic matching in Playback.
- First-person views filter out duplicate world arms and weapons while keeping
  third-person views, shadows and reflections.
- Open **RTX Remix > Remix settings > Post-processing** to adjust bloom, motion
  blur, colour fringing, vignette and lens flare. Depth of field starts off.
  Turn it on to focus at the centre of the screen or set the distance yourself.

### Life and Feelings · expressions, movement and nonverbal voices

- Occasional muscle reflexes, brief tension before an ordinary fall and stumbling
  before falling now all start on. You can switch each off separately. Life keeps
  your saved choices.

- Nearby characters can finish a brief glance toward a hand before looking
  back at one another. A queued look respects manual gaze and a partner
  who has left. The response is counted only after the target is sent.

- If you lower a movement limit during several simultaneous reactions,
  the character you are looking at keeps priority among those contacts.

- In a crowd, the character under your crosshair keeps priority for audible
  reactions and movement. A distant impact no longer interrupts a nearby
  direct response. Nearby witnesses notice first and others take turns.
  A frozen character leaves room for someone who can react. The original
  budgets and quiet breathing levels stay in effect.

- An older animation bridge can still move a body when voluntary actions
  stop, even if its version arrives as text. A client with expression
  styles alone keeps those styles without an unusable mouth editor.

- Choose Dynamic, Wince, Grit teeth, Gasp or Shout in Dynamic Active Ragdoll and see
  the chosen reaction on the imported character. Strength, fear, pain, effort, strain,
  gaze, timing and hand choices now reach the controller that animates the character.
  Repeated hits can deepen one expression. You can set the refresh window and extension.
- Open **Model expressions** beside a character to choose a model profile, adjust
  individual mouth shapes and control tears, sweat and blush separately. Check the
  result with Light hit, Startle or Comfort. These are live interactions. A manual
  pose or dance keeps its place. Face Poser updates immediately on capture and Resume.
  A voiced clench keeps the jaw braced. Models with closing-only expressions
  use their own opening motion to keep the lips apart. If no suitable vowel
  remains enabled, the editor explains how to restore the shape.
- Keep the close, quiet breathing mix. Tune resting and exertion breaths separately
  from injury, fear, effort, social sounds, contacts and displaced air. Compare
  nonverbal performances on a selected character. The five archives contain 7,577
  sounds, including restored endings, voiced effort and distinct cough variations.
  The new recordings contain no dialogue.
- The original game dialogue stays on by default. Pain and ordinary speech have
  separate policies. Unknown and unavailable replacements leave the original sound
  available. The same injury should sound once. Lip motion follows the actual take
  and pitch. A voice or display change during live chat can pick speech back up.
  Choose whether to hear quiet reactions from other players, yourself, both or neither.
- Turning off a character group now hands its body sounds back too. Scrapes
  keep playing until a replacement slide takes over. Guests without matching
  body sounds keep the original thud without doubling it for other listeners.
- Keep the four stages after a fatal injury. An optional damage threshold can stop
  voluntary reactions separately from mortality. Adjust quieter sequences, wound
  protection, injury grips, subtle movements, tension, stumbling and passive eye
  and jaw responses. A comparison seed works on fresh spawns. Saved seeds still win.
- Impacts start at the affected limb. Shoulder and hand movements release from
  the current posture. Passive movement can use the full 0–200 percent range within
  joint and force limits. Repeated contact spends a gradually recovering air supply.
  Picking up, freezing or posing a body leaves expired reflexes behind.
- Give nearby interactions priority in crowds. The movement, passive, nerve and
  voice budgets remain adjustable. A direct hit can displace an incidental effect
  even when the event list is full. Idle work stops when no eligible character remains.
- Keep a character's model and controls on repeated multiplayer spawns, over a
  handoff and when it comes back into view. Preserve the age of a client-side body
  across display changes. Standalone EEER keeps ordinary characters and player controls.
- A new one-percent setting now stays at one percent. Earlier Boolean saves still
  migrate. The voice adapter respects No voice, full model paths and deliberate model
  choices. A failed transfer can retry, and save failures are reported. Repeated
  slider changes share a disk write while the live values update immediately.
- The expression editor keeps its selection safely during live refreshes. The Chinese
  guide uses the same heading as the Life page.
- Added local, opt-in diagnostics for expression ownership, reactions, playback,
  limits and effective settings. A concurrently opened texture can now be read when
  its cache entry becomes available.

- The updated decision records explain which reactions you can change, how the
  quiet breathing mix works and how each model uses its available expressions.
  The release checks now verify both tempered and ordinary glass on their own
  rendering paths.

### Switch RTX in the current map

- A one-time message on your first map after this update shows where to find the switch
  and explains which graphics features stay available with RTX off.

- **Turn path tracing off and back on while you play.** Open Q, then **RTX Remix** and
  **Start here**. Untick **RTX path tracing** for Source lighting. The same switch is in
  **Common Remix settings**. Each switch stops the game for a few seconds. Your map, props and
  session stay in place. No launch option is needed.
- Keep DLSS Super Resolution, FSR and frame generation on supported hardware. The panel
  shows the render and display sizes and confirms when frame generation is working.
- If you start the game below DirectX level 90, Source lighting uses the game's compatibility
  shaders, so some materials and reflections can look different from a regular launch.
- Bind `nativeloader_rtx_toggle` to a spare key or use `nativeloader_rtx 0` and
  `nativeloader_rtx 1`. Your choice follows you between maps until you quit. The next launch
  starts as usual. This package update uses the existing loader.

### Loader 1.1.1 (2026-12-25)

- **The RTX Workshop package now delivers loader 1.1.1.** With automatic updates enabled,
  loader 1.0.4 and newer install the update when you quit Garry's Mod. Restart to use it.
  Choose **Don't install** to keep your version. For a manual update, copy both DLLs from
  the release ZIP into `bin\win64` and keep your existing settings.
- **Keep large Workshop enhancements in one place.** With the matching RTX package, the loader
  reads supported textures and character packs directly from Steam's archives. It checks existing
  copies before freeing space. Your edits, small discovery files and the main RTX package stay on disk.
  The first check can take time. Later starts reuse the result for unchanged archives.
- **Open ReShade on the first RTX launch.** The loader can read settings beside the game executable
  and in `bin\win64`. It keeps your existing RTX settings and preserves your Vulkan layer search paths.
  The loader records whether the game loaded the requested ReShade DLL. If the layer is missing,
  `nativeloader_status` can flag an elevated launch or a Vulkan filter.
- **Start and exit more reliably on a busy computer.** A scanner reading the deployment lock can
  share it with the loader. On supported file systems, cleanup can finish even while a scanner reads
  an old file. Startup and shutdown work runs at normal priority.
- **Updates tolerate longer installation paths and brief file access errors.** If an older loader
  cannot update itself in a long path, close the game and copy both new DLLs into `bin\win64` by hand.

### A character on the ground (2026-12-25)

- **Watch the eyes and hands after a fall.** A hurt NPC can wince, glance at the injury or look back when
  you press Use. Fingers can tighten with the effort and let go as the eyes lose focus. A character lying
  face down can make a small turn onto one cheek while still conscious.
- **The face changes with each breath.** Quick, deep breaths gradually slow. You can hear them from a
  standing position at first. The brows, mouth and eyelids work together, including on models with their
  own pain expressions. Face Poser keeps the captured mouth even if Sandbox sends an old slider value late.
- **A hit leaves time to see the reaction.** The jaw and eyelids hold briefly after the recoil and relax
  over several seconds. Small movements come in uneven groups, weaken and leave longer stretches of stillness.
  A body held by the physics gun skips the movements that would have happened during the hold.

### Character reactions and posing (2026-12-25)

- **Right-click with Face Poser to capture the expression you see.** Edit the sliders, copy the face or save it
  as a preset. **Resume live expressions** returns control to the character.
- **New ragdolls start lifeless.** Hold C, right-click one and use **Life and Feelings** to bring it to life.
  NPCs and players keep their behavior. Copies remember the original choice.
- **Breathing is quieter.** The ribs and abdomen move more than the shoulders. Arms stay lower and ease back
  after a pull. Automatic expressions keep strong mouth shapes from folding into one another.
- **A faint takes time.** Watch the fingers release as the eyes lose focus. Press Use nearby to help a
  temporarily fainted character wake. A downed character who can still respond may look back.
- **A hit, a fall and a physics gun grab feel different.** A hand responds to the side that was struck.
  Small movements come in varied clusters and fade into longer pauses. A pickup or gentle set-down is silent.
  The cleanup timer protects bodies being moved or edited.
- **Joining a host** downloads a much smaller active ragdoll script. RTX hosts send the map and patcher
  scripts their clients need. The built-in map reader works when the optional library is absent.

### Water, glass and characters come alive (2026-12-24)

- **What this update is about.** Imported characters breathe, look at you and feel what happens to them; water and
  glass look, sound and behave like water and glass. All of it is on from the first start. Where there is no
  character, no water and no broken glass near you, it costs nothing.
- **You can turn each of it down or off.** The RTX Remix tab lists **Start here** first, followed by **New effects** with a large
  switch for every effect, the dearest first, a button to the page with the rest, and one button that puts everything
  back to how it came. It works at once, in seven languages.
  ([ADR 0572](docs/decisions/0572-every-effect-has-a-switch-a-player-finds.md).)
- **What it costs.** On our computer (RTX 5090, 3840x2160) a map, the lake of gm_construct and breaking glass take as
  long as before. Two characters take some 6 % more of a frame, a large splash 9 to 13 % more while it lasts. A fight
  of twenty characters is slow, above all in its first seconds.
- **The guide shows what to try.** Welcome keeps the original tiled pool corridor. Its new page **Things to try** says how to play with the water, the glass and the
  characters and where each switch is. Open it with **Open the RTX Remix guide** in the RTX Remix tab.
- **If you have played with these settings before:** what you had changed stays, and what was still at its old default
  moves to the new one, once. If you had turned off the ragdoll joints, active ragdolls or RTX Water's splashes, turn
  them off once more and they stay off.

### Imported characters feel what happens to them (2026-12-24)

- **They are alive.** They breathe, blink, look at you when you come near and away again, smile at a wave or a camera,
  start at a bang, hold the place that hurts, are wary of a gun, gasp in cold water. Two who stand together glance at
  each other, and the others turn round when one of them is hurt. Most of the time they are simply calm.
  ([ADR 0531](docs/decisions/0531-life-and-feelings-of-imported-characters.md).)
- **Everybody has a voice and a temper of their own** and keeps both on every map, in saves and in copies. Change them
  with a right click or on the page **Life and Feelings** in the character library, under Physics & Performance. It is
  EEER, built in for imported characters and written anew for them; models of other add-ons are left alone.
- **They sound like people.** Forty voices gasp, laugh, sigh, hum, cough and cry out, and you hear somebody breathe
  when you lean in. You hear which part of a body strikes, on seventeen kinds of ground, clothed or bare, and heels
  and bare feet sound like heels and bare feet. ([ADR 0539](docs/decisions/0539-imported-characters-are-heard.md).)
- **Active ragdolls: NPCs that keep their balance.** Hit, pushed or lifted with the physics gun, an imported NPC
  staggers, catches itself, falls, and gets up at its own pace. It struggles in the beam, puts its hands out before a
  wall, and throws you off when you stand on it. Fights between NPCs last longer for it. On by default; the switch and
  its sliders are on the page **Dynamic Active Ragdoll**, under Physics & Performance.
  ([ADR 0578](docs/decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md).)
- **Enemies stay enemies.** A hostile character goes for the nearest player until one of the two is dead: it keeps its
  gun on you while it staggers, fires from the floor and crawls to a gun it dropped. A switch on the same page takes
  that back. ([ADR 0563](docs/decisions/0563-hostile-means-hostile-and-whoever-is-stood-on-gets-free.md).)
- **From a deadly hit to a still body there are stages now.** Somebody who is struck down lives on for a while, some
  45 seconds by the wound: breathes, looks for you or a friend, holds the place that hurts, tries to raise themselves.
  Then nothing comes of their own will any more, only breath with longer and longer gaps. Then they are dead. A shot
  in the head takes their will at once, and a second one ends it. Both times have sliders under **After a deadly hit**
  on the page Life and Feelings. ([ADR 0576](docs/decisions/0576-four-stages-from-life-to-death.md).)
- **What strikes a body shows.** For as long as it lies there a hit moves the struck limb and the face, and what
  presses the chest pushes the breath out. A slider, 0 to 200 %.
  ([ADR 0577](docs/decisions/0577-what-strikes-the-dead-shows.md).)
- **Ragdolls from the library can be killed**, by as much damage as a player can take (a slider; 0: never), and
  brought back to life from their menu. Falls and throws only knock them out.
  ([ADR 0564](docs/decisions/0564-the-last-moments-and-what-is-left-of-a-body.md).)
- **Ragdolls can drown, and you can save them.** With their face under water they hold their breath, get themselves
  out when nothing holds them, swim and crawl ashore. Pulled out in time they cough and come to; the use key on their
  chest three times does it at once. A switch and two sliders.
  ([ADR 0565](docs/decisions/0565-ragdolls-can-drown.md).)
- **Their ragdolls move like a relaxed body.** Every part weighs what it weighs on a person, joints end where a
  person's do, and a body that has come to rest lies still. While they are awake they reach for the ground, hold their
  head up, sit, and sleep again when nothing is asked of them. One you pose is not disturbed.
  ([ADR 0532](docs/decisions/0532-muscles-for-ragdolls-inside-the-dynamic-joints.md).)
- **Shots and explosions tear holes in their clothing.** A hole shows the character's own skin or the layer beneath.
  All players see the holes, and they stay when the character falls, and in copies and saves. How fine they are goes
  by your graphics preset, or you choose it on the page **Bullet holes**.
  ([ADR 0530](docs/decisions/0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md).)
- **One entry for each character.** The NPC tab and the player model list no longer show the same character twice
  after a setting of its ragdoll was changed. ([ADR 0560](docs/decisions/0560-one-entry-of-a-character-in-a-size.md).)

### Water that answers (2026-12-24)

- **Every part of a body makes its own splash.** A hand, a foot, somebody who falls flat, a crate: white, torn spray
  that rises and falls, clear strands and drops, a sound by size and speed. With a low sun behind it, a splash glows.
  ([ADR 0541](docs/decisions/0541-what-a-body-does-in-the-water-is-found-part-by-part.md).)
- **Foam that breaks up like foam.** Where something falls in, white bursts up, breaks into cells and strings and is
  gone after about two seconds. ([ADR 0570](docs/decisions/0570-white-water-is-a-film-and-a-cloud.md).)
- **Sunlight dances under water.** The waves gather it into a net of light that runs over sand, tiles and bodies;
  throw something in, and its rings run over the ground. It plays on walls and under bridges, and the ground under
  water stays sharp while you move. ([ADR 0554](docs/decisions/0554-sunlight-under-water-follows-the-waves.md),
  [ADR 0555](docs/decisions/0555-what-is-seen-through-water-keeps-its-place.md).)
- **Diving is no longer one flat colour.** Light comes from above and fades with the depth, sunlight stands in the
  water in shafts, and the distance dissolves in the colour of your own water. Where a map's lake has no bed you see
  deep water instead of a hole. ([ADR 0556](docs/decisions/0556-the-waters-own-light-replaces-the-engines-fog.md),
  [ADR 0580](docs/decisions/0580-a-look-under-water-that-meets-nothing-sees-water.md).)
- **Wet is where the water was.** Whoever waded has wet legs and a dry jacket, a splash wets the side it came from,
  rain the shoulders. You see it by a sheen on skin and cloth and by small drops that sit, slide and dry; colours stay
  as they are. Strength, shine, drops and the time to dry have sliders.
  ([ADR 0573](docs/decisions/0573-wet-is-light-and-lies-where-the-water-was.md).)
- **What comes out drips.** Water runs from fingertips and hair and leaves wet footprints, and when you come up from a
  dive a few drops fall past your eyes.
- **Things ride the waves, and you can dance on the mirror.** In your own game floating crates and bodies rise and
  drift with the waves, and a grenade throws up a white column. Hold C, right-click a character and choose *Stand on
  the water*. You can carry it there with the physics gun.
  ([ADR 0542](docs/decisions/0542-riding-the-waves-standing-on-the-water.md).)
- **New players start with RTX Water's own settings.** They had started with splashes off, waves three times as strong
  and water that hardly bends light. Whoever still has those settings gets the right ones once; a colour, clarity or
  refraction of your own stays. ([ADR 0540](docs/decisions/0540-rtx-water-starts-with-its-own-defaults.md).)
- **The waves cost less.** They are the same waves, worked out in a third of the time, and moving water no longer
  takes up to a millisecond of every frame from the game itself.
  ([ADR 0543](docs/decisions/0543-rtx-waters-core-the-same-waves-for-less.md).)

### Glass that breaks like glass (2026-12-24)

- **Windows break the way their glass does.** An ordinary pane breaks into long daggers with bright edges and leaves a
  hole of the shape that went through. Shop windows and glass doors are tempered: a web of cracks runs out, the sheet
  hangs, tears and comes down as a curtain of little dice. Roof lights are wired glass: they crack and hold. You can
  choose one kind for all windows. ([ADR 0550](docs/decisions/0550-broken-glass-has-a-look-of-its-own.md),
  [ADR 0551](docs/decisions/0551-windows-are-the-glass-their-place-asks-for.md).)
- **Broken glass gives way.** Dice and splinters lie where they came to rest; feet, crates and bodies push them aside,
  bullets throw them up, a grenade sweeps the floor. They lie on tables, crates, cars and stairs, too, and ride along
  with a lift. ([ADR 0568](docs/decisions/0568-loose-glass-gives-way.md),
  [ADR 0579](docs/decisions/0579-loose-glass-lies-on-what-stands-there.md).)
- **What is left in the frame comes off** when you shoot it, strike it, throw something at it or brush it, and
  everybody on a server sees the same. ([ADR 0567](docs/decisions/0567-what-is-left-in-a-frame-is-loose-glass.md).)
- **What breaks a window goes on.** A body, a crate or a player keeps most of its speed, and a bullet hits who stands
  behind the pane. Windows of maps break after a few pistol rounds instead of up to 32. A blast breaks the windows
  near it and cracks those farther off; windows that a map's logic uses are left alone.
  ([ADR 0552](docs/decisions/0552-what-breaks-glass-goes-on.md).)
- **Broken glass shines, and light goes through it.** Rims and splinters are clear and green instead of black, pieces
  throw shadows, and the sun through a window draws soft bands of light on the floor. Lamps and your flashlight are
  mirrored in glass and water. ([ADR 0545](docs/decisions/0545-closed-bodies-of-glass.md) to
  [ADR 0547](docs/decisions/0547-lamps-in-the-mirror-of-glass-and-water.md).)
- **When it rains** in the package's weather, drops run down the windows.

### Smoke, dust and sound (2026-12-24)

- **Smoke, dust, spray, mist and breath are lit.** Under the default sky the game's see-through sprites were black,
  and the smoke of explosions was painted onto whatever lay behind it. Now they are soft clouds in the air, lit by the
  sun, lamps, the flashlight and the sky, and they glow against the light. Dust is a pale earth on every ground.
  ([ADR 0544](docs/decisions/0544-see-through-particles-are-lit-from-a-grid-of-their-own.md),
  [ADR 0571](docs/decisions/0571-smoke-and-spray-are-sprites.md).)
- **Your flashlight no longer burns people white.** At night somebody in front of you keeps their colours in your
  light, from arm's length on, and the place behind them stays as bright as before. **Automatic Brightness** on the
  flashlight's page is its switch. ([ADR 0581](docs/decisions/0581-the-flashlight-does-not-outshine-the-eye.md).)
- **No second, pale weapon in your hand** after the first start of a new version. It could appear while the renderer
  was still preparing its shaders, and it stayed until you left the map.
- **Recordings of our own** for bodies, voices, water and glass: 107 MB. They belong to the package and are not free
  samples. ([ADR 0538](docs/decisions/0538-the-packages-sounds-are-a-part-of-their-own.md).)
- **Beside Sound Muffler Extended** every sound is heard once. That add-on answered for all sounds before others were
  asked. ([ADR 0574](docs/decisions/0574-a-sound-muffler-is-asked-last.md).)

### Fixed on the way (2026-12-24)

- **A blink no longer costs a whole character.** Only what an expression moves is sent to the graphics card, 0.16 MB
  instead of 2.5 MB for a blink of a typical character, and characters with bullet holes are as light as those
  without. ([ADR 0536](docs/decisions/0536-a-changed-expression-uploads-what-it-moves.md).)
- **Nobody jumps when a ragdoll and an NPC change places**, and whoever is alive is seen. An enemy could be there,
  armed and never drawn; a character spawned on a slope could fall through the ground. A new character now waits until
  you see it. ([ADR 0562](docs/decisions/0562-what-one-sees-of-a-character-never-jumps.md).)
- **An arm no longer flies out when you let go of a ragdoll.** On about one model in ten an upper arm overlaps the
  chest, and the game's physics threw it out.
- **Thumbs no longer bend backwards.** A limp character's thumb rests beside the index finger, a little bent, and the
  four fingers relax one a little more than the other.
  ([ADR 0585](docs/decisions/0585-which-way-a-finger-bends-is-said-once.md).)
- **Playing with others.** Joining a game no longer downloads every character the host has saved: your game fetches
  the ones you meet, the nearest first, and shows their names until then. The host's game no longer stops for it.
  Guests see and hear glass fall on servers with the game's default settings, and whoever has no RTX sees a pane
  instead of running into something invisible.
  ([ADR 0584](docs/decisions/0584-a-guest-fetches-the-characters-that-stand-there.md).)
- A player with an imported character was seen twice after dying; a lake seen through a window or a glass was dark
  green; a dark square flashed on calm water when it began to move; bullets into sand left dark squares by torchlight;
  a long coat could change its colour while its wearer stood still; labels of checkboxes were cut in half at 4K.
- Guests without RTX get Sandbox's own lamp and light on a host that plays with RTX.
  ([ADR 0561](docs/decisions/0561-guests-without-rtx-get-sandboxs-lamp-and-light.md).)
- The package is about 0.3 GB larger now. The first start prepares new shaders, and the first time a character appears
  as a ragdoll it is built once more, which takes a fraction of a second.

### More frames, shorter stops and less memory, above all with imported characters (2026-12-23)

- **What this update is about.** Playing with RTX got slower and heavier with every imported character, and on a computer
  that has other work to do. We measured where the time and the memory go and changed that, part by part. The settings and
  what you see stay as they were; where a pixel differs, it is by less than you will notice. On our computer (RTX 5090,
  3840x2160, gm_construct) a frame took 12.6 ms and takes 10.5 now, with one detailed character 12.5 and 10.9, with four
  14.5 and 11.3. On the large map gm_csgoagency at 1920x1080 it took 10.9 ms and takes 6.9.
- **A new character no longer freezes the game when it appears.** The first frame that showed a character had to read and
  copy all of its RTX textures and the game's own, 260 to 550 MB: one frozen frame of 170 to 430 ms. Both are loaded in
  the background now, from the moment the game has read them, and the character still appears with every texture sharp
  from its first frame. The server makes it in small steps, too. The longest stop of a first spawn was 128 and 855 ms
  in two starts and is 78 and 101 now. What is left are short stops while the game itself loads very large pictures.
  ([ADR 0524](docs/decisions/0524-a-new-objects-textures-are-loaded-before-its-first-draw.md),
  [ADR 0517](docs/decisions/0517-a-character-is-loaded-once-and-made-in-parts.md).)
- **Things appear without the game stumbling.** Whenever something appeared, three parts of the RTX package looked at its
  materials and made the game wait for the renderer, about 16 ms each time. Now one no longer asks, one knows the answer
  already, and one does it where the game waits anyway.
- **Imported characters cost less in every frame, several at once most of all.** The shape of a character is worked out
  where it is drawn, parts that look alike are drawn together, and a character that holds still sends nothing to the
  graphics card. In a test with four of them at 1920x1080 this alone took 6 to 12 % off a frame.
  ([ADR 0519](docs/decisions/0519-a-characters-vertices-are-made-where-they-are-drawn.md).)
- **They cost the graphics card less, too.** Their shape travels to the card beside the picture's work instead of in front
  of it: at 3840x2160 one character of 131,000 vertices takes 0.5 ms less of the card in every frame and four take 2.2 ms
  less. And most of their triangles no longer stop every ray to look at the texture, which saves another 0.1 to 0.5 ms in
  a close-up. ([ADR 0525](docs/decisions/0525-mesh-uploads-on-the-transfer-queue.md),
  [ADR 0523](docs/decisions/0523-moving-characters-keep-their-history-and-micromaps-are-sized-per-triangle.md).)
- **The light on a moving character is steadier.** The renderer took every part of a character that moves for a new object
  in each frame and forgot the light it had already worked out for it. Now it recognises them.
- **More frames on NVIDIA cards when the graphics card is the limit.** The renderer compiles its large shaders for the
  settings you use and leaves out the code of everything that is switched off. At 3840x2160 with one detailed character a
  frame took 12.2 ms and takes 11.6 with this alone. This happens in the background, some seconds after a map has loaded or
  you have changed a rendering setting; until then the game runs as before. `rtx.bakeShaderOptions = False` turns it off.
  ([ADR 0527](docs/decisions/0527-options-compiled-into-the-path-tracing-shaders.md).)
- **Small steps of a frame run beside the large ones.** The clouds and the haze of the sky and a part of the lighting no
  longer hold the graphics card up between two large steps. That took 0.25 ms off a frame at 3840x2160 in our test, and
  the picture is the same.
- **Gigabytes less memory once you have seen a few characters.** Garry's Mod keeps a second copy of every texture in the
  computer's memory until the map changes. Copies that nothing needs are packed now, without loss. With ten characters one
  after the other that was 5.5 GB; on graphics cards with 15 GB or more some 4 GB of it are free again. Video memory that
  is no longer needed goes back to Windows as well.
  ([ADR 0522](docs/decisions/0522-idle-copies-of-game-textures-are-packed.md),
  [ADR 0518](docs/decisions/0518-memory-lies-by-how-long-it-stays.md).)
- **Less video memory for see-through surfaces such as fences and leaves:** on gm_construct 6 MB instead of 98 MB for the
  data that tells rays where a surface has holes. Imported characters take hardly any of it now; several of them could
  take up to 700 MB.
- **Much less memory with a large library of characters.** The Model Hotloader kept everything about every installed
  character and every saved NPC in the game's memory. It now keeps what its lists show and reads the rest when you open or
  spawn one. With 535 characters and 467 saved NPCs that is 390 MB less. A character in a game you host is also loaded
  once instead of twice: 57 MB instead of 238 MB for one with 131,000 vertices.
  ([ADR 0514](docs/decisions/0514-the-library-keeps-briefs-of-its-characters.md),
  [ADR 0515](docs/decisions/0515-saved-carriers-are-read-at-their-first-use.md).)
- **A map's start does less with a large library.** It no longer reads the files of every character and every saved NPC,
  and the check of your Workshop characters, which held up nearly every frame of the first half minute, takes a small
  share of each frame. With 535 characters the start of a map took 24 seconds; it takes 13 the first time and
  7 from then on.
- **The first dance of a session no longer stops the game for seconds.** The MMD animation player reads a dance while the
  countdown runs. On a computer that was badly overloaded the longest stop fell from 5.8 to 0.3 seconds. Dances also take
  a third of the memory, and several dancers at once cost less processor time.
  ([ADR 0516](docs/decisions/0516-a-dance-reads-what-it-needs-in-its-countdown.md).)
- **No more stutter when night falls.** The pictures of the night sky were read while the Sun set, in four frames of 27 to
  222 ms at 3840x2160 on a busy computer. Now they are read in the background before they can be seen, and the longest
  frame there takes 14 to 15 ms. The night looks the same.
  ([ADR 0524](docs/decisions/0524-a-new-objects-textures-are-loaded-before-its-first-draw.md).)
- **Steadier frames while other programs keep the processor busy.** The renderer's own threads get a processor at once,
  and a frame no longer waits for a helper that has none: when our processor was full, such a wait took up to 8.7 ms, and
  now 0.8 at most. The work on characters is shared between eight processors at most instead of nearly all of them.
  `rtx.raiseFrameThreads = False` turns the first part off; computers with fewer than 8 logical processors are left as
  they were. ([ADR 0526](docs/decisions/0526-the-frames-threads-and-a-draws-preparation.md).)
- **More frames on large maps and in rooms full of props.** For every object the game draws, the RTX fixes went through
  all the settings of its material again, to look for a second texture that most materials do not have. They now remember
  what cannot change and look only where something can. The renderer does less for each object as well. With 600 props in
  view a frame on gm_csgoagency took 14.1 ms and takes 9.2 now, without them 10.9 and 6.9 (1920x1080).
  ([ADR 0513](docs/decisions/0513-what-the-texture-tracker-costs-a-repeated-draw.md).)
- **The game stops less often to clear up.** The package's scripts left 214 KB of garbage in every frame of an empty
  scene; now it is 8 KB, and 19 KB instead of 245 with four characters. Clearing up ends with a short stop of the whole
  game. It used to run all the time and now begins only when there is something to clear.
  ([ADR 0520](docs/decisions/0520-the-packages-lua-works-when-something-changed.md).)
- **Other add-ons' HUDs and effects cost less with RTX on.** The package watches what every add-on draws, to keep off what
  RTX cannot show. Its share of such a call is about half of what it was, or less.
- **A toolgun in your hand costs less than a third of what it did.** The sharp copy of its screen was cut into 128
  triangles anew in every frame, each with a draw of its own. It is drawn in one piece now and looks the same.
- **The labels of RTX lights you placed cost a third of what they did.** With ten of them in view they took 3.5 ms of
  every frame; now it is 1 ms. They look the same.
- **The first fight on a map stutters less.** The first drop of blood of each of the 26 patterns loaded its picture in the
  middle of a frame, and the first hit made some fifty materials. In a test with twenty hits the long stops went from 13
  to 3 and the longest frame from 52 to 39 ms. The patterns now load while the drops still fly, one at a time.
- **A large pile of broken glass no longer holds up a frame.** 440 pieces cost 12 ms in one go, and again for every piece
  that came to rest later. The pile is built in parts now, and only the parts that changed.
- **The lens flare costs a third of what it did** while the Sun is in view, 0.04 ms instead of 0.13 at 3840x2160. It looks
  the same.
- **RTX textures are sharp from the first frame after a map change.** They used to sharpen over the first few frames.
- **Fixed: now and then a character did not appear in a game you host,** with a message that ends in "Cannot read ...
  .json". Both ends of the game wrote and read the same small file at the same moment.
- **Fixed: a possible cause of rare crashes some time after a map's start.** The RTX fixes' settings for each map kept a
  list that the game's Lua engine could throw away while it was in use.
- **Fixed: a very rare fault in the renderer's helper threads that could crash the game.** A helper that was interrupted
  at the wrong moment could break the task that came next.

### Add-ons no longer lose data to a fault in the game's Lua engine (2026-12-23)

- **Garry's Mod's Lua engine could throw away data that an add-on was still using, which can end in a crash minutes
  later.** It happens only in code the engine speeds up while a map is still loading, and it can hit any add-on. The RTX
  package made it last longer: since 2026-12-17 it lets the engine keep much more of that sped-up code. Now the code from
  loading is thrown away once when the map has started, and the engine makes it again without the fault. Found in our own
  tests. ([ADR 0521](docs/decisions/0521-code-compiled-while-loading-is-thrown-away-once.md).)

### A crash in a test counts only when the computer was quiet (2026-12-23)

- For developers, not in the RTX package: a test session now records what other programs did with the graphics card, the
  processor and the memory, and a crash beside another game or a build is logged as inconclusive
  ([ADR 0465](docs/decisions/0465-a-crash-counts-only-on-a-quiet-machine.md)).

### Dancers stand on the floor (2026-12-22)

- **The feet of a dancing character now stay on the ground by themselves.** A dance is made for one body, and on any
  other the shoes sank into the floor or hung over it, by another amount in each pose. The MMD animation player now finds
  the right height for every moment of the dance, for your character's legs, shoes and size. That goes for imported
  characters, resized ones, NPCs and your own player model. Jumps keep their height, and so do high stages and flights.
  Characters that sit, kneel or lie are on the floor too.
- In 107 dances built for 43 imported characters, the soles of a standing dancer are now within half a unit of the floor
  in 98 % of the frames instead of 70 % (a player is 72 units tall). Garry's Mod's own characters gain more. In the dance
  that comes with the player, Kleiner's shoes used to be 3 units deep in the floor on average and Alyx's 4, and at times
  6 and 7.
- **The slider "Pelvis Z playback offset" never did anything. "Height offset" takes its place, and it works,** also
  while the dance is playing. Leave it at 0 unless you want a character higher or lower.
- "Keep the feet on the ground" is on the tool's Build & Playback page and is on by default. Turn it off to have dances as
  they were. Dances you have already built need no new build.
  ([ADR 0463](docs/decisions/0463-dances-keep-the-feet-on-the-ground.md).)

### The dance light no longer burns characters white (2026-12-22)

- **With Uniform lighting on, the light of the MMD animation player no longer burns somebody white who only stands there.** It
  used to mind dancing characters alone. When you looked past an NPC, a ragdoll, another player or an imported character into the
  distance, it went up to sixteen times its strength for what lay far away. Now it is set for whoever stands nearest in it.
  Dancers still come first, and with Uniform lighting off nothing changes ([ADR 0462](docs/decisions/0462-the-dance-light-minds-whoever-stands-in-it.md)).
- The same light now goes dark while another add-on's camera has the picture, as the RTX flashlight does.

### "Recalculate normals for RTX" sits with its siblings (2026-12-22)

- **The switch "Recalculate normals for RTX" moved** from under the import button of External Models to **RTX Remix > Rendering >
  Model outlines**, beside Imported game PBR, Hide painted shadows and Solid hair. It is about how imported models look under
  RTX and acts on all of them at once, without a new import. Your setting is kept. Its explanation now stands below it, and
  the guide's Common problems say when to turn it on.

### Video memory: camera cuts no longer fill it (2026-12-22)

- **If your game became slower and slower in a long session, or ended with too little video memory, this may have been
  the cause.** Whenever the view jumped, at a teleport, a respawn, a change of camera or in a dance with camera motion,
  RTX Remix took about 50 MB of video memory and seldom gave it back. In our tests, 60 such jumps in a minute and a half
  took 3 GB, and going back and forth 14 times in 38 seconds took 1.4 GB. It has been so since the first version that we
  can check. It concerned NVIDIA cards with the normal setting for indirect lighting.
- **Now such a jump takes no memory.** Teleports, respawns and cameras within about 15,000 units, almost half the width
  of the largest possible map, cost nothing. After a jump farther than that, or a new map, up to 100 MB can stay taken
  for a while, never more.
- **After a teleport into a dark room its light is right sooner.** The walls no longer glow in the first pictures, and a
  near jump keeps the light the game has already worked out.
  ([ADR 0461](docs/decisions/0461-the-radiance-cache-stays-over-a-camera-cut.md).)

### Characters come without the long stop, and stay themselves round a corner (2026-12-22)

- **The game no longer stands still for a second or two when an imported character comes for the first time.** It used to
  load all of the character's textures in one go. Now it loads them one after the other before the character is there, and
  you can go on playing meanwhile. We called four characters that had not been there before. The longest stop was 1.2
  seconds for one with 400 MB of textures and 2.1 seconds for one with 779 MB. It is a third of a second now for two others
  of nearly the same sizes. Other games ran on our computer meanwhile, so yours should need less, before and after.
- **The same goes for the library.** The first click on a character no longer stops the game: its preview appears about a
  second later than before instead. You can click through the list, and only the character you stay with is loaded.
- What is left is one short stop for each very large texture. Characters that come with a save or a duplication, and a
  change of your player model, still load everything at once.
- **Walk round a corner and back, and a character is still the same.** As soon as it was out of sight it was taken apart, and it
  was made anew when you came back, with hair and clothing that hung as if it had just been called. It now stays as it was
  for ten seconds, and the last four you saw for a minute. A character you remove is gone at once, also out of sight.
- **Fixed: changing the number of workers in the performance settings while a character was loading could, very rarely, crash the
  game.** That came with the last update. We found it in the code, nobody had reported it.

### Menus and HUDs cost less of every frame with RTX on (2026-12-22)

- **Menus and HUD add-ons take less time from every frame while RTX is on.** They are drawn from many small pictures, a
  button or a box alone from up to nine: a menu with a hundred of them draws nine hundred in every frame. For each one the
  part of the package that keeps effects off which RTX cannot show looked up anew which add-on was drawing. That never
  changes, so it is remembered now.
- **How much it was, and is:** in a menu with a hundred buttons and boxes this look took 1.4 ms of every frame, and with
  twenty HUD add-ons of 25 icons each 1.9 ms. Now it is 0.33 and 0.45 ms. At 60 frames a second a frame has 16.7 ms. We
  measured this part by itself on our computer, not in a running game.
- **Who will notice:** players with many HUD add-ons, or with a full menu open, whose processor sets the pace. Where the
  graphics card does, as it often is with RTX, the frame rate stays what it was. Nothing looks different, and the same
  effects stay off. ([ADR 0511](docs/decisions/0511-the-render-guard-looks-a-drawing-calls-caller-up-once.md).)

### gm_construct: clearer evenings (2026-12-22)

- **The RTX sky over gm_construct is clearer since the last upload, above all in the evening and in fog.** It had taken the
  floor of the map's hidden skybox room, 212 m over the plaza, for the ground, so that everybody stood in a mist eight times
  too thick. The room has been left out since the midday sun was mended, and the sky now finds the right ground.

### Characters appear with less of a stop, and cost less in every frame (2026-12-22)

- **The game stops for a shorter time when an imported character appears for the first time.** We called the same
  character, one with 66 materials and 15 large textures, with the last version and with this one. The last version
  stood still twice, for 1.2 and for 1.6 seconds; this one stands still once, for 1.5 seconds. All long frames together
  went from 6.0 to 3.0 seconds. Two other games ran on our computer meanwhile, so yours should need less, before and
  after. One stop is left, and we know it is there.
- **Much of what is gone was work that nobody needed.** For each of a character's materials the game read a
  whole texture, only to find it too large for a check that looks for textures of a single colour. For the character
  above that adds up to 1.75 GB, for others of the same library to between 0.3 and 4.4 GB. It now reads only the
  textures that are small enough for the check. It did the same with a map's large textures shortly after a map had
  loaded.
- **A character's face costs less when it appears.** To keep the white of the eyes steady, the game read the face's
  texture three times when it first appeared in a session. It now compares samples, and prepares a new face in small
  pieces.
- **More of a model is prepared while it loads**, beside the game, and small models no longer push larger ones out of
  memory that are needed again a moment later.
- **A second character of the same model has less to prepare**, and so has one that comes back into view.
- **Every frame with a character has less to do:** about 2,500 of the 22,000 questions that the game was asked in one
  frame with two characters are gone. Once a second there were 8,000 more in a single frame, about names that never
  change; the game remembers the answers now.
- Hair and clothing notice within a sixth of a second when an object is hidden or shown in an unusual way. When it is
  hidden the usual way, they notice at once, as before.
  ([ADR 0458](docs/decisions/0458-what-is-done-in-the-frame-a-character-appears.md).)

### gm_construct: the midday sun reaches the ground again (2026-12-22)

- **On gm_construct the sun now lights the ground at every hour.** In summer, from about 8 in the morning to 4 in the
  afternoon, the whole map lay in the shadow of something you could not see, and a tiny city hung high in the sky. Both
  were the map's 3D skybox: a small model of the hills and the town around the map, in a closed room above it. The game
  alone never draws that room as a part of the map. RTX draws the whole map at once, so it drew the room too. It now
  leaves it out, on every map that has one. At noon the plaza gets more than ten times as much light as before, and
  things cast sharp shadows.
- **Most other maps look the same as before.** Of 43 maps with a 3D skybox that we checked, two more had a part of the
  ground in such a shadow, gm_construct_renovation and gm_brmovie_complete. They get their sun back there too.
- **Nothing else of a map is left out**, and a map that shows its own sky still shows its 3D skybox with it (RTX Remix
  tab > Sky and weather > This map).
- If a map looks wrong, type `rtx_patch_hide_skybox_room 0` in the console and load the map again; please tell us which
  map it is. The same switch is **Hide the 3D Skybox's Room** in the RTX Remix tab > Rendering > Performance > Advanced:
  Engine Patches.
- If you fly into that room yourself with noclip, parts of it can still throw shadows on the map afterwards, until you
  look up at the sky once ([ADR 0457](docs/decisions/0457-the-3d-skyboxs-room-stays-out-of-the-whole-map-drawing.md)).

### The loading screen's texts after a change of the language (2026-12-22)

- **If you once chose a language for the RTX menus and then went back to Automatic, RTX Remix's texts on the loading screen
  and in the main menu are back.** That choice left an empty file, and since an update of Garry's Mod its main menu raises an
  error when it reads one, about fifty times at every start. The file is deleted now, and an empty one is not read.

### The Enhanced sky: sun dogs and the other ice halos (2026-12-21)

- **Where the Enhanced sky has high ice cloud (cirrus), its crystals now draw the halos real ice makes**: the 22
  degree ring with its red inside edge and the darker sky within it, bright sun dogs on either side of a low sun, the
  rainbow-coloured circumzenithal arc high overhead while the sun is under 32 degrees, the circumhorizontal arc far
  below a sun over 58 degrees, the faint 46 degree halo and parhelic circle, and the upper tangent arc that grows into
  the circumscribed halo once the sun is above about 29 degrees; at night the same around the Moon. They follow the
  cirrus' streaks, hide behind lower clouds, fade as the ice thickens, and show in water, glass and mirrors like the
  rest of the sky. **Halos and sun dogs** in the Enhanced sky editor's Light and mist turns them off (0) or scales
  them; a look's **Ice halo** still sets how strongly its own cirrus draws them. Of the built-in weathers, Partly
  cloudy has cirrus ([ADR 0446](docs/decisions/0446-ice-halos-in-the-enhanced-sky.md)).

### FSR 3 frame generation: no more freeze at a change of the resolution (GitHub issue 49, 2026-12-21)

- **The game no longer freezes or crashes when you change the resolution or the window's size while FSR 3 frame
  generation is on.** It could happen with every package that has the feature.
- **We fixed five mistakes in how the renderer uses AMD's library**, after a player with an RTX 3060 reported that the
  game crashed seconds after FSR 3 frame generation was switched on. We could not make that crash happen on our own
  card, so we do not know yet whether it is gone. If you had it, please try again and tell us in the issue. (Runtime
  patch 0149, [ADR 0452](docs/decisions/0452-fsr-frame-generation-by-fidelityfxs-rules.md).)
- **The start-up hint no longer suggests FSR 3 frame generation to owners of RTX 20 and 30 cards** until a player with
  such a card confirms that it is stable. It is still in the RTX Remix tab and in the Remix menu (Alt+X).

### Advanced MMD Animation Player: your own music from a folder (2026-12-21)

- **Your own music for a dance no longer needs the Model Hotloader, or a game you host.** Put MP3, OGG or WAV files in
  `garrysmod/data/mmd_vmd_npc/music_import` (in Steam: right-click Garry's Mod, Manage, Browse local files; the folder
  is there once a map has loaded with this version). In the Motion Manager, select a dance and click Choose Your
  Music…: a window lists that folder's files; choose one and click Use for This Dance. It plays instead of the dance's
  music on your computer only; other players hear the dance's own music. A dance that is already playing switches to it
  at once, and Use the Dance's Music switches back. Files are copied, so you may remove them from the folder afterwards.
  Choose a File… in the same window still opens Windows' file dialog where the motion importer's file access is there
  ([ADR 0449](docs/decisions/0449-a-players-music-from-the-music-folder.md)).
- **Name the files with the letters A-Z and digits.** Garry's Mod may not be able to open a file whose name has other
  letters (a Japanese title, for example) or two dots in a row; the window then asks you to rename it. If the game can
  play such a file from the folder, it does, and the window tells you to keep it there.
- When a dance was paused before its music began and stayed paused past that moment, the music never started. It now
  starts when it is due.
- The standalone Advanced MMD Animation Player (Workshop item 3718373357) plays your own music from the folder too, and
  has the round of 2026-12-20's fixes: music in step after a lag, Play From Frame, the actors' tags drawn on the screen.

### Garry's Mod on Linux (Proton): the first map loads (GitHub issues 33 and 48, 2026-12-21)

- **On Linux, the game no longer closes while the first map loads.** The Model Hotloader unpacked its characters with a
  Windows function that Proton does not have. Under Proton it now uses code of its own. You need Proton 11 or newer, an
  NVIDIA RTX card with NVIDIA's own driver, loader 1.1.0 or newer, and these launch options:
  `WINEDLLOVERRIDES="winmm,wsock32=n,b" %command%`. The steps are in the
  [README on GitHub](README.md#linux-proton). The fix ran with Proton 11 on one computer on 10 December. This finished
  package has not run on Linux yet, so please tell us in GitHub issue 48 how it runs on yours. There is no DLSS frame
  generation, no NVIDIA Reflex and no Neural Radiance Cache under Proton, and AMD cards are not tested
  ([ADR 0379](docs/decisions/0379-garrys-mod-under-proton.md)).
- **On Windows nothing changes.** Every character still unpacks with Windows' own function. Character packs made on
  Windows open under Proton, and packs made under Proton open on Windows; those are larger, because they are not
  compressed.
- GitHub's package workflow can read the package's files again (`tools/inputs.py` did not start the way the workflow
  runs it, since 2026-12-02).

### RTX Remix takes 300 MB less space (2026-12-21)

- **The renderer's file is 101 MB smaller**, 540 instead of 642 MB, and your computer keeps it up to three times: in the
  Workshop download, in the game folder, and as the previous version to go back to. Its shaders held 228 exact repeats,
  now stored once. The picture and the speed are the same (runtime patch 0151,
  [ADR 0456](docs/decisions/0456-shaders-with-the-same-spir-v-stored-once.md)).

### Safer: what maps, add-ons and servers can do in your game (2026-12-22)

- **The RTX files of a Workshop item can no longer make Windows look for files on another computer.** RTX Remix now
  refuses such paths wherever a Remix mod can name one. Maps and packs that keep their files in their own folder, as all
  of ours do, look the same as before (runtime patch 0150,
  [ADR 0455](docs/decisions/0455-a-mods-files-name-no-other-computer.md)).
- **An add-on, a map or a server can set a Remix option only to a value of the kind that option takes.** Text with
  control characters or quotation marks is refused, and the options that hold colours or strengths for textures take
  only such lists. The console says what was refused. Nothing in the package sends other values, and the settings you
  chose stay as they are.
- **A few rare crashes are closed.** While the package's native files read the map, a texture or an imported character,
  an add-on's Lua can run in between and remove what they are reading. They now keep it until they are done.
- **If the file with your choices about loader updates cannot be read, no update installs by itself.** The main menu
  offers the update, and you decide.
- Four render settings that could freeze the game at absurd values have an upper limit now, and no text setting can write a
  second line into RTX Remix's settings file.
- For developers: what a native function may hold while Lua runs, and the checks for it, are in
  [ADR 0454](docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md). `check_repo.py` finds Steam account
  ids in text files. The debug module is 0.2.3.

### A missing loader file is named; the README's answers on data and disk space (2026-12-21)

- **If one of the loader's two files is gone, a window in the game now tells you which one.** On Garry's Mod's default
  branch RTX Remix needs `winmm.dll` and `wsock32.dll` in `bin\win64`. The window for a game without its loader told you
  to put back only `winmm.dll`. RTX did not come back with that, and the window did not show again. It now names both
  files and the missing one, in all seven languages
  ([ADR 0459](docs/decisions/0459-the-leftovers-window-names-the-missing-loader-file.md)).
- **The README on GitHub now says what is sent over the internet.** RTX Remix sends crash reports and usage data to
  NVIDIA only if you allow it. The Model Hotloader sends the names in a model you import to Google Translate, unless you
  clear that box in the import window. The loader asks GitHub for a new version when you click Check for a loader update.
- **RTX needs about 8 GB of disk space**, not 10.5: 3.5 GB for the download, 3.5 GB in the game folder and, after an
  update, the previous version of the files that changed. The README said twice as much for the game folder.
- For developers: AGENTS.md, which every agent session loads, is 15 KB instead of 128 KB, and a check keeps it under
  15 KiB.

### Leftover RTX: its removal no longer refused at random (2026-12-22)

- With the loader gone, the RTX package removes itself from inside the game, but not while another Garry's Mod runs from the
  same folder. **One of the game's own helper programs that had just closed, or a virus scanner reading one small file at that
  moment, no longer counts as another game**, so the removal no longer waits for your next start without a reason.

### The classic install's settings, every one accounted for (R2, 2026-12-21)

- **Nothing changes in the picture.** The RTX package's Remix defaults, taken from the classic RTX install in
  October, held 15 settings that no runtime of the package reads, and that the classic install's own runtime of that
  time did not read either: settings of an older auto exposure, an older local tonemapper and an older bloom, and a
  texture category of another runtime's nightly. They are left out now, so a later runtime update cannot start using
  values the classic install no longer used. The settings in effect are the same before and after: the list "Effective
  RtxOption values" in the runtime's log
  ([ADR 0447](docs/decisions/0447-classic-options-no-runtime-reads.md)).
- Every runtime build now checks that each setting in the package's Remix layers is one the runtime has
  (`tools/remix_layer_options.py`, run by `runtime/build_runtime.ps1` before compiling), so an update that drops or
  renames one stops the build instead of the setting being lost without a word.
- The settings file of the low performance tier now says what Remix's low-memory mode does since the runtime update of
  2026-12-17: a Remix mod's textures larger than 2048 pixels are used at 2048, and smaller ones are not cut. The file
  still said that all of them lose their largest size. Only this comment changed, no setting.

### Materials from RTX Water and add-ons read as they were made (2026-12-21)

- **The runtime reads the materials that RTX Water and add-ons make through the RTX fixes (the Advanced Material
  Editor's RTX materials, Seamless Portals) as their modules wrote them again.** Since the runtime update of
  2026-12-17 it read 32 bytes past the end of each such material, so a material could pick up a stray texture
  scroll, offset, scale or rotation from whatever came after it, and in rare cases the game could crash. No visible
  effect was found in the package's own uses: RTX Water's surface ignores a material's texture transform. Runtime
  patch 0147 ([ADR 0445](docs/decisions/0445-old-api-clients-material-extensions-read-at-their-own-size.md)).

### A lens flare from the sun (2026-12-20)

- **With the sun in view, the camera's lens now flares**: six-sided ghosts along a line from the sun through the
  middle of the screen, a faint ring and thin rays around the sun, in the sun's own colour, orange at sunset. The flare
  fades as walls or clouds cover the sun and is gone when the sun leaves the screen. To turn it off, set **Lens
  flare** to Off on the RTX Remix tab (it also needs Post effects on), and keep that as you keep the tab's other Remix
  settings: Save Settings in the Remix menu (Alt+X), or tick Reapply these overrides at every launch. Its strength,
  ghosts and rays have sliders in the Remix menu with the other post effects. Not drawn in VR
  ([ADR 0442](docs/decisions/0442-a-lens-flare-from-the-sun.md)).

### The Enhanced sky: no starburst overhead in water, glass and mirrors (2026-12-20)

- **Clouds overhead are no longer drawn as a starburst in reflections.** Looking straight down at calm water, or at a
  mirror or a window that shows the sky above, the clouds around the point overhead became streaks pointing at it, and
  from under RTX Water the same showed at the top of the sky. They now look like the rest of the reflected sky's
  clouds, and the sky nearer the horizon is unchanged. `rtx.atmosphere.numos.cloudDomeZenithFilter = False` brings back
  the earlier look to compare ([ADR 0441](docs/decisions/0441-no-starburst-at-the-zenith-in-reflections.md)).

### RTX Water: the sky and the world above, seen from under the water (GitHub issue 46) (2026-12-20)

- **From under RTX Water you see the sky again.** Looking up from under the water showed a black sky, and the city
  and everything else above the water dark blue; the surface let you see straight through it at any angle. RTX Water
  now tells the path tracer that the camera is in the water: overhead, the sky and the world above show through a
  bright circle in the surface (Snell's window), past it the surface mirrors the water below, as real water does, and
  the water dims and tints what you see with distance, by its type: in clear water you see across a pool, in a lake
  far things fade into the water's colour. Views from above the water do not change. `rtx_water_underwater_camera 0`
  in the console brings back the earlier view
  ([ADR 0440](docs/decisions/0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md)).

### Add-ons' labels and HUDs no longer switch RTX off (2026-12-20)

- **A label, name tag or screen that an add-on draws in the world no longer turns the rest of the picture into the
  game's own unlit look.** Garry's Mod draws such labels with its 2D textures, and RTX Remix took the first one it saw
  for the HUD: from there everything was drawn without path tracing, your hands and weapon flat, and on maps that show
  their own 3D sky (the skybox around the map) the whole frame, before the world itself, could lose RTX. The Advanced
  MMD Animation Player's tag over an actor waiting for its dance did this. Such labels are now path traced with the
  scene, lit and hidden behind walls like everything in it.
- **Labels an add-on draws in the 3D sky by mistake are left out.** Add-ons draw tags from hooks that the game also
  calls for the 3D sky, before the world; they meant the world, where they are still drawn. The console names each
  one once (`[nativeloader] RTX scene: ...`).
- **The HUD keeps its place over the picture.** RTX Remix now puts the path-traced picture down as soon as the world,
  your hands, your weapon and their effects are drawn, so every HUD, a tilted 3D one too, is drawn over it as
  before. A label an add-on draws in the world now looks plain under RTX (a pale panel, like text without a box always
  did), since it is part of the path-traced picture. `nativeloader_guard_scene_ui 0` in the console turns both changes in the game off
  ([ADR 0431](docs/decisions/0431-ui-drawn-in-the-3d-scene-keeps-path-tracing.md), runtime patch 0143).

### Model Hotloader: relaxed fingers on ragdolls, your player model's body groups (GitHub issue 47) (2026-12-20)

- **Relaxed fingers stay curled on Model Hotloader ragdolls next to other add-ons.** With the Dynamic Ragdoll Collision
  Joint on, a ragdoll's fingers went flat, and stayed flat, as soon as another add-on changed one of the ragdoll's
  bones on the server: eye tracking such as EEER's or the Eye Poser's, Edit Bones. The game then puts every finger
  back, and the relaxed fingers took that for the Finger Poser's pose and gave the hand up. They curl again at once
  now; a hand the Finger Poser posed stays as it posed it, and relaxes again once the Finger Poser resets it
  ([ADR 0437](docs/decisions/0437-relaxed-fingers-survive-server-side-bone-changes.md)).
- **Your player model keeps the body-group preset you chose (GitHub issue 47).** A preset from the library's Body
  groups window reached ragdolls and NPCs, but the player model lost it: Enhanced PlayerModel Selector and Sandbox
  set every part from your own bodygroup setting right after it, and a character chosen with a player model selector,
  or on the next map, got no preset at all. Your player model now shows the preset chosen on the library's panel when
  you used it as your player model, otherwise the character's default preset, also after respawns, with Enhanced
  PlayerModel Selector and on every map; it changes at once when you edit that preset
  ([ADR 0438](docs/decisions/0438-a-player-model-keeps-its-body-group-preset.md)).
- **Fingers touch surfaces is off by default while it is being fixed,** and no longer on the Dynamic Ragdoll Collision
  Joint tab. If it was on only because it was the default, this update turns it off; Relaxed fingers and Finger curl
  stay where they were ([ADR 0436](docs/decisions/0436-experimental-finger-settings-on-a-hidden-tab.md)).

### Advanced MMD Animation Player: music that stays with the dance, your own music, play from a frame (2026-12-20)

- **A lag no longer leaves a dance out of step with its music.** A frame that took more than half a second (a slow
  screenshot, a hitch) cost the dance time that the music did not lose, and the two stayed apart until the dance was
  started again. Each player's music now keeps to where the dance is: after a hitch it is put back in step at once
  (you hear the moment of the freeze again), a pause and a resume keep it in step, and in single player it waits while
  the game is paused. It also plays at the game's speed when the game is slowed down
  ([ADR 0433](docs/decisions/0433-a-dances-music-keeps-to-the-dances-clock.md)).
- **Your own music for a dance.** In the Motion Manager (`mmdvmd_menu`, or the spawn menu's Motion importer
  tab), select a dance and click Choose Your Music…: an MP3, OGG or WAV file of yours plays instead of the dance's
  music, or gives a dance without music one, with its own offset. It is kept on your computer and plays only for you:
  other players hear the dance's own music. Use the Dance's Music goes back. Choosing a file needs the motion
  importer's file access (the Model Hotloader, in single player or a game you host); the line says why when it is not
  there ([ADR 0434](docs/decisions/0434-a-players-own-music-for-a-dance.md)).
- **Play a dance from any frame in the debug window.** Play From Frame plays the dance on the window's actor from the
  frame in the box (pick it on the timeline), with its music, camera motion and expressions, after the start delay;
  the timeline follows it, and Stop Dance shows the frame it stopped at
  ([ADR 0435](docs/decisions/0435-the-debug-window-plays-a-dance-from-a-frame.md)).
- **The tags over the actors you assigned no longer stop RTX's path tracing.** They were drawn in the 3D world with a
  texture RTX Remix counts as part of the user interface, which left the rest of the frame (and on maps with a 3D
  skybox the whole frame) without path tracing; they are drawn on the screen now, hidden behind walls and faded with
  distance.

### MW Base scopes and red dots under RTX (GitHub issue 43, 2026-12-20)

- **Modern Warfare Base scopes show their crosshair and the zoomed view again.** Aiming down a magnified scope of MW Base
  or of an add-on for it (such as MWB Extend Attachment's scopes on the Hyeon Burst) showed the lens as a flat,
  green-tinted or black disc with no crosshair. MW Base cuts the lens out of the scope with a drawing trick that RTX
  Remix's path tracer does not have, so the path tracer drew the scope's glass and hid the crosshair behind it. Now the
  path tracer looks through the lens at the zoomed world, and the crosshair and the lens's dark rim are drawn over the
  picture as they are without RTX. Thermal scopes show their thermal picture, and red dot and holographic sights from
  those add-ons show their reticle too. This was not a matter of the graphics card's memory.
  `rtx_patcher_mwbase_sights 0` in the console brings back MW Base's own drawing
  ([ADR 0439](docs/decisions/0439-mw-base-sights-under-rtx.md)).

### RTX Water is calm by default (2026-12-19)

- **Water is now calm and mirror flat unless you or the map ask for waves.** RTX Water's Waves setting (spawn menu >
  Utilities > RTX > RTX Water) stays on Auto, which used to mean ripples on most maps and on gm_construct; Auto now
  means calm water, unless a map's own RTX version asks for waves. Choose Ripples or Waves there to have them back;
  a choice you made before stays. Waves and splashes from players, NPCs, objects and bullets are unchanged
  ([ADR 0430](docs/decisions/0430-rtx-water-is-calm-by-default.md)).

### RTX Water: no more grey noise over the water (GitHub issue 46, 2026-12-19)

- **The map's own water no longer shows as grey, noisy, opaque water over RTX Water's.** RTX Water draws every water
  surface itself, and it kept the map's own water away only by asking RTX Remix to hide a marker texture. When that
  failed (a reset of RTX Remix's settings, RTX Remix refusing the request, or another copy of RTX Water's files
  loaded instead of the RTX package's), the map's water drew as grey noise with RTX Water's waves poking through.
  RTX Water now tells the game not to draw that water at all while it draws its own, so whatever happens in RTX
  Remix, it cannot come back.
- **RTX Water says when its files are not the RTX package's.** An older copy of RTX Water (another add-on, a manual
  install) makes RTX Remix miss the water. RTX Water checks its files at each map's start, names the other copies in
  the console and shows a warning in its settings panel (spawn menu > Utilities > RTX > RTX Water);
  `rtx_water_status` in the console reports what it found.
- **An RTX Remix setting RTX Water was refused is tried again** every five seconds instead of being given up
  ([ADR 0429](docs/decisions/0429-rtx-water-keeps-the-maps-water-faces-undrawn.md)).

### AMD Radeon cards: the path-traced picture instead of a flat grey screen (GitHub issue 45, 2026-12-19)

- **RTX on AMD Radeon cards shows the game again.** After a map loaded, the screen turned one flat grey, blue or brown
  colour that changed as you moved, while the RTX Remix menu's debug views drew the scene. The runtime's sharpening
  pass declared its input one way and its pipeline another; NVIDIA's driver accepts that, AMD's refuses the pass, and
  every effect after it then read an image nothing had drawn. The pass now declares what its pipeline does (runtime
  patch 0142), so it runs on Radeon cards as on NVIDIA's, with the same sharpening.
- **Until you have this update**, setting **Sharpness** to 0 in the RTX Remix menu (Alt+X) skips the pass and brings the
  picture back.
- Every runtime build now checks that each of its shaders binds what its pipeline declares, and stops when one does
  not, so this cannot ship again ([ADR 0428](docs/decisions/0428-shader-bindings-match-their-layout-on-amd.md)).

### Half-Life 2's own characters dance in the Advanced MMD Animation Player (2026-12-19)

- **Citizens, Alyx, Barney, Kleiner, Metrocops, Combine soldiers and the other stock Half-Life 2 characters now
  dance.** The animation player refused them ("has no Reference sequence", or "Referencef is required"): a model
  without a Reference sequence now builds from its ragdoll sequence, its bind pose, and arms that hang nearly straight
  down, as the citizens' do, are raised to the standard pose before the build. In a test all six danced side by side,
  in step with a ported MMD character.
- **A citizen's build no longer measures the wrong pose.** The hidden copy the build poses kept its bind pose when it
  was set up before its reference, so the arms were corrected by 12 degrees instead of about 42; it is now posed in its
  reference first ([ADR 0427](docs/decisions/0427-stock-half-life-2-models-dance.md)).

### RTX Water at a lower Texture Detail (2026-12-18)

- **RTX Water is clear at Texture Detail Medium or Low too.** At a Texture Detail below High, Garry's Mod loaded
  RTX Water's small marker textures at half their size, so RTX Remix no longer recognised them: the map's own water
  showed through as a grey, noisy, opaque surface (reported on gm_poolrooms), and water drawn without RTX Water's
  native module turned flat grey. The markers now keep their full size at every Texture Detail, and so do the
  Poolrooms remaster's own (its ceiling lights, caustics and void)
  ([ADR 0426](docs/decisions/0426-tag-textures-keep-their-hash-at-every-texture-detail.md)).
- **The game's own textures need High too**: map remasters' PBR materials, ToPBR and other RTX Remix replacements
  of them only match those textures at full size, which is why RTX starts now raise Texture detail to High for the
  session (below).

### Texture detail raised to High in RTX starts (2026-12-18)

- **New: an RTX start raises Garry's Mod's Texture detail to High for the session when it is set below High.** At
  Medium or Low the game loads its textures at a smaller size, so RTX materials and the PBR of maps no longer match
  them, and Garry's Mod's own Problems window says nothing about it. Now the first map of an RTX start already has
  full-size textures, your saved setting stays as it was (a start without RTX keeps it), and the RTX Remix tab of the
  Problems window says so in one line. Very High and High are left alone.
- **If you lower it again during an RTX session, that is your choice**: it is not raised again, it is kept for later
  RTX starts, and the main menu's warning sign counts a warning whose Problems window tab says what it costs and where
  to change it (Options > Video > Advanced... > Texture detail: High or Very High, then load the map again), in the
  game's own words in every language the companion has; Dismiss takes it off the count
  ([ADR 0425](docs/decisions/0425-texture-detail-raised-to-high-for-an-rtx-session.md)).

### ReShade in RTX sessions on the main branch (GitHub issue 42, 2026-12-18)

- **Fixed: ReShade did not work with RTX on Garry's Mod's main branch.** There ReShade's setup puts its settings beside `gmod_win64.exe`, where the RTX loader did not look, so RTX sessions started without ReShade. The first RTX start now copies those settings (effects, presets) into RTX sessions' own ReShade settings, and from the next start ReShade works with RTX as on the x86-64 beta: press Home. If you use ReShade, start the game twice after this update ([ADR 0424](docs/decisions/0424-reshade-beside-gmod-win64-exe-in-rtx-sessions.md)).

### RTX starts again on Windows 10 (2026-12-18)

- **Fixed: since the update of 2026-12-18 (00:16 UTC), RTX did not start on Windows 10.** The game opened without RTX (the main menu's RTX Remix diagnostics showed, Alt+X did nothing) whatever was reinstalled. The runtime update of that day brought NVIDIA's new RTX IO library, which needs functions only Windows 11 has, and Windows refuses to load the runtime without them. The runtime now ships RTX IO 7's library again, the one every earlier update had, and the package build refuses any native file that needs Windows 11 ([ADR 0423](docs/decisions/0423-the-runtime-ships-rtx-io-7-so-windows-10-can-load-it.md)).

### The PoC test install follows the public build every day (2026-12-17)

- **For developers, not in the RTX package: development tests run on the public build of the day.** The PoC, the
  test copy most checks use, was the x86-64 branch's build of 2026-11-12; it is now the public branch's build,
  refreshed every morning with steamcmd under the shared test lock like the dev branch's copy, and steamcmd is always
  told the branch ([ADR 0422](docs/decisions/0422-the-poc-follows-the-public-build-every-day.md)).

### The package inputs' indexes without local paths (2026-12-17)

- **For developers, not in the RTX package: the indexes of the package's inputs no longer name folders on a
  maintainer's machine.** Where `packages/<part>/files.json` says where a part came from, `tools/inputs.py import`
  wrote the drive path of the checkout it ran in; the 201 such places in 11 parts are now placeholders such as
  `<repo>`, `<modding>` and `<SteamLibrary>`, every import writes placeholders itself (with it
  `tools/ci/repo_builds.py refresh`, `runtime/build_runtime.ps1` and `tools/loader_update_release.py import`),
  `python tools\inputs.py origins --fix` rewrites an index an older import wrote, and `tools/check_repo.py` fails on
  an absolute local path there. A changed file imported with a relative `--file` path is no longer recorded as
  unchanged.

### The RTX Remix runtime with NVIDIA's December updates (2026-12-17)

- **The RTX Remix runtime now has NVIDIA's work of the past three weeks**: less video memory for ray tracing
  (replacement meshes share one acceleration structure, large static meshes get a compacted one, single-bone skinned
  models are baked), fewer crashes (two video-memory use-after-free bugs, a player model removed in the middle of a
  frame, crashes at map load, a grey screen after changing the resolution or DLSS quality with little video memory
  left), the renderer now closes properly when the game quits, less smearing on maps far from their origin, and fixes
  to parallax-mapped surfaces, PSR reflections, the radiance cache's shimmer on thin objects and frame generation
  artifacts. The sky is no longer darkened behind additive particles such as sparks and fire.
- **Replacement textures have a video memory budget that follows the graphics card's size** (NVIDIA's new default,
  `rtx.texturemanager.limitBudgetByGpuMemory`): 1 GiB on an 8 GB card, 4 GiB on 16 GB, 6 GiB on 24 GB, a quarter of
  larger cards. Big texture packs may stream at lower detail on small cards; the option turns it off.
- The Remix menu's (Alt+X) new texts are translated into the six languages.
- A dome light an add-on makes through the Remix API (`RemixLight.CreateDome`) is drawn by NVIDIA's new sky
  compositor: a dome with a texture still covers the whole sky, and it follows the sky brightness.
- Behind it ([ADR 0420](docs/decisions/0420-the-runtime-merges-upstream-main-of-2026-12-17.md)): runtime patch 0140
  merges NVIDIA's `dxvk-remix` `main` of 2026-12-17 (`58ac72412..17d630c1e`, 92 commits) onto patches 0001-0139 and
  patch 0141 translates the menus' 344 new texts. The fork's Remix API becomes 0.1000.4: upstream's new texture, light,
  config layer and option functions beside the fork's own, with texture paths and mesh hashes kept where upstream 0.7
  changed them, so the package's modules load unchanged. The runtime part carries the USD library 25.11 and RTX IO
  0.6.39557084 that the new runtime links. ([report](docs/handover/upstream-1217-report.md))

### Map lights on Garry's Mod's dev branch (2026-12-17)

- **On Garry's Mod's dev branch, a map's lights are path traced again.** For a while after a map starts, the dev
  branch's game answers some traces with nothing, where the RTX fixes' map lights checked their first light's place;
  the check stopped with "attempt to index local 'trace'" and the map kept none of its lights. The map lights now
  wait until the game answers traces, and a trace that answers nothing counts as one that hit nothing. The public
  branch, where traces always answered, behaves as before.

### Friends on different versions of the RTX package (2026-12-17)

- **A player whose RTX package is not the same version as the host's no longer loses the companion's translations,
  the Advanced MMD Animation Player, the material editor's languages or the bodygroup damage in that game.** Garry's
  Mod's server sends no client Lua file over 64 KB compressed. A friend with the same version runs their own copies of
  the package's files, but one whose package was updated before or after the host's got the four largest without
  their content: the motion player stopped with Lua errors and the RTX Remix tab and notices fell back to English
  (seen with two copies of the game, the host refusing client Lua as Garry's Mod does by default). Those files are now
  cut into smaller ones that a server sends (the translations one language a file), and a test keeps every client Lua
  file of the package under the limit.
  ([ADR 0418](docs/decisions/0418-client-lua-files-stay-under-garrys-mods-64-kb-limit.md))

### The dev branch's test copy refreshed every day (2026-12-17)

- **For developers, not in the RTX package: every upload is now checked on the dev branch's build of the day.** The
  test copy of Garry's Mod's dev branch, on which each package is started before it is uploaded (ADR 0399), is
  refreshed every morning with steamcmd under the shared test lock, and its record names the build each check ran on
  (`tools/steam/update_branch_copy.py`, [ADR 0417](docs/decisions/0417-the-dev-branchs-test-copy-refreshed-every-day.md)).

### Leaving a game, spawn lists, Lua and saves without stalls (2026-12-17)

- Leaving a game no longer freezes while a web request or a radio stream is still pending: under RTX a stalled
  `sound.PlayURL` stream held `disconnect` for 25 s and every hung `http.Fetch` for up to a second, because the game
  waited for each to end on its main thread. The engine guard now lets them end in the background after 50 ms
  ([ADR 0406](docs/decisions/0406-pending-web-requests-and-streams-no-longer-hold-the-main-thread.md)).
- Opening a spawn list or inventory with hundreds of icons no longer stalls a frame for 150-180 ms: the icons' model
  images load over the next frames, 16 a frame (`nativeloader_spawnicon_pacing`;
  [ADR 0403](docs/decisions/0403-spawn-icons-over-several-frames.md)).
- Lua-heavy games keep their compiled Lua: LuaJIT's trace limits are raised in RTX starts (`maxtrace` 8000, `maxmcode`
  16 MiB), so a game whose hot Lua passes LuaJIT's own limits no longer flushes and recompiles it over and over
  (`nativeloader_luajit_limits`; [ADR 0404](docs/decisions/0404-luajits-trace-limits-raised.md)).
- Add-ons that save data with `sql.Query` no longer stall the game: GMod's `cl.db` and `sv.db` use SQLite's WAL mode
  in RTX starts, and a write costs 0.009 ms instead of 0.31-0.38 ms. The databases keep the mode, with a `-wal` and a
  `-shm` file beside each (`nativeloader_sqlite_wal`; [ADR 0405](docs/decisions/0405-gmods-databases-in-wal-mode.md)).

### Friends without RTX join your game without an error notice (2026-12-17)

- **A player without RTX who joins a game you host with RTX no longer sees "The addon "nativeloader" is creating
  errors".** The RTX package's window for RTX left in a game without its loader read its translations as soon as a
  map loaded, also for a player who had joined someone else's game; the host sends that file (over a megabyte) without
  its content, so the read failed and Garry's Mod showed that player the error notice. The window now reads its
  translations only when it is about to show, which never happens for a player who joined. The Model Hotloader's
  notice that such a player saw as an untranslated line (`mmdhl.install.notice_binary`) with packages from before
  2026-12-13 no longer appears either: the whole package stands down on a client without RTX since then
  ([ADR 0395](docs/decisions/0395-without-rtx-the-whole-package-stands-down.md)), checked again with a second copy of
  the game joining one that hosts with RTX. ([report](docs/handover/join-without-rtx-report.md))

### Dynamic Ragdoll Collision Joint: stacked ragdolls come to rest (2026-12-17)

- **Two ragdolls lying on each other no longer twitch every few seconds.** With the Dynamic Ragdoll Collision Joint and
  "Freeze ragdolls that have stopped" on, two stacked ragdolls jolted every 2-3 seconds and never came to rest: when one
  of them had stopped it was frozen while the other was still awake against it, and the game undid that at once with a
  jolt to both, which started the next round. Ragdolls that touch are now frozen together, once all of them have
  stopped; until then each keeps its joints on. A ragdoll on its own rests as before
  ([ADR 0416](docs/decisions/0416-ragdolls-that-touch-are-put-to-sleep-together.md)).

### A GMod MCP server for agents (2026-12-16)

- **For developers, not in the RTX package: agents such as Claude Code can now drive Garry's Mod test copies through
  a Model Context Protocol server** (`tools/gmod_mcp`, registered in the repository's `.mcp.json`). They start a copy
  on a desktop that is never shown, see the path-traced frame, play as the player, spawn NPCs that react to the player
  through rules the game runs, change settings with restore, debug with RTXDebug, run Lua in the server, client and
  menu realms, and write Lua and binary add-ons while the game runs. Single-player and multiplayer, each change with
  the player's own rights: a command that needs `sv_cheats 1` the player cannot set is reported; other players' words
  are never read. The user's own game is refused.
  ([ADR 0402](docs/decisions/0402-a-gmod-mcp-server-for-agents.md))

### Maps full of props run much faster under RTX (2026-12-16)

- **Maps with thousands of props run two to three times faster under RTX.** On the prop-dense gm_frutiger_aero (3,738
  static props) at 3840x2160 the frame went from about 110 ms to about 36-42 ms when the map is started from the main
  menu, and from about 200 ms to about 72 ms when it is started from the console, measured in one session at the same
  views. The RTX renderer hashed the shape of every prop again each frame although nothing had changed; it now keeps
  those results while a prop's geometry stays the same (`rtx.reuseGeometryHashes`). And a map started from the console
  (or the command line) skinned every static prop on the processor each frame; props of one bone are now drawn as a
  start from the main menu draws them (`r_hwskin_rigid`). The picture is the same. On an ordinary map (gm_construct, set
  by the graphics card at 4K) the frame stays within about a millisecond.
  ([ADR 0401](docs/decisions/0401-props-cost-less-cpu-under-rtx.md))

### Big rigid models show under RTX (2026-12-16)

- **Rigid models with a very large part now show under RTX.** A model part (one material's geometry) of 32,768
  vertices or more on a model of one bone, such as most static props, was never drawn in RTX starts: on
  gm_frutiger_aero the globe, both escalators and the sculpture's arms were missing, as the same models spawned by an
  add-on. Garry's Mod refuses such a part on the software path the RTX package uses, and the RTX fixes' hardware draw
  for big parts asked for a proof about bone slots that a one-bone model never has. A one-bone model has no bone
  slots to prove, and its big parts are now drawn on the hardware path. Animated models with big parts (the same
  map's fish schools) were drawn already and stay so.
  ([ADR 0400](docs/decisions/0400-rigid-model-groups-of-32768-vertices-or-more-drawn-on-the-hardware-path.md))

### Every update checked on Garry's Mod's dev branch and scanned whole (2026-12-14)

- **Each update of the RTX package is now started on Garry's Mod's dev branch before it goes out**, besides the
  x86-64 and default branches, so a game update coming to the default branch is caught early; a break there is
  reported before the upload.
- **Windows Defender now checks the whole package**: the Workshop archive and every file unpacked from it, as the
  loader writes them into your game. Loader releases have their zip and its unzipped files checked too.
  ([ADR 0399](docs/decisions/0399-releases-checked-on-the-dev-branch-and-scanned-whole.md))

### The eye-white settings have a page of their own (2026-12-14)

- **Eye whites now have their own page in the RTX Remix tab: Rendering > Eye whites.** It holds Steady eye whites for
  imported characters, Eye-white brightness and Choose eye-white materials, which were in Rendering > Model outlines.
  Model outlines keeps Hide outline meshes, Imported game PBR, Hide painted shadows and Solid hair. Your settings and
  the eye-white materials you chose stay as they were; the guide shows the new page.

### Loader 1.1.0: faster account switches, ready for the RTX package's coming format, installed for you (2026-12-13)

- **The RTX package now carries loader 1.1.0 and installs it for you.** If you run loader 1.0.4 or 1.0.5, a box in the
  main menu says so with what is new; 1.1.0 is installed when you close Garry's Mod and runs at the next start (two
  failed starts bring your loader back). **Don't install** keeps your loader; untick **Install loader updates
  automatically** to decide each update yourself. Loader 0.16.0, and a 1.0.4 whose `wsock32.dll` Windows Defender
  removed, still need both files copied by hand from the release page.
- **What 1.1.0 changes.** Switching Steam accounts with RTX enhancements of both installed takes seconds instead of up
  to an hour; installed files whose time changed are read once instead of at every start; the loader reads the RTX
  package's coming format, which Garry's Mod mounts by itself, and the switch to it will not unpack anything again;
  a content pack's manifest may be up to 4 MiB (about 12,000 loose files); Garry's Mod runs under Proton on Linux with
  an NVIDIA GPU (launch options `WINEDLLOVERRIDES="winmm,wsock32=n,b" %command%`); the main menu's diagnostics say
  "main" for the default branch. ([release notes](docs/releases/v1.1.0.md))
- **A loader you installed by hand is recognised by the update.** The update information that comes with 1.1.0 lists
  1.0.4 and 1.0.5 as known releases, so a loader without the install record the updater writes is still offered it
  ([ADR 0398](docs/decisions/0398-the-loader-update-record-keeps-every-release-known.md)).
- **Checked with Windows Defender before it was announced:** the release's six files, each marked as a browser
  download from its own address and scanned after ten minutes, were clean, and the loader started from them on
  Garry's Mod's public branch (build 27128702) and on the x86-64 branch with RTX on, without a detection.

### RTX Water moves and clears like water (2026-12-13)

- **Ripples and waves on RTX Water now move at the speed real water waves of their size move.** Their patterns
  drifted at about 0.2 m/s, slower than any wave on water can travel, which made the water look thick, like oil:
  Ripples now move 1.5 times and Waves 2.3 times faster. **Wave speed** in RTX Water's settings still slows or speeds
  them up.
- **Clear spring water is now as clear as pure water, not clearer:** it tints the floor below it blue-green with
  depth, as a real spring or a clean pool does, instead of looking like glass.

### Starting without RTX leaves the whole RTX package out (2026-12-13)

- **`-nonativeloader` in the launch options now gives you a plain session, without deleting or moving anything.**
  The loader does nothing in such a start, and the RTX package's add-ons now stand down by themselves: no RTX Remix
  tab or menus, none of the bundled add-ons' tools, entities, weapons, settings changes or modules (the Model
  Hotloader, the material editor and its saved materials, the glass, portals, the toolgun screen, the motion importer
  and the others), and Sandbox's own lamp and light. Take the option out to have RTX again. The same holds for
  `NATIVE_LOADER_DISABLE=1`, the file `native-loader\disable` and `"enabled": false` in `config.json`.
- A few textures the RTX fixes carry over the game's own stay mounted in such a start (the painted skybox, water seen
  from below, some detail and light textures); `"remix": { "enabled": false }` leaves the package out completely.
- RTX map packs do the same once each is updated for it: the map skill's add-on now returns at once without RTX
  (Thermae RTX had turned `r_3dsky` off).

### RTX Water on maps that are mostly water (gm_thermae, 2026-12-13)

- **RTX Water simulates its waves on maps whose water covers the whole map.** On gm_thermae (379,624 tiles of sea)
  it gave up its simulation for simple ring ripples; its native core now takes a whole sea, so the waves from you,
  bodies and bullets are the same as on any other map, at the Simulation quality you chose.
- Such a map also starts faster and costs far less memory: RTX Water's start on gm_thermae went from 1.2 s to 0.3 s,
  its Lua memory from 360-525 MB to about 90 MB. Open water is drawn with one flat piece per 1,024 units.
- The console line at a map's start now says what draws the water (the native core and its tile count, or why not).

### Loader updates install by themselves (2026-12-12)

- **A newer loader that comes with the RTX package now installs by itself.** You no longer need to click Install: when
  the RTX package brings a newer loader than the one you run, it is installed when you close Garry's Mod, and the next
  start runs it (two failed starts bring your previous loader back, as before). A box in the main menu says which
  version it is and what is new, in a few short lines in your language. **Don't install** keeps your loader and skips
  that version; untick **Install loader updates automatically** in the same box to decide each update yourself (the box
  then offers Install, Not now and Skip this version). Nothing changes for your loader today. A loader the RTX package
  cannot update (0.16.0, or 1.0.4 with its `wsock32.dll` removed by Windows Defender) keeps the download reminder.
  ([ADR 0394](docs/decisions/0394-loader-updates-install-by-default.md))

### A guard against a second weapon floating in first person (GitHub issues 39 and 40, 2026-12-12)

- **Remix now always counts your weapon's and body's shadow copies as part of you.** Two players saw the weapon they
  hold a second time, floating in front of them in first person. That model is the copy on your hand that gives your
  weapon its shadow and reflection. Remix hides such a copy only while it measures it within 34 units of your body
  copy, and the package's Remix settings now make that any distance. We could not reproduce the report on our
  machines, so this is a guard: if you still see a second weapon, tell us in GitHub issue 40, and whether unticking
  **Pseudoweapon Enabled** (the spawn menu's RTX Remix tab > Rendering > Base Options) makes it go away.
- A texture you tag as Player Model yourself in the Remix menu (Alt+X) is now hidden from your camera wherever it is
  drawn, also far from you.

### RTX fixes: their own map interface, with or without NikNaks (2026-12-11)

- **Every RTX map feature works whether or not you subscribe to NikNaks.** The RTX fixes read the map through an
  interface of their own: with NikNaks loaded (your subscription, or a server that sends it) it asks NikNaks, and
  without it the fixes' own reader. Map lights, the world mesh, displacements, static props, the 3D sky box, material
  categories, ToPBR's material lists and the spawn markers come out the same either way, and nothing in the package
  stands in for NikNaks any more.
- **Nothing is culled while you are outside the map** (noclip through a wall): the static props and world mesh of the
  RTX fixes no longer cull with the last place inside the map, or with nothing at all.
- `rtx_map_source reader` makes the fixes use their own reader even with NikNaks loaded (for tests) and replaces
  `rtx_niknaks_fallback`; `rtx_look_hash` on a displacement finds it with or without NikNaks.

### RTX fixes: NikNaks from its own Workshop item, no longer inside the package (2026-12-11)

- **The RTX package no longer carries NikNaks**, Nak2's map library that the RTX fixes use: its licence does not allow
  it to be re-uploaded to the Steam Workshop. The RTX item lists NikNaks under Required Items, so Steam offers it when
  you subscribe, and the main menu's note asks if your account does not subscribe to it. The copy earlier updates put
  in `garrysmod/addons/niknaks` is removed at the next start; a copy you put there yourself stays.
- **Without NikNaks the RTX fixes keep working**, on their own map reader, as on a server without NikNaks.
- **A NikNaks loaded after the RTX fixes' own reader takes over** instead of stopping with a Lua error.

### RTX fixes: maps read without NikNaks, and a note about NikNaks in the main menu (2026-12-11)

- **The RTX fixes keep working where NikNaks is not loaded.** The fixes read each map with NikNaks, Nak2's map
  library, which the RTX package carries. When NikNaks did not load (it was not installed, a server's Lua did not
  carry it, or a test install had no Workshop), the fixes' Lua stopped at its first line about NikNaks, and none of the
  fixes' client features ran: no light updater, no material pipeline, no map lights, no categorisation. The fixes'
  binary module now has a map reader of its own, written from Valve's map format, and the fixes use it in NikNaks'
  place for everything they ask of the map. NikNaks itself is still used whenever it loads. `rtx_niknaks_fallback 1`
  uses the fixes' own reader even with NikNaks installed, for tests, from the next map.
- **New: a note in the main menu asks you to subscribe to NikNaks.** When your Steam account does not subscribe to
  NikNaks (Workshop item 2861839844), a small note at the top right of the main menu says that RTX Remix reads map data
  with it, with **Open NikNaks**, **Hide** and **Don't show again**. It never appears over a game, a load or the PBR
  note, hides itself after ten seconds, and is in all six languages.

### QoL round of 2026-12-10: the Model Hotloader's library, Edit Bones, ARC9, the MMD flashlight, the sky, the main menu

- **The Model Hotloader shows a character's height in metres too.** Below the Model size slider the line now reads,
  for example, "103% of original size · height ≈ 64 units (1.58 m)", with the importer's own scale (0.08 m per MMD
  unit). Static props keep their size in units: their files come in different units.
- **The Model Hotloader's library remembers where you were in each tab.** Switching between Character Models, Static
  Props, In this map and Physics & Performance and back no longer resets the chosen model, the folder, the search or
  the scroll: each tab gets them back, with the model's preview, for as long as the game runs
  ([ADR 0380](docs/decisions/0380-the-hotloader-library-keeps-each-tabs-place-a-users-folder-and-heights-in-metres.md)).
- **Your own folders are under one Users folder in the library**, like the Workshop's packages under Workshop. Users
  holds Unfiled and every folder you made; clicking it lists all your own models. New folder there, or while Users,
  Workshop or Deleted is chosen, makes a folder at the top level of your own.
- **The Advanced MMD Animation Player's light is also in the spawn menu's RTX Remix tab**, under Lights > MMD
  flashlight. It is the same page as the player's RTX Lighting tab, with the same settings: a change on one shows on
  the other ([ADR 0381](docs/decisions/0381-the-mmd-flashlight-in-the-rtx-remix-tab.md)).
- **A day can now last up to 24 hours.** RTX Remix > Sky and weather > Day length goes up to 1440 minutes (it stopped
  at 240), for a sky that follows real time.
- **The main menu's note on PBR resources is back, for everyone once.** It now says that more RTX Remix PBR resources
  are in SheepyLord's collection on the Steam Workshop and opens it; players who had chosen Don't show again on the
  first note see this one once. Hide and Don't show again work as before
  ([ADR 0382](docs/decisions/0382-the-pbr-note-again-more-rtx-remix-resources.md)).
- **Edit Bones says why it could not start.** "Failed to initialize bone manipulation widget." means the game has run
  out of room for networked entities: Garry's Mod allows about 8,180, and Edit Bones needs one for each bone of the
  model. A second chat line now says how many are in use, how many Edit Bones needs and which kinds of entity hold the
  most, so you know what to remove (or which add-on leaves entities behind)
  ([ADR 0383](docs/decisions/0383-edit-bones-says-why-it-could-not-start.md)).
- **ARC9's customization menu shows its attachment icons again under RTX.** Every icon was a white or a black square:
  the load speed-up that decodes an icon only when it is first drawn put the icon into a stand-in material, which
  under RTX kept drawing white. Once decoded, the icon itself is drawn now; loads stay as fast
  ([ADR 0384](docs/decisions/0384-arc9-icons-drawn-with-gmods-own-material.md)).
- **Your weapon stays path traced when an add-on reads the screen before it is drawn.** An ARC9 gun could show its
  suppressor and rail clamps laid over the gun in the wrong place, and a magnified scope such as the AUG's a black
  lens, whenever some add-on read the screen or drew 2D before or while the gun was drawn: the RTX renderer stops
  path tracing at the first such call and draws everything after it unlit on top. Such reads are now made after your
  weapon and hands are drawn, and 2D drawn into the screen in the middle of them is left out, so gun, attachments and
  scope stay path traced. The console names the add-on once; `nativeloader_guard_view_models 0` turns this off
  ([ADR 0385](docs/decisions/0385-path-tracing-through-the-view-models.md)).
### ARC9 gun screens while aiming (2026-12-10)

- **An ARC9 gun screen charm shows once while you aim under RTX.** The Basic Clock and the Kill Counter are drawn
  again flat over the picture, so their text stays sharp and bright, also at night. While aiming that copy landed
  beside the gun's own screen, larger and lower down, and the clock showed twice: ARC9 draws the gun with a field of
  view of its own, which does not zoom with the sight, and the copy used the game's view model field of view, which
  does. The copy now uses ARC9's and lies on the gun's screen at the hip and while aiming. The toolgun's screen is
  unchanged. (ADR 0386)
### ARC9: camos and aimed red dots under RTX (2026-12-10)

- **An aimed red dot or holographic sight with an ARC9 camo is no longer black or white.** With a camo on the gun,
  such as ARC9's flat Desert Tan, aiming through Gunsmith Reloaded's Barska red dot or EOTech turned the sight's body
  pitch black under RTX, and the Kobra's flat white; at the hip, and with the camo off, it looked right. ARC9 puts a
  camo on as a detail texture at every draw. The path-traced picture never showed it, but with it ARC9's second draw
  of an aimed sight's body, the one that places the reticle, came out black or white. In RTX sessions ARC9's camos now
  leave that texture off, so the aimed sight is shaded, with its markings and reticle; guns and parts look as before
  (the camo still does not show under RTX). `rtx_patcher_arc9_camos 0` turns this off. Without RTX nothing changes.
### Model Hotloader: the Workshop folder at a map's start (2026-12-08)

- **The Workshop folder in the Model Hotloader's library is there without pressing Refresh.** Opened soon after a map
  started, the library sometimes showed your Workshop models without their Workshop folder and badges until you
  pressed Refresh, for up to a minute or more on a large library: the library listed them again only once its check of
  every Workshop model's files had finished. It now lists them under their packages as soon as it knows the packages,
  about a second after the map starts, while the check goes on.
### Skills: the pack check refuses a Remix layer that USD cannot read (2026-12-08)

- **For pack makers: `check_pack.py` of the `workshop-content-pack` skill now reads every Remix mod layer as USD
  does.** A content pack's packer had cut each material block at the previous `over`, so 116 of its 120 layers had
  braces that do not balance: USD refuses such a layer and Remix skips every material in it, yet the check reported
  0 errors. Now a layer USD cannot parse, and a material outside `/RootNode/Looks` (where Remix never sees it), is an
  error with its line. Where the RTX Remix Toolkit is installed, its USD also opens every layer and its own words are
  shown; `--no-usd` skips that. On 719 layers of 133 existing mods the new reader and USD agreed on every one.

### Model Hotloader: bone scale and posing a character's own bones (GitHub issue 29, 2026-12-07)

- **Scaling a bone of an imported character now shows on the character.** Edit Bones' scale handles and Ragdoll
  Mover's scale mode changed nothing on a Model Hotloader character. Now a scaled bone scales its part of the
  character and every bone below it, as turning and moving a bone already did: a doubled head brings its eyes, hair
  and accessories with it, a longer upper arm carries the forearm and hand out with it. The bone tools' handles stay
  at the bones' unscaled places. The hair and clothing physics keep their real size, so long hair under a doubled head
  hangs twice as long. Mirroring (a negative scale) is not shown.
- **A bone scaled to 0 hides that part instead of freezing characters.** Before, it stopped the other imported
  characters drawn after that one from moving while the scale stayed 0.
- **New: Pose bones… in a character's context menu, beside Edit Bones.** Edit Bones and Ragdoll Mover reach the 58
  bones Source drives. This window poses the character's other bones: hair, skirt, accessories. Turn, move and scale
  each one, or reset one bone, a bone with the bones below it, or all of them. The bones below a posed bone follow
  it: posing a hair or clothing bone holds it, the bones above it and the bones below it against the physics. Reset
  gives them back to the physics. Poses are saved with the game and in dupes, and every player sees them. Other add-ons can set the same
  poses through the Hotloader's Lua functions (the part's README lists them).
### GitHub issues 26, 27, 29, 31 and 32: water quality, bone tools, model names, debug screenshots (2026-12-07)

- **RTX Water has a higher simulation quality, Ultra, and High is now the default** (issue 32). In the spawn menu's
  Utilities > RTX > RTX Water, **Simulation quality** (it was Wave detail) offers Ultra: the waves near you are drawn
  twice as finely, between the points the water is simulated at, the water is simulated 120 times a second and drawn
  anew every frame, and detailed waves reach farther out. Ultra uses more processor time while there are waves; High
  stays the default. Players who never changed it get High and 60 wave updates a second (it was Medium and 30), and
  60 a second now really is 60 at high frame rates ([ADR 0374](docs/decisions/0374-rtx-water-high-by-default-and-an-ultra-quality.md)).
- **Edit Bones works under RTX again** (issues 27 and 29). Its arrows were invisible and its overlay was drawn into the
  path-traced scene. GMod's widgets, those of Edit Bones and of other tools built on them, are now drawn over the
  finished picture, as without RTX.
- **Ragdoll Mover's rotation discs show under RTX** (issue 27). They need a shader RTX cannot run, so they were
  invisible though still there to click. In RTX sessions Ragdoll Mover now draws them its own simpler way (its "old
  disc" setting), and the setting is put back when you leave ([ADR 0375](docs/decisions/0375-tool-overlays-drawn-over-the-path-traced-picture.md)).
- **Ragdoll Mover and Edit Bones on Model Hotloader characters** (issue 29): selecting a character and turning its
  bones, fingers included, moves the character. **Still missing:** a bone's size (scale) does not change the
  character, and its own hair, skirt and accessory bones are not offered to bone tools.
- **Model names in other languages keep their original beside the translation** (issue 26). Machine translation
  turned some character names into ordinary words ("Rock", "I know", "Secret"). The library now shows
  "translation (original name)" for every translated name: in the list, the header, the editors, the NPC list and the
  tool lists ([ADR 0373](docs/decisions/0373-a-translated-model-name-keeps-its-original-beside-it.md)).
- **Hide windows in the MMD animation player's debug mode hides everything** (issue 31): the tags above the dancers,
  their outlines and the build bar go with the windows and come back with them, for clean screenshots
  ([ADR 0372](docs/decisions/0372-hidden-debug-windows-hide-the-actors-tags.md)).

### Skills: rpai finds the game on Garry's Mod's main branches (2026-12-07)

- **The `mmd-remix-pbr` skill's `rpai` talks to a game started on the default, prerelease or dev branch.** Its game
  bridge looked only for a `gmod.exe` window, so on a game that runs as `gmod_win64.exe` at the install root it
  reported "Garry's Mod is not running" and could read no live texture hashes. It now takes `gmod_win64.exe` too.

### Dynamic Ragdoll Collision Joint: no thigh left folded up on a ragdoll's back (2026-12-06)

- **A ragdoll on its back no longer rests with a thigh folded up towards its chest.** With the Dynamic Ragdoll
  Collision Joint on, a thigh that went past vertical with the knee bent stayed there, held up by its own weight against
  the hip's end of range, a pose a relaxed body cannot keep. Now the hip pushes back once the thigh swings more than 85
  degrees from hanging, forwards, outwards or both, so the leg comes down. Pushed, or under a body lying face down, the
  hip still folds as far as before ([ADR 0369](docs/decisions/0369-a-hip-folded-past-its-swing-end-is-pushed-back.md)).
- **Still possible:** a bent leg can stand with its knee up near vertical when its foot rests on the ground. A seated
  ragdoll leans back a little more against a backrest.

### RTX on other players' servers (2026-12-06)

- **No more anti-cheat alerts for the RTX reload commands.** Nova Defender 1.12.0 reported `poolrtx_reload` and
  `cfrtx_reload` as cheat commands (its `x_reload` signature) without either ever running, and some servers banned
  players for it. Both commands are gone: **Reload Poolrooms RTX** is in the spawn menu's RTX Remix menu on that map,
  and the gm_construct RTX item gets **Reload gm_construct RTX** with its next update. No command the package ships
  matches Nova 1.12.0's signatures, and a test keeps it that way
  ([ADR 0343](docs/decisions/0343-the-rtx-package-is-server-invisible.md),
  [ADR 0361](docs/decisions/0361-reload-map-remasters-from-the-menu-bar.md)).
- **What a server you join sees of RTX.** Its client Lua now gets a filtered view of the RTX package: the package's
  commands, settings, hooks, files, modules and globals are not listed there, and the DirectX level answers 90 while
  shader checks see what RTX can draw, so the server's menus choose effects RTX can show
  ([ADR 0367](docs/decisions/0367-server-lua-sees-the-shader-support-rtx-has.md)). The package sends no network
  message and registers no receiver there, and RTXDebug's transport stays off. You keep the RTX sky, the map lights,
  the enhancement packages and the RTX Remix tab, and the server's add-ons work as they do without RTX: ULX's and
  DLib's hook libraries, a gamemode's player names and admin checks, colours, weapon bases that read metatables
  through the registry (CW 2.0), and the RTX render fixes in front of their drawing
  ([ADR 0364](docs/decisions/0364-the-server-view-is-a-live-window-on-the-game.md)). The RTX package's menu buttons
  and binds work there too. Single-player and a server you host are unchanged. Two things stay visible by choice:
  three of the render guard's sky callbacks, to a server that inspects the gamemode, and the RTX Remix tab itself. The
  filter works on the two game builds it was tested on (the public branch and the x86-64 beta of early December 2026);
  on another build it stays off and everything works as before. It is no promise of invisibility to every probe
  ([ADR 0356](docs/decisions/0356-filtered-server-lua-view-with-gamemode-exception.md),
  [ADR 0346](docs/decisions/0346-verified-client-lua-keeps-its-own-global-table.md) to
  [ADR 0349](docs/decisions/0349-optional-rtx-debug-transport-stays-off-other-servers.md),
  [ADR 0357](docs/decisions/0357-remote-spawn-menu-survives-late-addon-resets.md)).
- **Reviewed before the upload.** In that view a server's add-ons read files from every search path (mounted
  games, Workshop add-ons, downloads, the map) and `RunString` reports a failing chunk and carries on, both as
  without RTX ([ADR 0370](docs/decisions/0370-the-server-view-answers-files-and-runstring-as-the-game-does.md)).
- **You stay on the server.** A server add-on's Lua error is reported as without RTX, in your console with its stack
  and to the server, and the game goes on
  ([ADR 0366](docs/decisions/0366-server-script-errors-go-through-gmods-own-protected-call.md)). Where the filter
  cannot follow a server's start (a server on another game version, another Lua packer, a core library of its own), it
  stands aside for that server instead of disconnecting you
  ([ADR 0363](docs/decisions/0363-the-server-view-stands-aside-instead-of-disconnecting.md)). The reviewed GluaPack
  start of the `scp_plus+` servers runs with the filter
  ([ADR 0358](docs/decisions/0358-reviewed-packed-lua-startup.md),
  [ADR 0359](docs/decisions/0359-keep-reviewed-hook-priorities-and-bound-model-textures.md)).
- **A server's own keys come first.** On a server that blocks client Lua, a key its mode or interface uses (P for
  voice, F3 for a menu: a key its Lua names) no longer also runs your own bind of an add-on command on that key, so
  you no longer send the server commands it does not have (`Unknown command: ...`). GMod's controls (moving, voice,
  chat, weapon slots, the F1 to F4 and spawn menus and the like), settings, aliases of those and the server's own
  commands still run; binds on every other key and your saved binds stay as they are
  ([ADR 0368](docs/decisions/0368-keys-a-servers-lua-uses-go-to-the-server.md)).
- **Faster joins of servers that block client Lua.** The Model Hotloader and the Character Motion Importer no
  longer load there, nor the Motion importer tab: they need their server side, and a server that runs them
  sends its own ([ADR 0365](docs/decisions/0365-no-model-hotloader-on-servers-that-block-client-lua.md)).
- **Hotloader, material editor and portal settings stay on your computer.** Nine preferences are no longer sent to
  every server you join. Character and separated-prop choices travel with the action that uses them, and the
  material editor's RTX mode with its existing hello. Single-player and a server you host use your saved choices as
  before; a server that runs the Model Hotloader is told the Static Prop tool's choices and your NPC health, and
  no other server is ([ADR 0345](docs/decisions/0345-enhancement-settings-travel-with-actions.md),
  [ADR 0371](docs/decisions/0371-a-hotloader-server-is-told-the-choices-it-reads-without-a-request.md)).
- **The debug commands follow the host.** `nativeloader_debug_report` and `nativeloader_debug_run` exist only in
  single-player and on a listen server you host, also after a late start or a map change there, and write nothing
  under `data/` anywhere else. Resetting the classic RTX settings on another server changes only your own
  ([ADR 0344](docs/decisions/0344-debug-commands-follow-the-host-and-server-resets-stay-local.md),
  [ADR 0360](docs/decisions/0360-rtx-debug-probes-are-single-player-only.md)).
- **Fixed:** the console no longer fills with physgun colour timeout lines on maps where one physgun material never
  loads; the physgun colour works in gamemodes without `cl_weaponcolor`; the RTX material fixer no longer stops at a
  model file with incomplete material tables.
- **For server owners:** nothing to install. The Nova 1.12.0 server patch from the investigation is no longer
  needed. [Plan](docs/handover/server-invisible-plan.md), [report](docs/handover/server-invisible-report.md),
  [merge review](docs/handover/server-view-merge-report.md).

### Irises on Garry's Mod's default branch (2026-12-06)

- **Characters' eyes show their irises again on the default, prerelease and dev branches.** Under RTX, Source eyes
  (HL2's characters, any model with `$iris`) were drawn as white eyeballs there: the eye shaders looked for the RTX
  fixes' module under the x86-64 branch's name, and on the other branches it has another name. The engine guard now
  points that one lookup at the right module; the x86-64 branch is unchanged (GitHub issue 1,
  [ADR 0341](docs/decisions/0341-the-eye-shaders-find-the-rtx-fixes-on-every-engine-line.md)).

### Map packs with thousands of textures in one item (2026-12-05)

- **A large map pack loads from one Workshop item.** A pack's textures may now travel in a few `.usdz` archives
  inside its Remix mod folder, and the RTX runtime reads each texture from its archive as it reads a loose file. A
  content pack lists every file it installs, and the loader reads at most 1 MiB of that list (about 6,600 to 8,000
  files); a map pack with about 12,000 textures now fits in one item, with every released loader
  ([ADR 0340](docs/decisions/0340-textures-in-usdz-archives.md), runtime patch 0138).
- **For pack makers:** the content-pack skill's `texture_archives.py` packs a mod folder's DDS files into archives of
  at most 1 GiB, and `check_pack.py` counts an archived texture as present.

### GMall 2's load crash (2026-12-04)

- **Garry's Mall 2 opens with wOS DynaBase installed.** DynaBase reloads every model while your game loads, after
  mounting its animations. In a game you host (single player, or a listen server you host) that reload freed the
  collision data of the ragdolls the mall places (Lamarr's first), and the game closed at its first physics step.
  In RTX starts the package now leaves out a model reload (`r_flushlod`) an add-on asks for once the map's objects
  exist, and the console says which add-on asked ("[nativeloader] RTX guard: r_flushlod: ..."). DynaBase's own
  reload at the map's start still runs, so its animations work; a reload you type in the console is not affected
  ([ADR 0338](docs/decisions/0338-no-model-reload-from-lua-while-a-hosted-map-runs.md)).
- **A collision shape destroyed under a live object no longer ends the game in imported characters' hair and
  clothing physics.** The Model Hotloader reads the collision shape of every object near a character; one freed
  while its object lived on ended the game there (a "pure virtual" crash). Such a shape is now left out of the
  character's collisions, and the console names its entity once a map ("[Model Hotloader scene] left out a collision
  shape ..."). Every other collision shape is kept
  ([ADR 0337](docs/decisions/0337-skip-vphysics-pure-virtual-collisions-in-scene-capture.md)).

### Map remasters' Lua on servers, and debugging any client (2026-12-03)

- **Map remasters and other RTX packages now work on multiplayer servers.** On a server that blocks client Lua
  (`sv_allowcslua 0`, most community servers), only the RTX package's own Lua ran, so a remaster such as gm_construct
  RTX lost its lights, its settings and its sky handling there and the map looked different from single player: on
  gm_construct no sunlight reached the ground. The RTX client module now also runs the Lua of every RTX package the
  loader installed from a Workshop item you subscribe to, each file checked against what the loader installed, so
  gm_construct RTX on a server has its own sky, sun and lights again. Packages from local or development folders and
  ordinary add-ons in `garrysmod/addons` still never run this way
  ([ADR 0336](docs/decisions/0336-rtx-packages-lua-and-debugging-in-multiplayer.md)).
- **Two console commands for reporting and debugging problems, also on servers.** `nativeloader_debug_report` writes
  read-only reports (the session, the sky, the map lights, Remix settings) to `garrysmod/data/nativeloader_debug/
  reports/`, ready to attach to a bug report; it names no other player. `nativeloader_debug_run <name>` runs a probe
  you or an AI agent wrote to `garrysmod/data/nativeloader_debug/probes/<name>.txt` and writes what it prints to
  `.../out/<name>.txt`. A probe runs only when you give the command, only from that folder, and only if it was written
  while the game runs: one left over from an earlier start is refused.

### The weather and the sun at night (2026-12-03)

- **No more sunlight at night on gm_construct and other maps.** With the RTX sky, a map could stay lit at night as if
  by its own afternoon sun (GitHub issue 22). The RTX fixes' map lights add the map's sun as a light that knows no time
  of day; the RTX sky, which has its own sun and moon, now keeps that light off while it shows, so by day the map is
  no longer lit by two suns either. The map's own sky still gets its sun. On gm_construct RTX and gm_flatgrass RTX the
  night lights come on and the evening haze sun sets with the Enhanced sky's clock again
  ([ADR 0334](docs/decisions/0334-the-rtx-sky-keeps-the-maps-sun-dark-at-night.md)).
- **The Weather setting works again after you edit the Enhanced sky.** Once you had changed anything in the Enhanced
  sky editor, choosing a weather on the Sky and weather page changed only the rain and snow. The editor's Start from
  box is now **Preset weather**, the same setting as Weather: choosing a weather on either page shows it in the sky,
  puts its settings in the editor and turns My own look off. A weather chosen in the editor shows in two seconds
  ([ADR 0333](docs/decisions/0333-the-weather-setting-and-the-editors-preset-weather-are-one-choice.md)).

### GMod's warnings under RTX and the minimum specification (2026-12-03)

- **The main menu's warning sign no longer counts GMod's eight warnings about RTX.** With RTX on, GMod's Problems
  window listed eight hardware and configuration warnings at every start: Pixel Shaders 1.4 and 2.0, Vertex Shaders
  2.0, HDR, the DirectX level 80, specular reflections off, bump mapping off and multicore rendering. RTX Remix causes
  all eight on purpose, and the Quick fix of two of them would undo RTX settings, so they are left out of the window
  and the count. Other problems still show as before.
- **GMod's Problems window has a new RTX Remix tab.** It says why those warnings are left out and lists the ones left
  out in this start. It also compares your computer with RTX Remix's minimum specification: Windows 11 (64-bit); an
  Intel Core i5-10600K or AMD Ryzen 5 5600X; 16 GB of RAM; an NVIDIA GeForce RTX 3060 8 GB Laptop GPU or AMD Radeon RX
  6700 XT 12 GB, with at least 8 GB of video memory.
- **On a computer below the minimum, the tab warns that the hardware is not supported** and that RTX Remix is expected
  to break, and shows what falls short. The warning counts on the main menu's warning sign, which then opens the
  window on this tab. **Dismiss** takes it off the count until something else falls short; nothing pops up over the
  menu. The tab is in the companion's six languages.
- README's requirements and the in-game guide's "What your computer needs" now name the same minimum. The RTX client
  module reads the Windows build, processor, installed memory and graphics cards for the comparison
  ([ADR 0335](docs/decisions/0335-the-minimum-specification-and-gmods-warnings-under-rtx.md); package only, no loader
  change).

### Loader 1.0.5: a wsock32.dll that Windows Defender leaves alone (2026-12-03)

- **The package asks you to move to loader 1.0.5, and carries it.** Loader 0.16.0's reminder and the notice on the
  x86-64 beta now point at the 1.0.5 release, and the package delivers 1.0.5's two files and its signed update record,
  as it was meant to deliver 1.0.4's. If you run loader 1.0.4 and its `wsock32.dll` is still in `bin\win64`, nothing
  asks you to update: 1.0.4 keeps working on both branches. If Windows Defender removed it, loader 1.0.4 still runs
  on the x86-64 beta, and there its reminder offers 1.0.5 and the notice shows the download step again.
- **Loader 1.0.5's `wsock32.dll` no longer holds the loader.** Windows Defender reported loader 1.0.4's `wsock32.dll`
  as `Trojan:Win32/Tecabans.ST!cl` and removed it, a false positive that has been reported to Microsoft. In 1.0.5
  `wsock32.dll` is a small file that passes Windows' own Winsock functions through and hands the start to
  `winmm.dll`, which holds the whole loader on both branches. If you run loader 1.0.4 and both of its files are still
  in `bin\win64`, you do not need 1.0.5. Otherwise copy both files of the 1.0.5 release into `bin\win64`: the new
  `wsock32.dll` needs the new `winmm.dll` beside it.
  ([ADR 0324](docs/decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md))
- **Each loader release is checked with Windows Defender before it is announced.** `tools/av_check.py` scans the
  release's files with Defender's command-line scanner, nothing removed, after they were marked as a browser download
  and given time for a cloud verdict; a release is marked latest and goes into the RTX package only once it passes.

### The RTX fixes on the public branch (2026-12-03)

- **The Lights pages, ToPBR, Imported game PBR and Auto-Categorization are back on the public branch.** Since you
  could play RTX on Garry's Mod's public branch, the RTX fixes took its 64-bit game for the old 32-bit one: the
  RTX Remix tab's Lights category was empty, those pages were missing from Rendering, the old flashlight ran instead
  of the Remix API one, and the Remix API lights were switched off at every start. They now check that the game is
  64-bit instead of the branch's name, and put the light setting back once
  ([ADR 0329](docs/decisions/0329-the-rtx-fixes-tell-the-64-bit-game-by-its-architecture.md)).
- **No more "attempt to index local 'tex'" errors from menus on the public branch.** On Garry's Mod's public branch a
  menu bar, button or notification sometimes raised `lua/derma/derma_gwen.lua:14: attempt to index local 'tex' (a nil
  value)`, and any add-on reading a material's texture could get nothing for a frame. The RTX fixes looked material
  settings up from the render thread in a way the game's engine does not allow beside its own lookups; they now read
  them from the material directly there. In tests the misses fell from 44 in 24,095 frames to 2 in 88,106
  ([ADR 0331](docs/decisions/0331-the-rtx-fixes-find-material-variables-off-the-main-thread-without-the-symbol-search.md)).
  A texture read that still comes back empty is now read again, so the rare misses left in a map's first minute no
  longer reach menus or add-ons ([ADR 0332](docs/decisions/0332-a-transient-gettexture-nil-is-asked-again.md)).

### A smooth first minute on a map (2026-12-03)

- **No more freezes every few seconds after a map starts.** In single-player and on a server you host, the Model
  Hotloader no longer loads your recently used characters ahead while you play: each one froze the game for 0.15 to
  0.8 seconds, one every 3 seconds through the first half-minute of a map. Each character now loads the first time
  you use it on a map, as all your other characters already did; that first spawn takes a moment, the next ones are
  immediate. A dedicated server still loads them when a map starts. The guide and Start here say so
  ([ADR 0326](docs/decisions/0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md)).
- **No long freeze a second after a map starts, or half a minute in.** The Model Hotloader's check of your Workshop
  characters' files and the MMD Animation Player's clean-up of its motion index each looked at every file in one
  frame: a freeze of a quarter second to over ten seconds, depending on how fast your disk answered. The check now
  takes a few milliseconds of each frame until it is done, and the clean-up reads each of its folders once instead of
  looking for each motion's file
  ([ADR 0328](docs/decisions/0328-scans-after-a-maps-start-take-a-share-of-each-frame.md)).
- **Quitting from the main menu no longer slows down your next start.** The load accelerator turned itself off for
  the next start after any start that ended before a map had loaded, a quit from the main menu included, to be safe
  after a crash. That next start's map load took twice as long and its first minute stuttered more. Now only a crash
  or a forced end turns it off once; the loader's record of how your last start ended tells the two apart
  ([ADR 0327](docs/decisions/0327-a-clean-quit-before-a-map-keeps-the-load-accelerators-hooks.md)).

### Loader 1.0.4: Garry's Mod's default branch, and loader updates through the Workshop (2026-12-03)

- **The package asks you to move to loader 1.0.4; install it by hand for now.** Loader 0.16.0's reminder and the
  notice on the x86-64 beta point at the release page. The package does not deliver the loader's files yet: Windows
  Defender currently reports the release's `wsock32.dll` as `Trojan:Win32/Tecabans.ST!cl` and removes it. That is a
  false positive: the file is this project's loader, built from this repository by the release workflow. `winmm.dll`
  is not reported, so on the x86-64 beta loader 1.0.4 runs as before; the default branch needs `wsock32.dll` too. We
  are working on it.
- **RTX Remix now runs on Garry's Mod's default branch.** Loader 1.0.4 starts in the default branch's 64-bit game
  (`gmod_win64.exe` in your Garry's Mod folder) as well as on the x86-64 beta. It is two files, `bin\win64\winmm.dll`
  and `bin\win64\wsock32.dll`: on the default branch you need both. Loader 0.16.0 keeps working on the x86-64 beta
  with this package; to move, copy both files from the release zip into `bin\win64`, keep your
  `native-loader\config.json`, set Steam's Beta Participation to None and start the 64-bit game
  ([ADR 0308](docs/decisions/0308-the-loader-on-the-main-branches.md)).
- **A notice for players on the x86-64 beta.** The main menu shows a box below the game's own warning about the beta:
  the three steps to move and a button to the loader's latest release page. It shows only in the x86-64 beta's own
  game and can be hidden until the next start; when your loader is already 1.0.4 it leaves out the download step and
  the button ([ADR 0322](docs/decisions/0322-a-notice-for-players-on-the-x86-64-branch.md)).
- **Loader updates come with the RTX package.** From 1.0.4 on, the package carries the newest released loader, signed
  by the project. When it brings one, the main menu's reminder offers Review update: the window shows the version and
  its files, and Install on restart replaces them after you close the game. The new loader checks its own first
  starts; if it fails twice, your previous loader is put back. Nothing is downloaded unless you click Check for a
  loader update in the diagnostics panel, which also asks GitHub. Loader 0.16.0 cannot update itself: install 1.0.4 by
  hand once ([ADR 0317](docs/decisions/0317-the-loader-updates-itself.md),
  [ADR 0323](docs/decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)).
- **Faster starts and package updates.** A start with nothing new checks the installed files faster, and a package
  update reuses the runtime files that did not change instead of unpacking them again. In our test install an
  unchanged start took 0.57 s instead of 1.77 s, an update that only changes the package version 1.4 s instead of
  7.7 s, and a first install 82 s instead of 106 s
  ([ADR 0312](docs/decisions/0312-faster-unchanged-starts-and-package-updates.md)).
- **Workshop packages follow the Steam account you are signed in with.** On a computer shared by several Steam
  accounts, each account gets the Workshop items it subscribes to and has switched on; switching RTX off in one account
  no longer switches it off for the others. If Steam is closed or the account's list cannot be read, the loader works
  as before. `"workshop": { "account": "required" }` or `"off"` in `native-loader\config.json` changes that; `"auto"`
  is the default ([ADR 0313](docs/decisions/0313-workshop-packages-follow-the-signed-in-account.md)).
- **A first install that does not fit says why.** A window shows how much space the drive needs, has and lacks, or that
  the drive is too small for RTX, with Continue without RTX
  ([ADR 0314](docs/decisions/0314-small-fixes-of-the-next-loader.md)).
- **Clearer crashes.** Windows no longer takes a full memory snapshot of a crashed game, now also during start-up, and
  the crash window says where the game stopped when the loader can prove it.
- **Cards with up to 8 GB keep the low-memory setting; larger ones keep full texture detail.** On the automatic low
  performance tier, a card with more than 8 GB of video memory (such as a 12 GB RTX 3060) no longer gets Remix's
  low-memory mode.
- **Deep folders.** Packages in folders with very long paths are found and read as they should be; Steam libraries
  and Workshop folders moved to another drive with a link keep working as before.
- **A game running from another Garry's Mod folder no longer blocks this one** from installing its updates; a game of
  this folder, under any spelling of its path, still does
  ([ADR 0315](docs/decisions/0315-a-running-game-that-is-known-does-not-block-deployment.md)).
- **Fixes for a new game build can come with the package.** The package carries the RTX rendering fixes for each game
  build in a file the project signs, so a game update that moves them needs a package update, not a new loader
  ([ADR 0320](docs/decisions/0320-signed-project-files.md),
  [ADR 0311](docs/decisions/0311-render-recipes-from-a-signed-file.md)).
- **RTX Water and the debug module on the default branch.** Their native parts now open in the default branch's game
  too, so water draws with its native core there instead of its Lua meshes
  ([ADR 0319](docs/decisions/0319-rtx-water-and-the-debug-module-on-both-engine-lines.md)).
- **Two optional settings, off by default.** `"performance": { "processor_set": "one-cache" }` asks Windows to keep the
  game on one group of cores, which helps some scenes and slows others
  ([ADR 0316](docs/decisions/0316-an-optional-processor-set-for-the-game.md)), and
  `"load_accelerator": { "without_rtx": true }` speeds up file lookups in starts with RTX off
  ([ADR 0318](docs/decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md)). Loader 0.16.0 refuses a config
  with these sections: leave them out until you have 1.0.4.

### Dynamic Ragdoll Collision Joint: ragdolls rest on the floor (2026-12-02)

- **A ragdoll on the floor no longer slides by itself.** With the Dynamic Ragdoll Collision Joint on and "Freeze
  ragdolls that have stopped" off, a ragdoll lying on its back, a dropped one and two lying on each other could still
  creep a few units every ten seconds, and kept trembling. Now they stay where they come to rest, and the game often
  puts them to sleep a few seconds later, as it does an ordinary ragdoll, until something touches them
  ([ADR 0306](docs/decisions/0306-ragdoll-joints-inside-the-physics-step.md),
  [report](docs/handover/realistic-ragdoll-report.md#joints-inside-the-physics-step)).
- **What changed inside.** The joints now push inside the game's physics step instead of once before each tick, so the
  floor no longer takes a fresh push every tick. A hidden helper that only the server has does it for each ragdoll the
  joints move; it goes with its ragdoll. The joints themselves are unchanged.
- **Still to come.** Now and then a foot that came to rest against the floor keeps fluttering without moving the body.
  Keep "Freeze ragdolls that have stopped" on to hold it still.

### Dynamic Ragdoll Collision Joint: passive joints (2026-12-02)

- **Ragdolls shake and roll much less on their own.** With the Dynamic Ragdoll Collision Joint on, two ragdolls
  lying on each other could keep rolling, and a dropped ragdoll kept shifting when "Freeze ragdolls that have
  stopped" was off. The joints now act like the tissues of an unconscious body: they store energy when stretched and
  give it back or lose it, but never add any. Stacked ragdolls no longer roll about, and a dropped one settles nearer
  where it lands ([ADR 0304](docs/decisions/0304-passive-ragdoll-joints.md),
  [report](docs/handover/realistic-ragdoll-report.md#passive-joints)).
- **What changed inside.** The two-joint muscles between hip, knee and ankle now pull on both joints they cross, in
  step with each other; each joint pushes in the direction its own angle changes; and the joints act one after
  another, so the pelvis, which three joints share, no longer shakes. A joint near the middle of its range moves as
  before.
- **Still to come.** A ragdoll lying on the floor with the freeze off can still slide slowly: the joints' pushes reach
  the game once a tick, and the floor takes them. Keep "Freeze ragdolls that have stopped" on to hold it still.

### The land below the horizon takes a colour near the sky's, and a setting for it (2026-12-01)

- **The land below the horizon is no longer a grey sheet.** With the Enhanced sky, the plain you see past a map's
  edge, through the windows of a house with no land around it and in mirrors is now a pale blue-grey close to the sky
  near the horizon, so it meets the horizon softly instead of as a white or slate blue sheet. Its light, shadows and
  haze are as before ([ADR 0302](docs/decisions/0302-the-enhanced-ground-has-its-own-colour.md),
  [report](docs/handover/sky-glass-report.md#the-grounds-colour)).
- **Ground colour** in the Enhanced sky editor (RTX Remix tab, Sky and weather, Enhanced sky editor, Light and mist)
  chooses another colour for it: a green field, dry grass, bare earth or anything else. It applies to every look and weather.
- Runtime patch 0136: the option `rtx.atmosphere.numos.groundColor` (linear albedo per channel, 0.16, 0.21, 0.28 by
  default) colours that plain; the library's grey `groundAlbedo` still sets the light the ground returns to the sky
  and clouds.

### Dynamic Ragdoll Collision Joint: ragdolls hold still (2026-12-01)

- **Ragdolls no longer move by themselves.** With the Dynamic Ragdoll Collision Joint on, a ragdoll could keep
  creeping after it fell, shift over the ground, or let its legs drift apart over an edge, worst with real body
  weights. Each joint now pushes only the two body parts it connects, so a hip no longer pulls at the shoulders and a
  limb you drag no longer strains the rest of the body. Ragdolls also settle into rest more readily
  ([ADR 0301](docs/decisions/0301-a-ragdoll-joint-pulls-only-its-own-bodies.md),
  [report](docs/handover/realistic-ragdoll-report.md#ragdolls-that-move-by-themselves)).
- **Hands and feet settle.** A hand resting on the floor could keep shaking, most of all with real body weights: the
  joint kept pushing it to turn about its own length against the floor's hold. The wrist now leaves that turn to its
  normal limit, and with real body weights the head, hands and feet keep the ragdoll's own turning resistance and
  damping.

### The ground below the horizon through window glass (2026-12-01)

- **No more dark blotches through windows.** With the Enhanced sky, looking through window glass or into a mirror at
  the ground below the horizon could show a dark, blotchy surface, the clouds of the far side of the planet, on maps
  where the house stands with no land around it (Atmospheric House RTX was the report). Glass and mirrors now show the
  ground as the open view does. Clouds still show below you when you fly above them
  ([ADR 0300](docs/decisions/0300-the-enhanced-ground-seen-through-glass.md),
  [report](docs/handover/sky-glass-report.md)).
- Runtime patch 0135: the glass and mirror path lays the reflection cloud dome over the ground only where a cloud
  layer lies between the ray's origin and the ground.

### Dynamic Ragdoll Collision Joint: ragdolls that move like a relaxed body (2026-12-01)

Model Hotloader ragdolls can now move like a real, relaxed body. It starts off: switch it on in the Model Hotloader
library, on the **Dynamic Ragdoll Collision Joint** sub-tab of **Physics & Performance**, or on the ragdoll editor's
Feel tab. Other ragdolls are not affected ([ADR 0295](docs/decisions/0295-realistic-ragdoll-joints.md),
[ADR 0296](docs/decisions/0296-realistic-ragdoll-settings-and-rest.md),
[ADR 0298](docs/decisions/0298-dynamic-ragdoll-collision-joints.md),
[report](docs/handover/realistic-ragdoll-report.md)).

- **Joints give way, then resist.** A joint moves freely in the middle of its range and pushes back harder and harder
  near its end, as muscles and ligaments do. Knees and elbows no longer bend backwards against a hard stop. The values
  come from measurements of relaxed people.
- **Hip, knee and ankle depend on each other.** Some muscles cross two joints. A straight leg raised high bends at
  the knee, and with the thighs flat on an edge the calves hang down at about 90 degrees.
- **Real body weights, if you want them.** A setting gives each part of the body the weight and the turning resistance
  of a real body segment, so arms and legs swing and fall at a real pace. The ragdoll's total weight stays the same.
  It starts off: in our tests a body with real weights let its legs drift apart over an edge.
- **High heels.** A character made standing in heels has its ankles relax from the right angle. The heel is read from
  the shape of the foot, and bones placed in unusual spots are ignored. The console command
  `mmdhl_realistic_ragdoll_report` lists what was read for each ragdoll.
- **Rest.** A ragdoll that has come to rest is put to sleep in its pose until something touches it: after two seconds
  of stillness, or three while it hangs from a frozen part, so its joints settle first. A ragdoll you hold is never
  put to sleep.
- **Relaxed fingers.** The fingers rest in a natural curl. They curl further when the wrist bends back, open when it
  bends forward, sag with gravity and rest on surfaces instead of going through them.
- **Settings.** Limpness, joint stiffness, damping, two-joint muscles, body weights, rest, the stiffness of each body
  part, and your own finger settings. If you tried the joints before, limpness moves once to the new default of 100%,
  a fully relaxed body. They are on the sub-tab and on the Character Models page of the Utilities menu.
  Only the game's host can change the server's settings.
- **The library's Character Models and Static Props tabs have their own colours**, violet and green.

### The code validation's fixes (2026-12-01)

An independent review of every change since 2026-11-16 found five ways the game could hang or crash and several
wrong behaviours; all are fixed ([ADR 0297](docs/decisions/0297-the-code-validation-of-2026-12-01-fixed.md),
[report](docs/handover/validation-fixes-report.md)).

- **No freeze when an add-on runs the queued render calls from a render hook.** Inside a render block the engine adds
  the block's end, which releases the material system, to the queued calls just before running them; the engine
  guard's check had cut that call off, and the game froze. It now runs.
- **Menu, HUD and web-page images no longer stay in memory after their panel closes.** The RTX fixes' bind cache held
  a reference on every material it saw, avatar images and HTML panels' pictures too, so their owners' deletes did
  nothing; it now holds scene materials only.
- **A Workshop character update no longer hides the older version on a server that still offers only that one.**
  Until that server restarts with the update, the older version stays in your library and can be picked there.
- **A Workshop or imported character is no longer deleted when its check fails for a reason outside the model**: a
  locked or full disk, a file Windows would not open, or too little free memory. The model is checked again later
  instead. Several checks running at once can no longer put a kept model's files back on the list deleted at the next
  start.
- **A model imported again finds its new PBR maps even when the converter was busy at that moment**: the look is asked
  again each second instead of waiting for the next import or a restart.
- **No hang when the renderer's geometry workers fall far behind** (a full queue left buffers locked forever, and a
  very long backlog of skinned draws could read another draw's results).
- **An add-on folder linked into `garrysmod\addons` and renamed, moved or re-pointed while the game runs is followed
  within half a second**; before, files of the new folder were reported missing until a restart.
- **A map change no longer waits for a character check's whole file hash**, only for its current 16 MB step.
- **The lag report names the add-on behind each sky hook** (it named the render guard) and leaves the gamemode's sky
  functions as it found them.
- Smaller: the engine guard reads module headers safely; a sky callback the package adds during a load keeps its
  exemption from the sky rules; a debug line of the RTX fixes ends with a newline; a runtime test no longer depends on
  Windows' timer.

### Performance round 3, and no crash at the player model selector (2026-12-01)

- **The game no longer ends with "CUtlStack::EnsureCapacity ran out of memory!" when a render matrix is popped once
  too many.** A field game ended so when the player model selector opened. Native code had taken the last entry off
  the view matrix stack, and the engine stops at the next frame when it copies an empty stack. The engine guard now
  refuses a pop that would empty its stack, as the engine itself does below one entry, and every other pop runs as
  before. The first time per caller the console says so, and `garrysmod/data/native-loader/matrix-stack-guard.log`
  names the caller and the running Lua, so the add-on or module behind it can be found and fixed. In the test game,
  one pop too many brought the same window and the same exit code as the field's game; with the guard the game went on
  ([ADR 0292](docs/decisions/0292-a-render-matrix-pop-that-would-empty-its-stack-is-refused.md)).
- **Large maps run a little faster where the processor limits the frame.** The runtime does less work for each draw
  the game sends: it remembers each texture's categories instead of looking it up in thirty-odd lists, hands each
  draw's record on to the renderer instead of copying it, and queues its geometry jobs with one check. On
  gm_csgoagency at 1920x1080 on the 8 GB settings a frame took 13.26 ms and takes 12.87 ms in the test game (74.6 to
  76.7 FPS); the picture is unchanged. Each part has a switch back (`rtx.memoizeDrawTextureCategories`,
  `rtx.moveDrawCallState`, `rtx.streamlineGeometryJobSubmission`), and `rtx.logDrawPreparation` writes the cost per
  draw into the runtime's log ([ADR 0293](docs/decisions/0293-less-runtime-work-per-draw-on-the-render-thread.md),
  runtime patch 0132).
- **0.4-0.6 ms a frame less where the graphics card limits the frame.** The static parts of a map are kept in
  acceleration structures that the runtime built again every frame although nothing in them moved; it now keeps them
  while their content is the same, and builds only what changes. At 3840x2160 a frame took 17.00 ms and takes
  16.41 ms on gm_csgoagency (58.9 to 61.0 FPS), 17.10 and 16.70 ms in Modern House's courtyard; the picture is
  unchanged. `rtx.reuseMergedBlas` switches it back, `rtx.logMergedBlasStats` writes what was
  built and reused into the runtime's log
  ([ADR 0294](docs/decisions/0294-merged-acceleration-structures-are-reused-when-unchanged.md), runtime patch 0133).
- Measured, not changed: fewer light samples, fewer spatial samples or less radiance cache training would each save
  about 0.5-0.6 ms a frame at 3840x2160, with more noise in motion; opacity micromaps off would save 0.37 GB of VRAM
  and cost 0.6 ms. These are left as they are until a decision.
### Skills: cloth that reads as cloth on a game's own maps, outfits switched by UV morphs (2026-12-01)

- **The `mmd-remix-pbr` skill's `rpai` adds a cloth surface over a game's own maps** (the user's request of
  2026-12-01). A Wuthering Waves character set up with the game's maps still looked like a doll under RTX: the
  game's normal maps carry folds and seams but no cloth surface (4-5 degrees of fine relief at the median, where
  other games' characters have 11-23). Per texture, `ai_detail` keeps the AI's maps as detail over the game's,
  and `normal_convention` sets a normal map's convention where the automatic test cannot tell (it had turned the
  dress folds inside out). Per class, `normal_ai` adds the AI's relief, `grain` a textile grain, `weave` a plain
  weave (`weave_rough` makes its thread crests smoother), and `rough_max` and `rough_own` cap or replace a game's
  roughness where its toon shader faked gloss. Measured: 12.8 and 11.7 degrees of fine relief on the two cloth
  sheets (were 5.6 and 4.8); in the game a chest close-up changed 5.2 against a noise floor of 0.87 with the
  layer switched off and on.
- **Outfits switched by UV morphs get maps on both outfits.** A model's `uv_morphs` setting rasterises the
  triangles a UV morph slides across an atlas at both places; before, the second outfit's half got only gutter
  fill. `scripts/bake_morph.py` writes a copy of the PMX with such a morph applied, imported as its own character,
  since the game cannot play UV morphs. `scripts/wuwa_maps.py` makes rpai's inputs from a Wuthering Waves rip's
  own maps, atlases split by tile. Region rules take a greyscale `mask` image (2026-11-17), and the testing
  protocol records two timing traps of a layer switched off and on.
- Sheets that use none of the new keys keep their signatures, so nothing is made again. Tests:
  [`test_rpai_fabric_and_morphs.py`](tools/tests/test_rpai_fabric_and_morphs.py.md).

### The RTX fixes' module built with optimisation (2026-12-01)

- Higher frame rates on large maps where the processor limits the frame. The RTX fixes' client module, whose hooks run for every draw, was compiled without optimisation; it is now compiled with it. On gm_csgoagency at 1920x1080 a frame took 14.7 ms and takes 13.5 ms in the test game (68 to 74 FPS). Where the graphics card limits the frame, the frame stays as it was. The picture is unchanged ([ADR 0291](docs/decisions/0291-the-fixes-client-module-is-built-with-optimisation.md)).
- One of the fixes' hooks sat five bytes inside the engine function it replaces and handed the engine a wrong register value on its way back. No crash is known to come from it. The hook now starts at the function's first instruction, and every hook that is found by a byte signature is installed only where the game's own function table says a function begins; one that would land elsewhere, after a game update for example, is left out with a console line (the fixes' nineteenth native patch).
- For developers: `tools/qa/hook_signature_audit.py` checks the fixes' signatures against a game build's DLLs from the sources.

### Performance round 2: frame time and VRAM, the same picture (2026-11-30)

- Fewer long frames with imported characters. The Model Hotloader reads each character's pose in one native call instead of one Lua call and one new matrix per bone: with four characters at 1920x1080 the slowest 1 % of frames are 0.8 ms shorter in the test game, and the pose is the same bone for bone. `mmdhl_native_bone_capture 0` restores the earlier path ([ADR 0286](docs/decisions/0286-a-carriers-current-bone-palette-in-one-native-call.md)).
- Map lights are kept with a one-triangle helper instead of the 142-triangle editor cone, at the same lighting origin: the same lights and the same picture. `rtx_lightupdater_fast 0` restores the cones; the visible debug view still shows them ([ADR 0287](docs/decisions/0287-a-one-triangle-light-updater-helper.md)).
- The outline scan looks at the entities it follows four times a second instead of up to 256 material slots every frame; new entities are still seen at once. A changed model, skin or sub-material on an entity already in the map can show its outline for up to a quarter second longer. `nativeloader_model_layers_revisit 0` restores the earlier rule ([ADR 0288](docs/decisions/0288-the-outline-scan-looks-again-within-a-quarter-second.md)).
- Less VRAM for everyone. The game creates about 35 full-screen render targets for effects that path tracing does not show, and clears each once; they now get memory only when something really draws to them or reads them. At 1920x1080, 144 of their 152 MB are no longer allocated, at 3840x2160 526 of 560 MB ([ADR 0289](docs/decisions/0289-the-games-render-targets-get-their-memory-at-first-use.md), runtime patches 0128, 0129, 0131).
- Less VRAM for players who switch skies. The sky not shown gives its memory back 10 s after a switch: at 3840x2160 the targets fell from 1,851 to 1,571 MB after a switch to Standard and back, and from 2,066 to 1,384 MB while Standard is shown; neither RTX sky now creates the raster sky probe it never used. With the Enhanced sky's real stars, stars are missing for five frames after a return at night. Sky Tuning's "Release inactive sky resources" switches it off ([ADR 0290](docs/decisions/0290-the-sky-not-shown-gives-its-memory-back.md), runtime patch 0130).

### Performance round 1: frame time and VRAM, the same picture (2026-11-30)

- Imported characters cost much less frame time. With four on screen at 1920x1080 a frame took 15.3 ms and takes 10.4 ms in the test game; at 3840x2160, where the graphics card then sets the pace, about 1 ms. Each time a character's mesh was rewritten, the runtime made the game wait until everything queued for drawing had run; it now waits only for the frame that last used that mesh ([ADR 0280](docs/decisions/0280-a-buffer-lock-waits-for-its-own-frame.md), runtime patch 0127).
- Large maps run faster where the processor limits the frame. The RTX fixes worked out what to do with a material from its name on every bind; they now remember it. On gm_csgoagency at 1920x1080 a frame took 17.4 ms and takes 14.6 ms in the test game; where the graphics card limits the frame, the work is saved and the frame stays as it was ([ADR 0281](docs/decisions/0281-the-texture-tracker-remembers-its-decisions.md), the fixes' eighteenth native patch).
- Maps with many glass panes spend a fifth of the time on drawing them, 0.4-0.5 ms a frame against 2.3-2.7 ms for gm_csgoagency's 269 panes, and have fewer long frames ([ADR 0282](docs/decisions/0282-the-glass-draw-loop-makes-no-call-that-changes-nothing.md)).
- Less VRAM by day. The night sky images are loaded towards dusk and released in daylight: 268-284 MB less on the high tier and 67-82 MB less at the 8 GB settings ([ADR 0284](docs/decisions/0284-night-sky-images-are-not-held-by-day.md), runtime patch 0126).
- Less VRAM growth over a long session. Game textures that nothing has drawn for five minutes give their memory back, and the next textures reuse it: with a second pair of characters on screen after a first pair was removed, the driver's total is 0.47 GB lower than before ([ADR 0283](docs/decisions/0283-idle-game-textures-are-released-below-the-budget-too.md), runtime patch 0125).
- The picture is unchanged. Every change was compared with the earlier behaviour at the same view, and the differences are inside the noise of two captures of the same state.
- Each change has a switch back: `rtx.usePerBufferLockWait`, `rtx_texture_bind_cache`, `d3d9.managedTextureLongIdleSeconds` and `rtx.atmosphere.starMapReleaseInDaylight`. `rtx_texture_bind_cache_check 1` makes the fixes compute both answers on every bind and report any that differ.
- Measuring tools: `tools/qa/cpu_sampler.py` (a sampling CPU profile of the running game by thread, module and function) and `tools/qa/gpu_trace_report.py` (GPU time by pass from a Vulkan profiler capture).

### Add-on rendering under RTX (issue 18)

- Add-on skies such as dynSnow’s overcast dome no longer cover the map while the RTX sky is selected. The map’s own sky and map-provided skies keep their draw callbacks.
- Models, mirrors, scope views, tool screens, particles and HUD text keep drawing when another add-on requests an unsupported shader. The guard omits the draws that use the refused binding and releases the refusal when the callback returns. The console keeps the original bind diagnostic and names each omission once per add-on and kind in the client lag report.
- With dynSnow r55 set to CPU snow, the map stays lit. The guard omits that version’s downward-facing snow layer, which blocks light above the ground. dynSnow keeps the player’s shader setting.

### Workshop character updates (2026-11-28)

- Updated Workshop characters replace the old library entry and keep your player model, NPC choices and recent history. Older saves still load. You can stay subscribed, including when an update changes a file without changing its size. If Steam finishes the download while you play, restart Garry's Mod and enter a map.

### Broken glass on large maps (2026-11-28)

- Broken glass now uses Jolt physics on large maps such as `gm_csgoagency`. Embedded assets and lighting no longer count toward the 256 MiB collision limit. If a map needs simpler physics, the console gives the reason once.

### Repeated props, lower clouds and post-processing (2026-11-27)

- Scenes that repeatedly rebuild many copies of the same prop can now share its ray-tracing geometry. Each copy keeps its own placement and appearance.
- Enhanced No horizon skips lower clouds hidden behind the map. Visible clouds keep their normal sampling and filtering.
- Sharpening, motion blur and lens effects pass their result directly to the next effect, saving three full-screen copies when all three run.

### The Model Hotloader costs nothing on a map without its characters (2026-11-27)

- **Frame time back on busy maps without imported characters.** The Model Hotloader looked for its characters in
  every frame, among every prop, ragdoll and NPC of the map, and searched the whole map three more times for an old
  kind of entity, whether a character was there or not; its natives also prepared a frame for nobody. The busier the
  map, the more it cost: in the PoC a map with 600 more props lost 0.33 ms of every frame to it with no character
  anywhere. Now that costs about 0.05 ms in all, whatever the map holds. With characters, the Hotloader no longer pays
  for the map's props either: with three of them on that map it takes about 0.4 ms less a frame. Characters spawn,
  move, collide and look as before.
- Behind it ([ADR 0273](docs/decisions/0273-the-hotloaders-frames-cost-nothing-without-a-character.md),
  [report](docs/handover/hotloader-idle-report.md)): the client's entity list checks the entities known to carry a model
  at every list and any other candidate only when something may have given it one (its creation, its return into view,
  the networked asset arriving, the add-on noting it), with the others in turn as a safety net; legacy `mmdhl_ragdoll`
  entities are searched for only while one exists; the natives' frame step and cache sweep rest two seconds after
  nothing needs them; the server's tick no longer searches every entity for ragdolls with a server-side world, which
  nothing makes any more. Package only: the Model Hotloader's Lua.

### The Enhanced sky below the horizon: a real horizon, and No horizon (2026-11-27)

- **A real horizon instead of a wall of fog.** Wherever you could see past a map's edge below the horizon, from a
  height, over a cliff or on a map whose floor ends, the Enhanced sky showed one flat sheet of fog under a straight
  line: grey at noon, orange at sunset, black at night. It now shows the ground the sky draws there, lit by the Sun or
  the Moon with the clouds' shadows on it, fading into the haze toward the horizon. Mirrors and glass that look past
  the edge show the same ground. With the mist off nothing changes there.
- **No horizon works in the Enhanced sky.** The No horizon checkbox on the Sky and weather page, for maps that float
  in the sky or in space, was greyed out with the Enhanced sky. Ticked, the Enhanced sky now goes on below the map:
  clouds as detailed as those above, the sky's colours with the Sun's glow only round the Sun, the stars, the night
  sky image and the Moon in every direction, with no line at the horizon. The Sun still sets. While it is on it costs
  about 2 ms a frame at 4K and up to 0.5 GB of video memory; off, nothing.
- Behind it ([ADR 0272](docs/decisions/0272-the-enhanced-sky-below-the-horizon.md),
  [the horizon](docs/handover/sky-enhanced-horizon-report.md)): the sky library's haze for a ray that left the map
  counted the height fog for 2000 km, and below the fog's base that column never ends. Runtime patch 0118 ends a ray
  below the horizon at the library's lit ground and the haze there; patch 0120 keeps that ground under the clouds'
  shadow out to the horizon and shades a mirror's ray without extra memory. Patch 0119 draws No horizon in Enhanced
  as the Standard sky does: the air below mirrored with the true angle to the Sun and the Moons, the clouds of the
  opposite side from a second copy of the sky library looking the other way, the night in every direction. The
  companion sends No horizon in both skies.

### Our night sky in the Enhanced sky (2026-11-27)

- **The Enhanced sky's nights show our night sky:** the night sky image's stars, constellations, Milky Way and
  nebulae, as bright and coloured as in the Standard sky, over the Enhanced sky's moonlit clouds and twilight. The
  Night sky editor's sliders for each layer work in both skies. **Stars: Real stars**, on the Night sky editor page,
  brings back the catalogue stars and Milky Way the Enhanced sky had until now.
- **Shooting stars** and the **glow round the Moon** from the Night sky editor show in the Enhanced sky too, and water
  and mirrors show the same night.
- **A total solar eclipse darkens the Enhanced sky:** as the Moon covers the Sun, the daylight fades on the sky, the
  clouds and the map, and at totality the stars and the Sun's corona show round the black Moon. The eclipse control
  on the Sky and weather page now places the Enhanced Moon over the Sun.
- The editor's Night glow, simulated stars and earthshine stay the Standard sky's; the Enhanced sky keeps its own
  airglow and moonlight. VR keeps the Standard sky.
- Behind it ([ADR 0271](docs/decisions/0271-our-night-sky-on-the-enhanced-sky.md),
  [the night](docs/handover/sky-enhanced-night-report.md)): runtime patches 0116 and 0117 draw the image, the
  shooting stars, the Moon's glow and the eclipse's corona in the Enhanced composite and in reflections, the library
  unmodified. The image is the library's Milky Way matched in light units, then raised six stops so it looks as it
  does in Standard. While it shows, the library's own stars are off and the starlight they scatter into the night air
  is put back. A solar eclipse dims the sunlight the library gets by the uncovered share of the Sun's disc.

### The Enhanced sky after its first day: no black ring round the Sun, less mist (2026-11-26)

- **No black circle round the Sun.** With DLSS, a broken black ring lined the Sun's disc wherever no cloud covered it,
  and a few dark specks lined the full Moon's edge. The Enhanced sky now draws both discs with softer edges and the
  Sun's centre at a brightness the screen can show, as the Standard sky does. Mirrors and water show the same discs.
- **Less mist by default, and a way to turn it off.** Partly cloudy, the default weather, had a thick milky haze: a
  white horizon, a grey glow round the Sun and a veil over the map. It now has a fifth of that haze, and the sky is
  bluer. A new **Mist** slider, on the Sky and weather page and in the Enhanced sky editor, sets the mist of every
  weather: 0 turns it off (clean air, no fog, nothing drawn over the map), 2 doubles it. **Mist on the map** has a
  third choice, **Off**: the map is clear and the sky keeps its haze. A fog preset you choose in the Remix settings
  keeps its own strength.
- Behind it ([ADR 0270](docs/decisions/0270-the-enhanced-sky-draws-its-own-discs-and-has-a-mist-setting.md),
  [round 3](docs/handover/sky-enhanced-round3-report.md)): runtime patch 0115 draws the Sun's and the Moons' discs
  for camera rays and reflections in the runtime instead of the library, with edges two traced pixels wide, the Sun's
  centre at most 48 times the daylight and each Moon's held against its own light; the library stays unmodified. The
  companion scales the haze above clean air and the fog's density by the Mist setting before it sends them.

### Skills: tiling textures keep their bands (2026-11-26)

- **`remix-map-pbr` runs the OpenAI colour stage in an order that keeps a tiling texture's bands.** The user chose
  on 2026-11-26 to have the skill updated rather than rebuild the four remasters whose stripes, verges and wall
  edges `oai_tex.py --prepare` had moved half a tile (gm_mallparking, gm_csgoagency, cmdr_office_summer,
  gm_stelliferous; their builds stay as they are). The workflow now gives the stage's order: the requests and
  the first local pass, that pass kept as copies, `--prepare` with every kept layout blended with it, the second
  pass, then the band audit. It also names the pipelines to copy (gm_fork's, gm_boreas's and Half-Life 2 PBR
  RTX's, with the band-safe `banded_axes`). A clean band audit is now one of a map's done criteria, and the skill
  says how to mend one of the four when it is next rebuilt.
- **No hard links between the AI passes.** `keep_dat.py` and `seed_ai.py` hard-link, and `ai_tex.py` writes into
  the existing file, so its second pass wrote over the kept first pass (gm_fork 84 of 84, gm_boreas 53 of 53) and
  into 18 result folders of other remasters on 2026-11-22. The skill has new pipelines copy those files, seed only
  from a donor's first pass and check link counts before a second pass; `docs/RESEARCH.md` has the measurements.

### A new sky by default: the Enhanced sky, with its own editor (2026-11-26)

- **Sky quality is Enhanced by default.** The RTX sky is now drawn with the NUMOS sky library: dense, well-lit clouds
  with grey bases, cirrus, cloud tops that keep the sun's colour at their height, and haze lit by the sun. Standard,
  the sky until now, is one choice away on the RTX Remix tab's Sky and weather page, unchanged, and stays the sky in
  VR. Enhanced has a detail setting that follows the computer's performance tier.
- **Sun rays across the sky.** The clouds' shadows reach through the distant air, so a low sun shows rays through gaps
  in the clouds, strongest in hazy air. A setting scales them.
- **The Enhanced sky editor,** a new page beside the Night sky editor. Every setting that shapes the sky (clouds and
  their shape, a second cloud layer, high ice clouds, wind, air, haze, fog, storm) is a control. Start from 21 looks
  (the twelve weathers and nine more), save your own by name, or copy a look as one line of text and paste it in
  another game. Your own look replaces the weather's; rain, snow and sand still follow the weather.
- **Light and mist settings for every weather:** sun rays, a rainbow in sunlit rain, night brightness, moonlight,
  starlight, star twinkle, cloud shadows, and the mist on the map (Enhanced mist, or Remix fog near you with Enhanced
  beyond). Lamps can glow in the Enhanced mist: off by default, as it costs frame time near many lamps.
- **The Remix menu (Alt+X) has the Enhanced sky's own settings,** in all seven of its languages: every setting of the
  sky library and its eleven built-in weathers in the developer menu's Sky Tuning, and Night, Haze and Cloud settings
  in Graphics Settings. The RTX Remix tab's sky pages set these again at the next change of weather or look.
- **Both skies use** Moon size and brightness from the Night sky editor. Enhanced has its own Moon and stars; the
  Night sky editor's layers, sun dogs and the sky without a horizon stay with Standard for now.
- **Weathers in Enhanced:** hazy days are a bright haze, storms have breaks, smog comes from the air.
- **Credits:** "Sky and clouds: NUMOS by Kim2091 (Sparkles)", in the repository's README and the Remix menu's About
  panel.
- Behind it ([ADR 0267](docs/decisions/0267-the-enhanced-sky-is-the-numos-library-as-a-second-sky.md),
  [ADR 0268](docs/decisions/0268-the-enhanced-sky-gets-sun-rays-an-editor-and-mist-choices.md),
  [round 1](docs/handover/sky-enhanced-report.md), [round 2](docs/handover/sky-enhanced-round2-report.md),
  [the menu](docs/handover/sky-enhanced-M-report.md)): the
  library pinned and unmodified as a second sky (`rtx.skyMode` 2), runtime patches 0107-0114; the package carries the
  library's shaders, night sky data and notices beside the runtime; the runtime decides what Remix volumetrics do in
  Enhanced, so the companion no longer writes the player's volumetrics switch; the adapter is released when the
  device shuts down.

### Half-Life 2's weapons and items in PBR, in the RTX package (2026-11-26)

- **The weapons and spawnable items of Half-Life 2 and Garry's Mod have PBR materials in every RTX session**, in every
  map:
  - the weapons, first-person and in the world: the crowbar, the gravity gun and the physics gun, the pistol, .357,
    SMG, AR2, shotgun, crossbow, RPG, grenades, SLAM, stunstick, bugbait, the tool gun and the camera;
  - the items: the health kits and vials, suit batteries, ammunition, the health and suit chargers, mines, the
    thumper, the HEV suit, the helicopter bomb and the editors' cube.

  Steel, paint, polymer and rubber each look like themselves, and glowing parts light their surroundings in the
  colours the game gave them. The physics gun's glow keeps your weapon colour. Every texture is at most 2048 (the
  user's request of 2026-11-26), which at 4K looks the same as the 4096 version. The player models' hands, the NPCs and
  the maps' own textures are unchanged.
- The new part `packages/hl2-pbr-rtx` ([ADR 0269](docs/decisions/0269-half-life-2-pbr-rtx-at-2k-ships-with-the-rtx-package.md))
  deploys the mod as `rtx-remix/mods/!hl2_pbr_rtx_shipped_2k`. No standalone copy shares that folder name, and it sorts
  after theirs, so a game that also has the full version shows its textures.
- The package grows by about 1.03 GB, and Git LFS keeps 644 MB more. The textures derive from Valve's and Facepunch's
  and stay outside the MIT licence (the user's exception to rule 7).

### Skills: Half-Life 2's weapons and items in PBR (2026-11-26)

- **`remix-map-pbr` learns the game's own weapons, hands and spawnable items** (the user's request of 2026-11-26: PBR
  for all vanilla Half-Life 2 weapons, such as the crowbar and the physics gun, and entities, the base colour allowed to
  be re-rendered by OpenAI's models, then limited to the spawnable entities, no NPCs). Half-Life 2 PBR RTX lives on a
  local branch of the user's fork (`claude/hl2-pbr-rtx`, its doc `docs/HL2_PBR_RTX.md`) and in the user's game; its
  textures derive from Valve's and Facepunch's, and only its 2K version leaves this machine, in the RTX package
  (above). 67 textures of the weapons' view and world models and
  the spawn menu's items have PBR materials in every map: steel, paint, polymer and rubber each their own (metal per
  texel from Source's specular masks and the colour), glowing parts emitting light in the colours the game gave them,
  the physics gun's glow still taking the player's weapon colour. OpenAI re-rendered 50 of their colour sheets ($8.79
  in realtime for the first build's 80; its moderation refused 10 firearm sheets as illicit, which keep the local
  upscale). At 4K the remaster costs nothing measurable (11.8-11.9 ms a frame against stock's 12.0-12.4 ms). A
  2.33 GB package that stands alone (not uploaded) and ten Workshop screenshots lie in `out/packages/hl2-pbr-rtx`.
- **The player models' hands stay the game's** (the user's request of 2026-11-26: "Reduce the size by Removing the
  enhancement for the hands of every player model"). The first build also remastered the six hands models GMod's player
  models use; their 13 textures were 542 MB of its 2.87 GB package. The Half-Life 2 view models' own gloves are part of
  those weapons and stay remastered.
- **A 2K version for bundling** (the user's request of 2026-11-26: "a separate version where the maximum resolution of
  the texture is 2048x2048", to bundle with the RTX package where space counts). `pack_mod.py --max-side 2048` packs
  Half-Life 2 PBR RTX with every texture at most 2048: 1.03 GB against the full version's 2.33 GB, in
  `out/packages/hl2-pbr-rtx-2k`. Its mod folder sorts after the full version's, so a game with both shows the full
  textures. On the PoC at 3840x2160 it looked the same as the full version (0.7-1.6 of 255 apart under the same sky,
  within the noise between sessions). The RTX package ships it (above); the standalone packages are not uploaded.
- **What the skill records** (`references/game-assets.md`): the inventory from the game's spawn lists and the VMTs'
  DirectX-level blocks; metal by mask and colour, white paint and labels never metal; glows in the original's colours
  under the whole mask; a replacement with an emission map of its own turns off the runtime's legacy emissive path,
  which carries the physics gun's per-player colour; textures with an LOD clamp are drawn, and hashed, at the clamped
  size (two replacements never applied until the hash of the drawn mip was added; maps' props can carry the same
  clamp); detail textures baked into a source can blacken it before the image model sees it; OpenAI's moderation of
  firearms; the showroom for the before and after, and still lifes and first-person views for the Workshop.

### Imported characters' skirts and chests no longer fly in from the map's origin (2026-11-25)

- **A Model Hotloader ragdoll or NPC now starts its MMD physics on itself when it spawns, when you use Reset physics
  and after a teleport.** Before, a character whose model has physics bodies without a bone (skirt lattices and chest
  helpers often are) had those bodies start at the map's origin, however far away that was; for about half a second
  their joints pulled them back and dragged the skirt or chest along across the map. Characters without such bodies
  are unchanged.
- Behind it ([ADR 0266](docs/decisions/0266-a-body-without-a-bone-starts-with-the-character.md),
  [report](docs/handover/boneless-bodies-report.md)): each body without a bone now rides with the bone of the nearest
  body that has one through its joints, else the pelvis, wherever the natives place a body from the animation
  (`packages/model-hotloader/source/boneless-bodies.patch`); a new C++ test, `secondary_boneless_bodies`.

### Release QA checks the glass players have (2026-11-24)

- Nothing changes in the game: windows and spawned glass break as before. Release QA's two glass sessions had failed
  with every package since the glass overhaul (G1, 2026-11-01), because their probes still counted the entities of the
  glass add-on G1 replaced, though the glass broke. They now count what the player sees of the glass system: the
  window it tracks or the pane it spawned and draws, the opening one 357 round leaves, the broken pieces in the
  player's own game and the frames that draw them; both pass on the PoC and in the field with the published package
  ([report](docs/handover/release-qa-glass-report.md)).

### RTX Remix brought up to NVIDIA's latest again (2026-11-24)

- **The RTX Remix runtime now has NVIDIA's fixes of the past ten days**: fewer crashes when video memory runs short or
  a game sends bad data, GPU-instanced objects drawn where they belong, subsurface scattering (skin, wax) on
  first-person weapons and hands at their real size, decals seen through glass or water again, colour grading that no
  longer overshoots at high saturation, and less CPU time per frame (fewer locks on the draw path, cached texture budget
  and light conversion work; in our test at 4K the game used about 15% less CPU for the same frame rate).
- A GPU queue error the runtime used to wait out now ends the game with the GPU crash dialog, as NVIDIA's runtime now
  does: those waits could hang the game.
- Behind it ([ADR 0265](docs/decisions/0265-the-runtime-merges-upstream-main-of-2026-11-23.md)): runtime patch 0106
  merges NVIDIA's `dxvk-remix` `main` of 2026-11-23 (`2b46bed0c..58ac72412`, 25 commits) onto patches 0001-0105. The
  fork's Remix API becomes 0.1000.3 (upstream's GPU-resident scene functions after the fork's own; the package's
  modules, built against 0.1000.1, load unchanged). The particle schema ships with the new birth mask properties.
- Release QA's settings check no longer counts the spawn menu's Time of day slider writing the same hour back at single
  precision (`18.64` as `18.639999`) as a changed setting.

### An authored Remix mod in the Toolkit's format still wins over ToPBR (GitHub issue 14, 2026-11-24)

- GitHub issue 14 reported custom RTX weapon mods no longer applying after the ToPBR update. A mod in the issue's exact
  format (`over "mat_<hash>"` with only metallic, normal and roughness maps) applies under the published package and
  under the new runtime, with ToPBR off and at "everything it can convert", and ToPBR leaves its hashes alone: not
  reproduced. The issue's screenshot ("Legacy material") means no loaded mod had the weapon texture's material, so the
  reply asks for the reporter's Remix log.
- New test: [`authored_mod_session.py`](tools/qa/authored_mod_session.py.md) checks it in the PoC.

### A model imported again picks up the PBR maps added to its folder (2026-11-24)

- **If you forgot to put a game character's PBR maps (its `_N`, `_MRA`, `_P` ... files) beside its PMX, copy them in
  and import the PMX again (or use Reload): the maps are now applied in the same game session.** Before, imported game
  PBR kept its first "no maps" answer until the game restarted. Maps you replace are taken the same way.
- Why: importing an unchanged PMX again gives the same character (its id comes from the model itself, not from the
  maps beside it), and the RTX fixes remembered its materials, its folder's files and each texture's answer for the
  whole session.
- Behind it ([ADR 0263](docs/decisions/0263-a-re-import-looks-at-the-models-folder-again.md)): the fixes' Lua hooks the
  Model Hotloader's `MMDHL.Imported`; for that character the fixes' seventeenth native patch `game-rescan`
  (`ToPBR.RescanGameSource`) forgets its submitted materials, the folder scans and its textures' answers, and the
  materials are submitted again. The character keeps the maps it had until the new ones are ready. The call takes only
  a Model Hotloader character and a `.pmx` on a local drive, once a second, while game maps are on. Tests: the patch's
  standalone regression, `test_game_rescan.py`, the hook in the ToPBR harness, and `game_rescan_session.py` in the PoC
  (the published package reproduced the report; the new one applied the maps).

### The MMD animation player's debug windows hide without leaving debug mode (2026-11-24)

- **Hide windows**, in the debug window's row of buttons, hides the debug window and the camera debug panel while debug
  mode stays on: the character keeps the pose and expression shown, a preview that plays goes on, and you can walk,
  look around and take screenshots. **Press the context menu key (C) to bring them back**, or set your own key in the
  tool's Advanced tab ("Show/hide debug windows key"), or type `mmdvmd_debug_panels` (`0` hides, `1` shows); opening
  debug mode again also brings them back. A notice says which key to press.
- Behind it ([ADR 0264](docs/decisions/0264-hide-the-debug-windows-and-stay-in-debug-mode.md)): the windows are hidden,
  not closed, so nothing is sent to the server and the mouse and keyboard go back to the game. The texts are in the
  add-on's nine languages. Tests: the debug window's new scenario in `test_motion_tab.py` under LuaJIT, and
  `mmd_player_session.py --debug-windows` in the PoC.

### The `rtx_flush_textures` console command no longer crashes the game (2026-11-23)

- **The console command `rtx_flush_textures`, and add-ons that call the RTX fixes' texture cleanup
  (`RTX_CleanupMapTextures`) in the middle of a game, no longer close the game with exit 0xC0000005.** It was the same
  fault as the crash at `disconnect` fixed today, in a normal frame: material changes made just before the cleanup still
  waited in the render queue when the cleanup emptied the material cache, and the render thread then ran them on freed
  memory. Typing the command alone was unlikely to hit it; a bind or an add-on that runs Lua and then the command in
  one line could.
- **What changed.** The fixes' texture cleanup itself now has the engine guard run the waiting render calls first,
  whoever calls it (the map exit, the console command, any Lua). If that cannot be done, the cleanup is skipped with one
  console line (`Purge skipped: queued render calls could not be run first`) and the textures stay in memory until a
  later cleanup can run. The fixes' map-exit hook simply calls the cleanup again.
- **On an older version**, do not put `rtx_flush_textures` in a bind or a console line after Lua commands.
- Behind it ([ADR 0262](docs/decisions/0262-the-texture-cleanup-runs-the-queued-render-calls-itself.md), extending
  ADR 0261 and superseding its decision 2): the fixes' sixteenth native patch `cleanup-drain` has
  `PerformTextureCleanup` ask the engine guard's export `nl_engine_guard_queue_flush_v1` (the client copy, then the
  server copy) before it uncaches; a single-threaded material system needs no flush. Reproduced on the test install
  with the published package of ADR 0261: the Lua global 3 of 3, the console command 2 of 2; with the fix both ran
  clean, 3 of 3 each. Tests: the drain's
  standalone C++ regression and `test_cleanup_drain.py` (it replaces the hook's LuaJIT harness test), and the QA
  driver's new `midgame` and `midgame-console` kinds. Not covered: other code that keeps material variables across an
  uncache in the middle of a game, and the render thread's own runs in normal frames.

### Leaving a map or disconnecting no longer crashes after playing with imported characters (2026-11-23)

- **Leaving a map, changing map or typing `disconnect` no longer closes the game with "Garry's Mod closed
  unexpectedly", "Fail-fast termination" (exit 0xC0000409), after you played with imported characters or with any
  add-on that sets a material parameter when a map ends.** This is the crash the updates of 2026-11-19 and 2026-11-21
  tried to fix. Both guarded the wrong thing: they checked the render calls the game had left waiting, and those calls
  were intact. What was gone was the material setting each call was about to change.
- **What happened.** When a map ends, the RTX fixes empty the game's material cache to free texture memory. That
  destroys every material's settings at once. With threaded rendering, a material change made a moment earlier (the
  RTX package itself puts imported characters' eye and hair materials back as the map ends) is not done yet: it waits
  in the render queue, pointing at the setting. A moment later the game ran it on freed memory and crashed.
- **What changed.** Before the fixes empty the cache, the engine guard now runs the waiting render calls, through the
  game's own routine for that. If it cannot, the fixes leave the cache as it is for that map (the textures are freed at
  the next one) and say so in the console. And if a waiting call still finds its material setting gone, it is skipped
  and written to `garrysmod/data/native-loader/render-queue-check.log`, now as it happens, so even a crash would leave
  the log behind.
- **On an older version**, the console command `rtx_flush_textures_on_map_exit 0` avoids the crash: it skips the
  map-exit cleanup, at the cost of texture memory until the next map.
- Behind it ([ADR 0261](docs/decisions/0261-queued-render-calls-run-before-the-map-exit-cleanup.md), extending ADR 0247
  and ADR 0254 and correcting ADR 0254's reading of the crash): the three field crashes after 2026-11-21 (2026-11-22
  05:17 UTC, 2026-11-23 05:57 and 06:39 UTC) all failed in a queued `CMaterialVar` setter, which keeps the raw variable
  pointer; the fixes' `RTX_CleanupMapTextures` calls `UncacheAllMaterials`, and its `Flush` does not run the main
  thread's queued calls. On the test install the crash came every time (4 of 4) with a `ShutDown` hook setting
  file-based materials as the companion does, and never with the cleanup off (2 of 2). The engine guard finds the queued
  context's own flush by machine code (`Lock`, `CallQueued`, `Unlock`, nothing called between) and runs the main
  thread's calls through it with the checks of ADR 0247 and 0254: `nlengineguard.RunQueuedRenderCalls() -> ok, calls,
  why`, which the fixes' `ShutDown` hook calls first; without the engine guard the hook skips the cleanup unless
  `mat_queue_mode` is 0. While queued calls run under the guard's watch, a call on a material variable that is no
  longer a variable of its material (its vtable, its owner's and the owner's parameter array, offsets read from the
  getters' code) is skipped. ADR 0254's mechanism stays; it now also lets Lua ask for the flush (its decision 7
  changed). `nlengineguard.queue_flush`, `.target_check` and two more `QueueCheck()` numbers say how it went. Not
  covered: the fixes' console command `rtx_flush_textures` in the middle of a game, and the render thread's own runs.
  Tests: `test_target_check.cpp` (new), the flush and the target judge in `test_queue_check.cpp` and
  `test_run_check.cpp`, `test_texture_cleanup_flush.py` (new) with its LuaJIT harness, and PoC sessions with
  `queue_check_session.py`'s new `stale` and `stale-net` kinds.

### A full disk no longer leaves you guessing why RTX Remix did not update (2026-11-22)

- **When your drive is too full for an update, the main menu now says so.** The RTX Remix loader unpacks updates of RTX
  Remix and its content packs when the game starts, and it already checked the space first: when the new files do not
  fit, or the drive fills while it unpacks, it changes nothing and the game keeps the versions it had, so nothing is
  ever left half installed. But it said this only in its log, and the update was tried again at every start. Now a card
  at the main menu tells you how much the update needed and how much was free, that nothing was changed, and how much
  to free on which drive; restart after freeing it and the update installs.
- **And before it happens:** when your drive has less free space than the largest of your RTX packages would need to
  unpack its next update (with room for the game's own caches), a card says how much is free and how much to free. It
  has Don't show this again; a failed update is always shown.
- A first installation that does not fit still cannot be shown in the game (nothing of the package is installed yet,
  and the loader itself is not changed): the loader's report `garrysmod/data/native-loader/status.json` says it.
- Behind it ([ADR 0260](docs/decisions/0260-the-package-says-when-the-disk-is-too-full-for-updates.md)): the RTX client
  module's menu API measures the game drive (as the loader does) and each deployed package's payload folder and other
  files (from the loader's journal); the companion's new menu script `disk_space.lua` reads the loader's start-up report
  for its own refusal ("not enough free disk space ...") or a full disk while unpacking (Windows error 112 or 39). The
  cards are in the companion's six languages; `nativeloader_disk_space`, `nativeloader_disk_space_status` and
  `nativeloader_disk_space_preview need|full|low` show and explain them. `poc_session.py` gains `--menu-console` for
  commands at the main menu. Tests: `test_disk_space_notice.py` (10, new) and the client module's `test_disk_space.cpp`.

### The animation player keeps imported characters' built motions (2026-11-22)

- **A motion you built for an imported character stays built: after you resize the character, import it again, update
  the Model Hotloader or start a new session.** The Advanced MMD Animation Player names each built motion after the
  character's model, and the Model Hotloader makes a new model for a character whenever its size, its import, its
  materials or attachments, or the Hotloader itself change: every motion then had to be built again (in the user's
  game the character's model changed 102 times since 2026-11-01, sixty times for a new size alone). Now a character's
  models that share one skeleton share their built motions, and so do your expression mappings for them. Motions you
  built before this version are adopted once, the first time a map runs: models of one skeleton are joined under the
  one with the most motions. Another NPC type (citizen, Combine, player model), other expressions or a different
  skeleton still build their own, as they must.
- At another size a shared motion plays as it was built: its rotations and movement are a new build's; only the
  pelvis/spine correction keeps the size it was built at (0.16 units at most for a 20 % change of size). Clear it and
  build again for the new size if you want that exactly.
- Behind it ([ADR 0259](docs/decisions/0259-imported-characters-share-their-builds-across-carriers.md)): the new
  `sv_skeletons.lua` compares a carrier's rig manifest (its role, profile, IK chains and locks, morphs and bones
  exactly; its bones' rotations, offsets divided by its size and Reference pose within 1e-4) with the skeletons kept in
  `data/mmd_vmd_npc/built/_skeletons.dat`, and `BuiltTail` names a carrier's builds after its skeleton's build model;
  a built file records the carrier it was made on (`built_on`). Built files of the format before `_fm2` stay as they
  are. Tests: `test_motion_skeletons.py` (new), `test_motion_server.py`'s carriers test; two PoC sessions build a
  dance on an imported character and find it at 1.25 and, in a new game, 1.5 times its size, without building.

### Skills: a river-valley town and a snowbound research base remastered (2026-11-22)

- **`remix-map-pbr` learns from gm_fork and gm_boreas** (the user's request of 2026-11-22: Workshop 326332456 and
  1572373847, each with its own package, the base material allowed to be refined, OpenAI's image model for the
  colours). Both remasters live on local branches of the user's fork (`claude/gmfork-rtx` and `claude/boreas-rtx`,
  their docs `docs/GM_FORK_RTX.md` and `docs/GM_BOREAS_RTX.md`) and in the user's game; their textures derive from
  the maps' and stay local. gm_fork's town, forests, cliffs, river and roads and gm_boreas's snowfields and
  underground base have PBR materials by class (468 and 571 textures), their colours re-rendered by OpenAI where
  they stayed true to their layout (134 and 103 answers kept, 33 and 100 reused free; $12.23 and $8.32, in
  realtime), 144 and 887 Remix API lights in their lamps and at the mappers' light entities, gm_fork's street
  lamps lit at night, and the valley and the mountains of their 3D skyboxes drawn at their true scale under the
  player's sky. At 4K gm_boreas takes 29.9 ms a frame against stock's 50.4 ms (stock traces the whole map in every
  view); gm_fork cost 0.2 ms over stock's 26.0 ms on a quiet machine.
- **Fixes the skill records:** the mappers' light falloff, which flooded a hall cyan from a small indicator lamp
  and left the halls dim, is converted; lamps closed around their light get it under the lens; painted steel is no
  longer read as tinted metal; an elevator cab's glow mask over whole panels lights only the cab's lamp; distant
  painted views no longer glow white along the horizon at night; and the step that makes a re-rendered texture
  tileable no longer moves its bands (a cliff's grass edge, a road's verges, a wall's rusty top or painted
  stripe) into the middle of the wall. A check (`band_audit.py`) found such moved bands in the earlier remasters'
  builds too: gm_mallparking 9, gm_csgoagency 17, cmdr_office_summer 9, gm_stelliferous 4.
- **Two packages that stand alone**, not uploaded: `gm-fork-rtx` (3,120,100,938 bytes) and `gm-boreas-rtx`
  (3,088,066,343 bytes), every texture kept, their manifests checked with `nlctl`. Each ran on the PoC with
  nothing else and found every texture, its views within 1.7 and 1.1 of 255 of the development build's. Both are
  installed in the user's game, where gm_boreas's folder sorts first: the textures the two share show gm_boreas's
  versions on gm_fork too, their classes aligned. Ten Workshop screenshots of each map lie beside its package.
- **Seen in testing, not explained:** two GPU device losses (`VK_ERROR_DEVICE_LOST`) in about 3.5 hours of 4K
  sessions, in an idle game, with no AI stage or other game on the GPU; the skill records what was seen.

### The library window keeps up with a content pack's install without stuttering (2026-11-21)

- **With the spawn menu open on External Models while a content pack installs, the list no longer stutters each time
  new characters arrive.** The Model Hotloader's library window built its whole list again at every update of the
  library: with a library of 220 characters, a frame of 40-90 ms each time a pack's install listed new models (three to
  five times for a pack of twelve). Now only the rows of the characters an update lists are made or brought up to date:
  a new character gets a row of its own, and a character a package takes over (the same model you imported yourself)
  keeps its row with the package's name and badge, each where it belongs (favourites first, then by name), with the
  folder tree and the counts up to date and your selection left as it is. In a test with the user's library, the
  window's own work per update fell from 18-31 ms to 1-7 ms and those frames from 42-63 ms to 19-23 ms.
- Behind it ([ADR 0258](docs/decisions/0258-the-library-window-adds-rows-for-new-characters.md)): `library.Add` records
  which characters each of its updates listed (`library.added`); the window's `AddRows` makes new rows and dresses again
  the rows of characters listed again, with the code a rebuild uses (`AddRow`, `DressRow`), and places each in the
  list's display order by binary search; the folder tree relabels a package's node when only its count changed; a row
  that would have to go and any other change (a rename, a move, a deletion, a folder or search change, a full rebuild,
  translated names, a column sort) still build the list again. Tests: `test_hotloader_library_rows.py` (an update shows
  the same rows as a rebuild, also over 150 random libraries; other changes still rebuild). `pack_install_session.py`
  runs a branch's `ui.lua` too and can leave a field game another test uses running (`--keep-field-game`); its probe
  keeps the spawn menu open and lists each update of the window.

### The render guard works with ULX's ULib too (2026-11-21)

- **With ULX installed (its library ULib), the RTX package protects add-ons' drawing again.** ULib, which about
  1.4 million players have, replaces the game's hook system when it loads, as DLib does in its own way, and the
  package's render guard lost its hold on every hook: MineMod's "Default texture pack is not ready" line came back,
  screen-space effects that cannot work under RTX ran, the depth pass was asked for, and an add-on's drawing code that
  fails errored every frame instead of being contained and stopped after three failures in a row; slow drawing code was
  no longer named. All of that works again with ULib installed, and ULib and ULX keep working as before, with their
  hook priorities.
- **`nativeloader_lag_report` keeps timing every hook in games with ULib**, the guarded drawing hooks among them.
- Behind it ([ADR 0257](docs/decisions/0257-the-guard-inside-ulibs-hook-library.md), after DLib's): ULib's client
  autorun runs `module("hook")` in the hook table itself and writes its own `Call` and `Add` over the guard's, and the
  engine keeps ULib's dispatcher. The guard now works inside ULib's records: each record's function runs through the
  guard's protected call or its filter, every record ULib makes later is wrapped as ULib puts it in place, and two
  hooks of the guard's own at ULib's priorities refuse the depth pass and count the frames. `hook.Call`, `hook.Add` and
  `hook.GetTable()` stay ULib's. The lag report times what a ULib record holds. Package only. Tests:
  `test_render_guard.py` (`ulib_hooks`, `ulib_hooks_multiplayer`, with a stand-in that does what ULib's hook library
  does), `test_lag_report.py` (`ulib_guard`), and PoC sessions with the real ULib (Workshop 557962238).

### "Default texture pack is not ready" with DLib installed; the render guard works with DLib (2026-11-21)

- **"Default texture pack is not ready: resource_sampling_unsupported..." no longer shows in the middle of the screen
  when DLib is installed** (a Workshop report: the line went away only with DLib disabled). The line is MineMod's, and
  the RTX package already kept it off the screen (GitHub issue 5), but not in games with DLib (Workshop 1153306104, a
  library many add-ons need): DLib replaces the game's hook system when it loads, and the package's render guard,
  which hides that line, lost its hold on every hook added after it.
- **With DLib installed, the rest of the guard's protection of add-ons' drawing works again too:** screen-space
  effects that cannot work under RTX stay off, the depth pass stays off, an add-on's drawing code that fails is
  contained (and stopped after three failures in a row) instead of erroring every frame, and slow drawing code is
  named in `nativeloader_lag_report`. DLib keeps working as before: the guard now works inside DLib's hook system, with
  its order, priorities and disabled hooks as DLib keeps them.
- Behind it ([ADR 0256](docs/decisions/0256-the-guard-inside-dlibs-hook-library.md)): DLib's autorun removes
  `hook.Call` and `hook.Add`, where the guard stood, from the hook table. Once DLib is in charge the guard wraps DLib's
  own `hook.Reconstruct` (each callback of an event it protects runs through its protected call, the rest through its
  filter) and `hook.Call2` (the depth pass, the frame count), with one console line saying so. Package only. Tests:
  `test_render_guard.py` (the scenarios `dlib_hooks` and `dlib_hooks_multiplayer`, with a stand-in that takes the hook
  table over as DLib does).

### Content packs install several models at once, without a hitch for each (2026-11-21)

- **A freshly subscribed pack of characters installs much faster, and the game no longer stutters as each model
  arrives.** The Model Hotloader installed a pack's models one file and one model at a time, and after each model it
  rebuilt your whole library (and the library window, if open): with a library of two hundred characters, a stutter of
  a tenth of a second per model. Now several models install side by side, new models appear in the library a few at a
  time, and nothing else in the library is read again. In a test with ten characters and a library of 220, the
  install took 12 s instead of 44 s, and no frame took longer than 80 ms while it ran (before: up to 110 ms).
- Behind it ([ADR 0255](docs/decisions/0255-workshop-models-install-several-at-once.md)): `workshop.lua` keeps a few
  models in hand, streams one file at a time on the main thread (the same 4 ms a frame), lets up to three commits and up
  to four asset checks run at once (one check per six logical threads), moves a file two models share once, and tries a
  check that failed beside others again alone; `library.Add` lists installed models without a rebuild, at most every
  four seconds, their manifests decoded as each installs (`library.Prime`); the Workshop state file is written once
  for a burst. The natives run a file's commit and a model's
  asset check below normal CPU priority (`source/install-priority.patch`, rebuilt). New tools:
  `tools/qa/pack_install_session.py` with its probe (a content pack's install timed frame by frame in the PoC, against
  a library the size of yours). Tests: `test_hotloader_workshop_install.py`.

### Skills: Model Hotloader packages in Workshop mode only (2026-11-21)

- **Every Model Hotloader package is built in Workshop mode, no exceptions** (the user's rule of 2026-11-21).
  The Genshin Impact backup pack's first upload (item 3843907092) was a demo pack (`install: "user"`, to put its
  ten characters in a plain library folder). A demo pack leaves a player's own import of the same model alone,
  so on the user's machine, where all ten were imported, it installed nothing. Rebuilt in Workshop mode, it takes
  those imports over like every other pack.
- **The skills record the rule and enforce it.** `workshop-content-pack` records it with the case (pitfall 37).
  `check_pack.py` reports a package in any other mode, or with a library `folder`, as an error. `mmdhl_pack.py`
  writes, and mmd-remix-pbr's `hotloader_export.py` accepts, only Workshop packages.

### Skills: an underground parking garage remastered, OpenAI requests in realtime (2026-11-21)

- **`remix-map-pbr` learns from gm_mallparking** (the user's request of 2026-11-21: Workshop 2619660952, the
  underground parking garage of a mall, at the earlier remasters' standard). The remaster lives on a local branch
  of the user's fork (`claude/mallparking-rtx`, its doc `docs/GM_MALLPARKING_RTX.md`) and in the user's game; its
  textures derive from the map's and stay local. The garage's puddles are standing water now (near-mirror
  reflections of the lamps, from the puddle floor's own specular mask), its 220 fluorescent fixtures, 57 prison
  lamps and 16 cage bulbs carry 377 Remix API lights in the mapper's cool fluorescent white, its windows,
  storefronts and walk-through strip curtains are glass and PVC, and the mall's restroom mirrors reflect again
  (gmRTX removes them). 274 PBR replacements, 98 colours from OpenAI's image model (72 answers kept, 26 reused
  free); $4.44, sent in realtime at the user's wish rather than as a batch job. 16.8 ms median at 4K against
  stock's 18.2 ms. The skill records the inverted puddle mask and the `puddle` recipe, light levels that follow
  the fixture spacing, detail-baked sources too large for OpenAI's input, names that fool the generic class
  rules, and stock mode, which cannot bring gmRTX's lights back in the same session.
- **The remaster as one package that stands alone** (`gm-mallparking-rtx`, 3,612,924,456 bytes, every texture
  whole): built, its manifest checked with `nlctl`, and not uploaded. In the user's game 126 of its 274 hashes
  belong to remaster folders that sort first, whose versions show on this map, as the user chose for the office.
- **Ten Workshop screenshots with every map port** (the user's request of 2026-11-21). `remix-map-pbr` now ends a
  port with ten views framed for the item's page, 1920x1080 and under 1 MB each, beside the package: a lower eye
  over the wet floors, a narrower lens down the bays. gm_mallparking's ten are made.

### Disconnecting after a long session no longer crashes (2026-11-21)

- **Leaving a map or a server after a long session with lots spawned could still close the game with "Garry's Mod
  closed unexpectedly", exit 0xC0000409 (fail-fast termination).** The check added on 2026-11-19 runs before the game
  leaves its threaded rendering and found nothing wrong. Then, while the game ran its last queued render calls, one of
  them was written over, and the game called freed memory. The engine guard now also watches that run. A call
  written over is put back as the check saw it and runs. A call whose own data changed is skipped, and no call runs
  twice. The game goes on to the main menu or the next map.
- **If it ever finds one, it says what ran just before.** The console line names
  `garrysmod/data/native-loader/render-queue-check.log`, which lists each call it put back or skipped and the eight
  calls that ran before it, for the next fix.
- Behind it ([ADR 0254](docs/decisions/0254-queued-render-calls-checked-again-while-the-game-runs-them.md), extending
  ADR 0247): the field crash of 2026-11-22 failed at the same element as the one of 2026-11-19, the 660th of the list
  being recorded. The runtime's dump still held the first check's working memory: it had passed all calls, all GMod's
  own. GMod keeps those calls in the render context's own memory, never on the heap, so that element had been written
  over during the run. After its walk the check now keeps every element. For the length of
  `AllowThreading(false)` only, `CallQueued`'s per-call dispatch is rewritten in memory to call the check's step, and
  the engine's bytes go back when the call returns. `nlengineguard.run_check` and `QueueCheck()`'s new counts say how it
  went. Tests: `test_run_check.cpp` (engine-like lists, and the rewritten dispatch executed as machine code), the
  dispatch found in the installed game's `materialsystem.dll`, and PoC sessions with `queue_check_session.py` (a test
  pair queued with `-nl_queue_check_test`, and a new busy kind).

### The sky's chat line at a map's start is off by default (2026-11-21)

- **No more "[RTX] This map shows the RTX sky..." line in chat at each map's start**, unless you want it: tick
  **Say which sky shows** in RTX Remix > Sky and weather. Games that already had the line on get it off once; tick it
  again to keep it. The panel still says which sky the map shows, and the console still gets the line.
- Behind it ([ADR 0253](docs/decisions/0253-the-skys-chat-line-is-off-by-default.md)): `nativeloader_sky_message` defaults to 0, and
  `nativeloader_defaults.lua` turns a saved 1 off once (marker `sky_message_client_v1.txt`), since GMod keeps a
  setting's default in `client.vdf`. Tests: `test_companion_sky.py`.

### The weapon copy keeps third-person path tracing and stays out of your own view; imported characters' hair near spotlights (2026-11-21)

- **With the RTX fixes' weapon copy on (Pseudoweapon Enabled in the RTX fixes' settings, off by default) and a scripted
  weapon in hand (the tool gun, most add-on weapons), every third-person view lost its path tracing.** A dance's camera
  motion or another add-on's third-person camera showed the game's plain picture, the map's own sky and its baked light,
  until the view went back to first person. The copy drew the weapon once per frame before the frame began; it now sets
  up the bones it follows and draws nothing then. In the PoC a third-person frame took 4 ms without path tracing; with
  the fix 13-15 ms, path traced, the RTX sky back.
- **With the weapon copy on, nothing of you shows in your own first-person view any more.** With the tool gun in hand,
  your body copy's glasses, teeth and arms and a second tool gun in their hands were drawn in front of you. Under the
  classic settings the weapon copy drew the real weapon's textures, which nothing can hide from your view; it now always
  draws its own copies of them, made at its first draw after you change weapons, as the body copy does.
- **Imported characters' hair and clothing keep following the scene near a spotlight's beam or a sprite.** The Model
  Hotloader's scene capture asked such entities, which have no model scale, for one and stopped there for that tick,
  printing `secondary_collision.lua:111: attempt to compare nil with number`. On gm_construct the spawn's five spotlights
  did it, for example with Local player shadow on and an imported character as your own model. They now count as drawn
  at their size.
- **Behind it** ([ADR 0251](docs/decisions/0251-the-weapon-copy-draws-nothing-before-the-frame.md),
  [ADR 0252](docs/decisions/0252-the-weapon-copy-draws-only-with-its-private-textures.md)): `rtx_pseudoweapon.lua`'s `Think` called the held weapon's
  `DrawWorldModel()`; it now calls `SetupBones()` on the player and the weapon. The copy's own textures are made at its
  first draw after a weapon change, whatever the legacy `rtx_pseudoweapon_unique_hashes` says, as the body copy's are
  (ADR 0043). Tests:
  `test_pseudoweapon.py` (new) and a case for entities without a model scale in `test_hotloader_scene_visibility.py`;
  both fail on the old files. `tools/qa/shadow_copies_session.py` (new) switches the copies on and off in a PoC game, in
  first and third person, with screenshots and frame times, and names the server's entities without a model scale.

### The Advanced MMD Animation Player leaves you out of its camera shots (2026-11-21)

- **While a dance's imported camera motion plays, you no longer stand in the shot.** A new option in the tool's
  Camera tab, **Hide yourself during camera motion**, on by default, hides your body, the gun in your hand and
  anything you wear, together with your shadow, your reflections and your flashlight's light, for as long as the
  camera motion drives the view (the debug window's camera preview too). You are back the moment it ends, is stopped
  or cancelled, or you untick the option. An imported character used as your player model is hidden the same way.
- **On your screen only.** Nothing is sent to the server: in multiplayer, other players still see you. When the debug
  window's preview orbits you yourself (nothing selected), you stay in it, since you are the subject.
- The option's texts are in the panel's nine languages.
- **Behind it** ([ADR 0250](docs/decisions/0250-hide-yourself-during-camera-motion.md)): the camera hides you, what
  is parented to you, a death ragdoll and the RTX fixes' body and weapon copies only while each frame draws (from
  `RenderScene` to `PostRender`), so nothing can stay hidden between frames and the Model Hotloader never releases
  your character. The RTX fixes' flashlight has a new hook, `RTXFlashlightHidden(ply)`: a listener answering true
  keeps that player's light on but dark. Tests: `test_motion_camera.py` (new) and `test_flashlight.py`; a PoC run with
  screenshots (`mmd_player_session.py --camera`).

### Every map's own sky, its 3D skybox too, one choice away; a map's RTX version brings its own sky (2026-11-20)

- **The RTX sky stays the default, and each map's own sky is one choice away.** RTX Remix > Sky and weather has a
  new choice at the top, **This map**: Automatic, RTX sky, The map's own sky, or the sky a map's RTX version brings.
  It is remembered for that map only. "The map's own sky" now brings the map's **3D skybox** back too, path traced
  at full size: gm_construct's city and hills behind its walls, gm_flatgrass's grass to the horizon. Maps with only a
  sky picture show that picture. The old Sky choice is now **Other maps**: the sky of every map you have not chosen
  for.
- **A chat line at each map's start says which sky shows and how to switch**, in your language. For example: "This
  map shows the RTX sky. It also has a sky of its own, with a 3D skybox: type nativeloader_sky_here map in the
  console, or use RTX Remix > Sky and weather in the spawn menu." It also says when a map has no sky of its own. "Say
  which sky shows" turns it off.
- **A map's RTX version can bring its own sky, which comes before the RTX sky** (the user's choice). gm_stelliferous RTX's
  space and its chat line say so ("This map shows the sky of gm_stelliferous RTX"), and "RTX sky" under This map
  replaces it whenever you like. Changing the time or the weather on such a map still shows the RTX sky until the
  next map, as before.
- **For modders, no code needed:** a sky file, `data_static/nativeloader/sky/<map>/<id>.json` in any add-on or
  content pack. It gives the map its own skybox (which your Remix mod may replace) or another skybox by name, with a
  title, a priority, and whether it shows by default or is only offered
  ([docs/MAP_SKY.md](docs/MAP_SKY.md), [ADR 0249](docs/decisions/0249-which-sky-a-map-shows.md)). Add-ons that set
  the sky from Lua keep their hooks; `NATIVELOADER_SKY.mapSky()` says what shows.
- **Behind it:** the map's 3D skybox shows through the engine's sky pass (`r_3dsky 1`, which RTX sessions turn off),
  with the map drawn by the PAS while it shows. With the session's whole-map drawing, the pass also drew the map
  itself, magnified 16 times around the player. What the companion changes is recorded and put back when the map's
  own sky goes, or at the next map. Only 3D skyboxes at scale 16 can show (gm_stelliferous's is at 64, and the panel
  says so). The weather now belongs to the RTX sky: it adds no fog or rain to a map's own sky. Package only; tested
  under LuaJIT and in the PoC on gm_construct, gm_flatgrass, gm_moon_surface and gm_stelliferous.

### A space map keeps its own sky under your own sky setting (2026-11-20)

- **Space stays space.** A map's RTX add-on whose sky belongs to the place, such as the black space and the planet
  around a space station, now keeps that sky when "Follow the map's sun" is unticked in Sky and weather (your own
  time of day). Until now your own time and weather replaced every map add-on's sky from the map's start, which put
  a space station under a pale blue daytime sky. Changing a sky or weather setting during the session still
  replaces the map's sky until the next map, and the panel's note on such a map says so (in the six languages).
  Modern House RTX and every other map are unchanged. For add-on authors: answer the hook `NativeLoaderSkyFixed`
  with `true` from the add-on's load, besides `NativeLoaderSkyOwner`, and set the sky only while
  `NATIVELOADER_SKY.takenOver()` is false ([ADR 0248](docs/decisions/0248-a-maps-add-on-keeps-a-fixed-sky.md), the
  user's answer of 2026-11-20 for the gm_stelliferous remaster; supersedes ADR 0105 in part).

### Skills: a space station remastered, a larger map for less OpenAI usage (2026-11-20)

- **`remix-map-pbr` learns from gm_stelliferous** (the user's request of 2026-11-20: Workshop 3450250071,
  "Stelliferous", a larger map at the same standard, the OpenAI usage spent with care). The remaster lives on a
  local branch of the user's fork (`claude/stelliferous-rtx`, its doc `docs/GM_STELLIFEROUS_RTX.md`) and in the
  user's game; its textures derive from the map's and stay local. The space station is lit by 2253 Remix API
  lights on its lamps and its 2189 light entities, where stock GMod RTX left the labs, bridges and maintenance
  areas near black and ran at about 150 ms a frame (gmRTX's light updater alone took 38-42 ms); the remaster
  runs at 25 ms at the same cameras (19.6 ms median of 32, 4K, RTX 5090). It shows the map's own orbit skybox
  (black space over the planet's clouds, its faces upscaled) with the sun as an API light, instead of a blue
  daytime sky, also under the player's own sky setting ("Follow the map's sun" unticked; the entry above).
  409 PBR replacements: 138 colours from OpenAI's image model (118 answers kept, 20 reused free from the
  office and Agency remasters), clear glass where stock showed the windows as an opaque blue sheet, glow masks
  that light only a panel's lamps. The OpenAI stage cost $6.11, about $0.05 per kept texture (the office $0.06,
  Agency about $0.17). On this map the engine's own screenshot (F5) ended stock sessions launched in the
  foreground; with the remaster it worked. The skill records the screenshot crash and the window capture its
  tools use, cameras from a map's soundscapes, glow masks on any class, a station kept under its own skybox,
  and skybox brushes that the PAS respects and Remix's sky does not.
- **The remaster as one package that stands alone** (`gm-stelliferous-rtx`, 3,101,186,838 bytes, mod
  `gm_stelliferous_rtx_pack`): the full mod (5.49 GB) is over one Workshop item, so the package leaves out top
  mip levels where they show least (the map's 11 hero surfaces keep 4096); built, its manifest checked with
  `nlctl`, and not uploaded (rebuilt with the fixed sky's add-on, ADR 0248). Every texture its layers name is
  inside it; on the PoC with nothing but its files Remix read all 1385 textures and the 32 tour cameras matched
  the full build within the noise of a repeated shot (animated screens aside).

### Leaving a game or changing map no longer crashes on a render call whose object is gone (2026-11-19)

- **Typing `disconnect`, returning to the main menu or loading another map no longer ends the game with "Garry's Mod
  closed unexpectedly" (exit code 0xC0000409) when a render call left waiting refers to something already freed.**
  When you leave a game, Garry's Mod first closes the game's client side and then stops drawing on its second thread,
  running every render call still waiting. In games started right after new RTX content was installed, one of those
  calls could point at an object the game had already freed, and the game crashed (seven times in the field). The
  engine guard now looks at the waiting calls first and leaves out any whose object is gone; the rest run as before.
  Each one it leaves out is noted in `garrysmod/data/native-loader/render-queue-check.log`, with the calls around it,
  so the code that queued it can be found. The crash never happened on demand on a test install; there the guard was
  checked with a broken call queued on purpose, which it left out at a map change and at `disconnect` while the game
  went on as before.
- For developers: the engine guard wraps `IMaterialSystem::AllowThreading`. On `false` it takes the material system's
  lock (the render thread finishes its frame), walks both queued contexts' call lists and unlinks every call whose
  object's first word is not a vtable in a loaded module's read-only data with its call slot in code; found by machine
  code only where sure, Remix starts only. The freed objects came from GMod's own allocator (tier0's 64 KB blocks), not
  from the Model Hotloader's or RTX Water's calls. `nlengineguard.queue_check` and `nlengineguard.QueueCheck()` say how
  it went; the launch option `-nl_queue_check_test` and `tools/qa/queue_check_session.py` test the drop path in the
  game ([ADR 0247](docs/decisions/0247-queued-render-calls-checked-before-the-game-leaves-threaded-rendering.md)).

### Skills: CS:GO's cs_office in summer remastered, the OpenAI usage spent where it shows (2026-11-20)

- **`remix-map-pbr` learns from cmdr_office_summer** (the user's request of 2026-11-20: Workshop 3395418601,
  "[GM] Office - Summer", at Agency's standard, without wasting OpenAI usage). The remaster lives on a local
  branch of the user's fork (`claude/office-summer-rtx`, its doc `docs/CMDR_OFFICE_SUMMER_RTX.md`) and in the
  user's game; its textures derive from CS:GO's and stay local. The OpenAI stage is planned before anything is
  sent: each texture is reused from another remaster's kept answers (21 free from Agency), skipped where the
  model cannot improve it or nobody sees it (122), or sent at full or half size (146), all in one Batch API job
  at half price. 134 answers kept (92 %, against Agency's 79 %) for $7.88 in all, about 65 % less per kept
  texture than Agency's $24. The skill also records the winter map's snow left on a summer map (a concrete scan
  for a snow texture, `desnow` filling an atlas's snow from the bare metal around it), white leaf cards on
  two-sided trees that stock GMod RTX shows too, a light-distance limit that saved almost nothing (any API
  light costs about 1.3 ms at 4K; their number little), and tours and frame times that move the player to each
  camera, because the server sends props by the player's position (Agency's were timed without some). The
  remaster runs at 14.2 ms a frame where stock GMod RTX takes 11.7 ms (median of 24 cameras, 4K, RTX 5090).
- **The remaster as one package that stands alone** (`cmdr-office-summer-rtx`, 3,161,702,136 bytes, mod
  `cmdr_office_summer_rtx_pack`, every texture whole): built, checked with `nlctl` in a scratch install and not
  uploaded. As the user asked ("keep them, the gma must be standalone"), it carries every texture its map's
  materials name, including the 131 that other remasters in the user's game also replace, and needs only the
  map, the RTX package and Remix: everything its layers name is inside it, and on the PoC with nothing but its
  files the 24 tour cameras matched the development build within the noise of a repeated shot. Its mod folder
  sorts before most map mods, so its versions of those shared props show on the other maps too, as the user
  chose; the 27 it shares with Agency are the same materials. The build no longer packs an unread copy of a
  texture that two material names share, and stops unless every packed texture is named by a layer
  (`remix-map-pbr`'s testing notes, "A package alone").
- Agency's doc on the fork no longer claims parallax costs nothing: since the RTX package's review of
  2026-11-16 Lua may not set `rtx.displacement.mode`, so that column measured the remaster unchanged.

### Skills: CS:GO's Agency office tower remastered (2026-11-19)

- **`remix-map-pbr` learns from gm_csgoagency** (the user's request of 2026-11-18: an RTX Remix version of
  Workshop 1280291772, "Agency (CSGO)", every region, with each texture re-rendered by OpenAI's image model).
  The remaster lives on a local branch of the user's fork (`claude/csgoagency-rtx`, its doc
  `docs/GM_CSGOAGENCY_RTX.md`) and in the user's game; its textures derive from CS:GO's and stay local. The
  skill records what it taught (`references/lessons.md`): each albedo re-rendered by the image edit endpoint
  before PBRify and kept only when it scores true to its source (182 sent, 144 kept, about 24 US dollars; the
  endpoint takes 3840 px at most, 4096 is refused); opaque materials named like glass found by their VMTs and
  models (the user's report: the glass railings' steel, `62509E09427E88CC`, was clear glass; so were the
  mullions, a window frame and a door frame, and closed blinds were plain frosted glass); the translucent
  material's diffuse layer for frosted safety bands and wired glass; mirror-smooth opaque glass speckling the
  far city in its reflection below roughness 0.03; fixture colours from the mapper's own light entities; an
  old Workshop `.bin` decoded; stock comparisons that really switch the materials off (the `RemixConfig`
  allowlist refuses `rtx.enableReplacementMaterials`, so `mod.usda` is rewritten without its sublayers). The
  remaster runs at 18.4 ms a frame where stock GMod RTX takes 16.2 ms (median of 18 cameras, 4K, RTX 5090):
  212 real lights and the city around the tower cost about 2 ms on a map that stock already draws fast.
- **The remaster as one package** (`gm-csgoagency-rtx`, 2,081,733,981 bytes, mod `gm_csgoagency_rtx_pack`):
  the whole mod fits, so no texture is cut (the fork's `pack_mod.py` now ships a mod whole when it fits its
  budget). Built, checked with `nlctl` in a scratch install and not uploaded.

### Servers that refuse DirectX levels below 90 let RTX players in (2026-11-18)

- **You can join servers that turn away players whose DirectX level is below 90.** Such servers ask each player's game
  for `render.GetDXLevel()`, and under RTX the game answered 80, because RTX Remix needs Garry's Mod to draw without
  shaders. In multiplayer games the RTX package now answers the DirectX level the game was started at, 90, the same
  answer the game gives without RTX at those settings. This is set up before any of the server's own scripts run, so
  checks made while you join see it too. A server that reads the `mat_dxlevel` setting instead gets the same 90, and
  typing `mat_dxlevel` in the console shows 90 as before; `mat_info` still shows what the engine really runs at (80,
  no shaders), which only you can see. Nothing about how the game renders changes, and single-player answers 80 as
  before. To give servers the real answer again, type `nativeloader_multiplayer_dxlevel 0` in the console (1 turns it
  back on; the game keeps your choice). It is not hidden: any script, a server's included, can read
  `NativeLoaderDXLevel` and its `real()` level, and a server's own rules are still yours to follow. Servers that check
  `render.SupportsPixelShaders_2_0()` and similar shader checks still see what RTX really supports
  ([ADR 0246](docs/decisions/0246-the-directx-level-servers-see.md), which supersedes the decline in ADR 0133).
- **How:** the RTX client module (`gmsv_nlrtxclient_win64.dll`, a package module) runs the companion's verified
  `lua/nativeloader/prelude/*.lua` in each client realm right before the engine runs that realm's `includes/init.lua`
  (one hook in the Lua interface's `FindAndRunScript`, only where sure); the render guard runs the same file where the
  module could not. No loader change.

### Imported characters' hair and clothing no longer hit things nobody can see (2026-11-17)

- **An imported character's hair, skirt and other physics parts no longer catch on invisible things.** Other add-ons'
  hidden helpers are left out of the hair and clothing physics while they stay hidden, and collide again once they are
  drawn. The reported case was Enhanced Death Animations: each death animation plays on an invisible animated body that
  the corpse follows, and the dying character's hair and skirt bumped into it. Ragdolls and props that another add-on
  makes invisible or fully transparent, and models whose bodygroups show no mesh, are left out too. Visible props,
  ragdolls, NPCs, players, the map and the VR hands collide as before
  ([ADR 0245](docs/decisions/0245-mmd-hair-and-clothing-leave-out-what-nobody-sees.md)).

### ARC9's icons out of the load, the load's slow add-ons named, a load's files read ahead (2026-11-17)

- **Map loads no longer decode ARC9's attachment icons.** With ARC9 weapons installed, the attachment icons (about a
  thousand in a test game with 787 add-ons) are decoded the first time ARC9's menus show them instead of while a map
  loads. The server's part of a modern_house load took 8.4 s instead of 9.4 s, gm_construct's 10.7 s instead of
  12.2 s ([ADR 0240](docs/decisions/0240-arc9s-attachment-icons-decoded-when-first-drawn.md)). The first opening of an
  ARC9 menu with many icons may hitch once.
- **The end-of-load line names the add-ons that held the load in a hook, a timer or a net message**, not only the Lua
  files that ran longest ("Lua callbacks that ran longest: ..."), also in the console of each realm and in
  `data/nativeloader/load_callbacks_client.txt` and `_server.txt`
  ([ADR 0241](docs/decisions/0241-the-load-overlay-names-the-slowest-lua-callbacks.md)).
- **What a map load reads is read ahead for the next one.** The load accelerator remembers which parts of which files
  each load read (`data/nativeloader/prefetch`) and reads them ahead at low priority at the main menu and when a
  remembered map loads, so that a load after a restart of the computer finds more of its files in memory
  ([ADR 0242](docs/decisions/0242-what-a-load-reads-read-ahead-for-the-next.md)). The console says what was listed and
  what was read ahead.
- Each has a switch, all on: `nativeloader_load_accel_arc9`, `nativeloader_load_accel_callbacks`,
  `nativeloader_load_accel_prefetch`.

### RTX Remix no longer keeps two processor cores busy (2026-11-17)

- **RTX Remix no longer keeps two processor cores busy all the time.** Its two geometry workers looked for work
  without ever waiting, from a few seconds after the start to the end of the game, in the main menu too: on a computer
  with six or eight cores that took a third or a quarter of the processor from the game, its map loads and the
  graphics driver, and cost power and heat. They now sleep when no draw has come for a millisecond and wake as soon as
  one does. In the main menu they use no processor time any more (two full cores before; the whole game about 0.6 of a
  core instead of 2.6). In a map at 4K, where the game waits for the graphics card between frames, they use 40 % of a
  core each instead of 100 %, in VR 24 %; at very high frame rates, with draws coming all the time, about 91 %. Frames
  are not slower: in a 4K test on gm_construct the median frame was 2.6 % shorter and long stalls rarer, at 1280x720
  the same as before, and VR kept its frame rate on a Valve Index
  ([ADR 0243](docs/decisions/0243-the-geometry-workers-sleep-when-idle.md)).
- Runtime patch 0105 (`util_worker_idle.h`, a few lines in `util_threadpool.h`): an idle low-latency worker polls for
  1 ms after its last task, then waits on a condition variable; a draw wakes a worker only when one sleeps, and no
  wake-up is lost. The Release gate builds the runtime's own worker pool from the fork's base and the patches and
  checks that idle workers use no CPU and that a task wakes them
  (`tools/tests/test_runtime_remix_workers.py`).

### Faster map loads with many imported characters (2026-11-16)

- **Map loads are about a minute shorter in a game with many Model Hotloader characters.** In a test game with 787
  Workshop add-ons and 206 imported characters, modern_house loaded in 26-30 s instead of 92-96 s, and gm_construct
  after it in 29-31 s instead of 88-92 s. Each load had built the character library again for every character the server
  listed (94 times, 3 GB of character data decoded); it is now built once, in single-player not at all for that list,
  and each character's details and saved rig are decoded once
  ([ADR 0238](docs/decisions/0238-the-hotloaders-map-start-work-once-and-after-the-map-runs.md)).
- **The characters kept ready now load after the map is playable.** With a memory profile that keeps your most
  recently used characters ready, they are made ready one at a time once the map runs (from 5 s after it starts, one
  every 3 s) instead of during the load. Each is a brief pause, up to about 1.5 s for the largest character in the
  test. Spawning one before its turn loads it first, a second or a few, as for any other saved character. A dedicated
  server still loads them at the map's start.
- **Fewer file lookups reach the disk during a load.** The load accelerator now also answers for add-on folders that
  are links or junctions (also those whose folder no longer exists) and for the Model Hotloader's character packs: in
  the same game the lookups that went on to Windows fell from about 880,000 to 76,000 per load
  ([ADR 0239](docs/decisions/0239-the-load-accelerator-caches-links-junctions-and-character-packs.md)). The main
  menu's console line says how many of its folders are links or junctions.

### Remix's debug views from the RTX debug module again, for developers (2026-11-16)

- **Nothing changes in an ordinary game:** servers and add-ons still cannot switch Remix's debug views, captures or
  replacements, as since the security review of 2026-11-16.
- **For developers:** in a single-player game started with `-insecure` and with `sv_cheats 1`, the RTX debug module
  can set Remix's debug views and the other developer options again: `RTXDebug.Remix.SetDebugView(23, 0)` shows the
  albedo view, `RTXDebug.Remix.RestoreConfig("rtx.debugView.debugViewIdx")` puts it back, and
  `RTXDebug.Remix.SetConfig` takes any Remix option. Since the review the module had passed these through the same
  list that refuses them to every add-on, so they did nothing
  ([ADR 0237](docs/decisions/0237-developers-set-remix-options-through-the-debug-modules-developer-gate.md)).
- The debug module (0.2.2) writes them through the Remix runtime's own interface behind its developer gate; without
  that gate its message says what is needed. The Release gate now builds and runs the module's own policy tests and
  checks its source copy against its patches and record (`tools/tests/test_rtxdebug.py`); a QA probe
  (`tools/qa/debug_view_probe.lua`) checks a debug view in a test game.

### Linlong's RTX PBR: one hair colour and a stronger effect (2026-11-16)

- **Linlong's hair is one even colour under RTX.** Her hair texture paints cream, pink and orange-brown blocks on
  separate pieces of the hair, which showed as hard-edged patches wherever it twisted or lay in clumps. RTX now
  draws an evened copy in her main cream tone, with the strand detail kept
  ([ADR 0236](docs/decisions/0236-linlongs-pbr-an-evened-hair-texture-and-stronger-maps.md)).
- **Her PBR is stronger and easier to see:** the weave and canvas of her outfit stand out (its normal maps at three
  times their strength), her hair has highlights along the strands, and her hair, leaves and badge are glossier.
- The `mmd-remix-pbr` skill gains `scripts/even_albedo.py` (a sheet's colour blocks evened to one tone) and notes on
  testing a character a pack already covers in a running game.

### A window when RTX Remix is left in the game without its loader (2026-11-16)

- **If you delete the native loader (`bin\win64\winmm.dll`) while RTX Remix is still installed, a window now says
  what happened and what to do** the first time you load a map: put `winmm.dll` back (to keep RTX, or to let the loader
  remove it properly), or delete RTX Remix's folders and files by hand; it lists them from the loader's record, and
  **Copy these steps** puts them on the clipboard. Close it, or choose **Don't show this again**. Garry's Mod runs no
  add-on in its main menu without the loader, so the first map is the first place it can appear. It never appears
  while `winmm.dll` is in place ([ADR 0235](docs/decisions/0235-a-window-when-rtx-is-left-without-its-loader.md)).
- **When RTX Remix removes itself because its loader is gone, a short window now says so** (restart to finish; how to
  get RTX back), besides the chat line.
- The README's "Uninstalling" says what to do when `winmm.dll` is already gone.

### A distant RT light no longer changes your saved map-light setting (2026-11-16)

- **A distant RT light now mutes the map's sun for the session only.** It used to set the map lights' Brightness for
  directional lights (Utilities → RTX Remix - API Lights → Map) to 0 in your saved settings while it existed and put
  the old value back afterwards, so a crash in between left the map's sun dark in every later game, and any server
  could spawn one. Your setting is no longer touched. If your map's sun stayed dark after such a crash, set that
  Brightness back to 1 (or press Reset under Directional).

### The repository review of 2026-11-16: what a server or a Workshop item can reach, and crashes fixed

- **A server can no longer change your Remix settings beyond what the RTX package itself sets.** Its scripts could set
  any Remix option through the RTX fixes: a capture key that wrote a capture to disk on every frame you held Shift, a
  huge sky probe, the replacement switches, crash keys, a texture file anywhere on your drive. Now only the options the
  package's own Lua sets are taken (the sky, weather and fog, the tone curve, the game's lights, the RTX Remix tab's
  settings, the session's texture lists), and no value may name a drive, a root, a network path or a parent folder.
  Another add-on that sets other Remix options gets `false` and a console line naming the option
  ([ADR 0234](docs/decisions/0234-what-a-server-a-workshop-item-and-lua-may-reach.md)).
- **A Workshop item's Remix mod can no longer read files outside its own folder or change your settings**: a Remix
  Logic graph's option layer reads only config files in its mod's folder and sets only how the scene looks (sky,
  weather, fog, exposure, tone mapping, bloom, post effects), and a value Remix cannot read no longer ends the game
  (runtime patch 0101).
- **The welcome message can no longer crash the game, and the start-up splash shows once**, at the start, for at most
  a minute (runtime patch 0102).
- **The start-up text now lives in `rtx-remix\mods\nativeloader_ui`**, where no server's scripts can write (it was in
  `garrysmod\data\nativeloader_ui`, which they could). A copy you customised in the old folder is no longer used:
  copy it to the new folder once (runtime patch 0103).
- **VR starts only in a single-player game, as the game engine itself reports it.** A multiplayer server's scripts can
  no longer start SteamVR, type into the game's window or open the SteamVR keyboard; VR also refuses while a demo plays.
- **A multiplayer game started from the command line or the console with RTX no longer leaves cheats on for every
  player**: once it runs, the game turns `sv_cheats` off from the main menu's side, as GMod's New Game screen does
  (GMod lets no game script change it). Single-player keeps them.
- **Servers' scripts no longer see your Windows folders**: the `poster` status names `screenshots/<name>.png`, and on
  another server the Model Hotloader gives paths relative to the game or file names only. Its list of where your models
  came from (for Reload) moved from `garrysmod\data\mmd_hotloader` to `%LOCALAPPDATA%\ModelHotloader\sources`, once,
  with its entries.
- **Seamless Portals: a pasted portal with an absurd side count or size no longer hangs the server and every player**:
  3 to 100 sides, sizes up to 2048 (every tool's and map's portals keep theirs).
- **Lights can no longer be made infinite or invalid for every RTX player**: stock lights and lamps, projected textures
  and RT lights stay within the ranges of their own controls. **The six RT light tools now count against the server's
  entity limit (`sbox_maxsents`)**, and their lights have an owner and appear in cleanup and undo. The RT light editor
  keeps radii and sizes up to 2000, as its sliders show (it had cut them to 200 and 400).
- **The Sky Editor is for administrators**, spawned or pasted, and its values stay in range.
- **Advanced Material Editor with `advmat_adminonly 0`**: a player changes only entities they may use the tool on
  (their own model, other players only as an administrator, props as prop protection allows).
- **Model Hotloader on a server**: replace works one at a time and under the server's spawn limits; sizes snap to steps
  of 0.05 and masses to whole kilograms; making yourself a character waits ten seconds on a server (administrators and
  single-player do not wait); arms previews are kept only for the session, and saved rigs are trimmed to the newest 16
  for each model, role and voice; a pasted old-style character keeps only its look and place and arrives a moment later,
  under the ragdoll limit; reset works once a second and only you see its notice; the Mesh Separator puts a piece back
  in place only at its model.
- **Crashes and leaks fixed in the Model Hotloader**: a crafted cached texture no longer carries game memory into a file
  other servers can read; a crafted model manifest no longer crashes every start; a model with stacked triangles no
  longer takes gigabytes to load; an empty collision shape from another player no longer crashes the physics;
  `RegisterSourceShadow` checks its entity; file-access grants no longer hand their keys to scripts; the shared-prop
  decoder no longer writes past an array.
- **ToPBR's game-map lists read only a character's own model folder**, and **the model reload after the hardware
  skinning settings runs only when the game draws on its main thread** (at most twice a map), so a script can no longer
  crash it under multicore rendering.
- For maintainers: the maintainer's local path is gone from `rtx_agent`'s README and `check_repo.py` refuses any Windows
  account folder under `packages/`; the development publish covers the VR and load accelerator sources, stops when the
  inputs change while it builds, and uploads only a package `nlctl.exe` checked, its manifest compact and under the
  loader's 1 MiB limit. Details: [review-fixes-report.md](docs/handover/review-fixes-report.md).

### Imported game PBR says what PBR each material has; a dance's music ends with its NPC (the user's report of 2026-11-16)

- **Imported game PBR (RTX Remix tab, Rendering) now shows what PBR each material of a character has**: the Remix mod
  that supplies it and its maps (for the Model Hotloader's own character, `mmdhl_pbr_linlong` with normal, roughness
  and emission maps), an Advanced Material Editor profile, game maps by family, no PBR, or not drawn yet, with each
  material's texture hash and picture and a count for the character. The material list no longer goes blank: it
  follows the characters in the game while the page stays open (a removed character goes, a new one appears), and
  **List looked-at character** keeps the current character when you are not looking at one.
- **A dance's music now stops for good when its NPC dies or is removed.** It had kept playing silently, and an NPC
  spawned later could bring the song back in the middle.

### Mesh Separator: take a piece off a model as a prop of its own (the user's request of 2026-11-16)

- **Mesh Separator: a left click now opens the editor** for the model you aim at, and you select the piece there.
  Nothing is drawn on the model in the world any more: under RTX that highlight could cut the frame rate to a half or
  a quarter with a large selection (a citizen ragdoll's body cost about 20 ms a frame, a whole character about 50 ms).
  Right click and reload no longer do anything ([ADR 0233](docs/decisions/0233-the-mesh-separator-selects-in-its-editor.md)).
- **A new tool, Mesh Separator (Construction, beside Static Prop), takes a piece off a model and makes it a prop with
  its own physics**, such as a hairpin off a character. It works on Model Hotloader characters and on props, ragdolls
  and NPCs. Left click selects the piece you aim at and right click takes it away; the tool can also select a whole
  material part, or paint with a brush while you hold the button. Reload opens the editor: turn the model, select with a
  box or a lasso (through the model or only what you see), tick whole parts. **Detach** puts the piece in the Static
  Props library (Q → External Models → Static Props) with physics made for its shape (one hull for a compact piece, a
  detailed decomposition for a hollow one such as a ring) and places it where it was, frozen, or in the model's rest
  pose where you aim. The model itself does not change. A character's piece keeps the character's look and RTX PBR, and
  its terms of use. On a server you take pieces only off models you spawned (administrators off any), and the server can
  switch the tool off (`mmdhl_separator_enabled 0`); a new piece is placed there once an administrator shares it, as any
  imported prop ([ADR 0232](docs/decisions/0232-the-mesh-separator.md)).
- **A very small Model Hotloader prop with detailed collision is now placed** with one hull around it when the game's
  physics refuses its detailed one, instead of not being placed at all.

### Linlong with RTX PBR materials (the user's request of 2026-11-16)

- **Linlong, the character the Model Hotloader comes with, now has PBR materials under RTX.** Her outfit and hair use
  normal maps from her source game at 2048, with roughness and metalness set part by part: sage-green and white
  cotton with a woven leaf pattern, an olive waxed-canvas vest and apron, gardening gloves with a leather back, a
  laminated badge, embroidered lace, and soft petals and waxy leaves for her flowers. They come with the RTX package
  as the Remix mod `mmdhl_pbr_linlong`; there is nothing to download or switch on
  ([ADR 0231](docs/decisions/0231-linlongs-rtx-pbr-ships-with-the-model-hotloader.md)).

### ToPBR on the map's own surfaces, an end pose for dances, a gentler dance push (the user's requests of 2026-11-16)

- **ToPBR (Map and prop PBR) now converts only the map's own surfaces unless you choose more, and is marked
  experimental.** Walls, floors, ceilings, displacements and brush entities get its PBR materials; props, weapons,
  characters and effects keep their own. **Apply to** on its page (Utilities > RTX Remix > Map and prop PBR) chooses
  the map's own surfaces (the default), the map's surfaces and props, or everything it can convert (as before); a
  narrower choice removes what a wider one converted. The page, its switch and the guide say the feature is
  experimental. ToPBR stays off until you turn it on, and Imported game PBR for imported characters is unchanged.
  `rtx_topbr_scope` 0/1/2 is the console setting; `rtx_topbr_stats` shows it. A fourteenth patch of the RTX fixes'
  native module holds every conversion to the range
  ([ADR 0229](docs/decisions/0229-topbr-takes-the-maps-own-surfaces-unless-the-player-widens-it.md)).
- **A dance that ends now holds its last pose for three seconds before the dancer returns to the reference pose**
  (the Advanced MMD Animation Player), instead of snapping back at the last frame. A pause during those three seconds
  lengthens them; a looping dance never ends.
- **A dancing NPC no longer sends props flying, and a new slider sets how hard it pushes.** The Animation Player's
  Build & Playback tab has **Push strength of a dancing NPC's body (%)**: each body part now weighs what the same part
  of the character's ragdoll weighs, times this percentage (100 by default), and gives way to what is heavier; 0
  barely moves props and 500 pushes five times as hard. Before, every body part counted as immovable: a fast arm
  swing threw a paint can at about 30 m/s and broke a watermelon, where it now moves it at about 5 m/s and the melon
  stays whole. Players and NPCs are blocked the same at any value
  ([ADR 0230](docs/decisions/0230-a-dance-holds-its-last-pose-and-its-bodies-weigh-its-ragdoll.md)).

### Imported characters: no more black patches on skirts and sleeves (the user's report of 2026-11-16)

- **Under RTX, an imported character's skirt, sleeve or top no longer shows sharp black patches when the cloth swings
  or the character falls as a ragdoll.** Many MMD clothes are two layers on the same surface: the cloth seen from
  outside and an inside copy seen from under it. Where the model ties a few points of that inside copy to other bones
  than the cloth itself, or moves them with a morph the cloth does not have, a swinging skirt lifted the copy outside
  the cloth: invisible to the camera, it still blocked the light, and the cloth under it went black. The Model Hotloader
  now makes each inside copy move exactly with the cloth facing outside whenever it loads a character, so the outside
  looks as the model was made, and the inside matches it. This applies to every imported character: 68 of the 206 in
  the reporting library have such copies, and 20 had points that could come apart (Fu Xua, Furina, The Herta, Topaz,
  Robin, Silver Wolf, Firefly, Jingliu and others). Clipping between different pieces (a leg through a skirt, a skirt
  through the floor) is the physics' and shows the same without RTX.
- The four Model Hotloader natives are rebuilt from their source copy with this change (`source/backface-twins.patch`,
  [ADR 0228](docs/decisions/0228-back-face-copies-deform-with-the-layer-facing-outside.md)).

### The RTX Remix menu's newest texts translated (2026-11-15)

- **The RTX Remix menu (Alt+X) is fully translated again in Simplified and Traditional Chinese, Japanese, Korean,
  French and Russian.** The runtime update of 2026-11-14 brought 98 new menu texts that showed in English in those
  languages: the water simulation and its sludge, the dissolve of fading objects, colour inversion, the eyes' iris
  depth and limbal ring, the particles' spawn distribution and the direct lighting's sparse sampling. All 98 are
  translated now (by an agent, following each language's glossary). Runtime patch 0100; nothing else changes.

### The night sky editor (the user's request of 2026-11-15)

- **A Night sky editor in the RTX Remix tab, next to Sky and weather, sets how each part of the night sky looks.**
  The night sky image's stars, the constellations' bright stars, the Milky Way and the nebulae each have a brightness
  (1 is as drawn, 0 hides it, up to 8) and a colour (0 grey, 1 as drawn, up to 2 stronger), and the whole image has a
  brightness too. The simulated stars have a brightness, a density and a twinkle; the moon a brightness, a size, a
  glow and earthshine (a bigger moon does not light the map more: its brightness does); the shooting stars how many
  come a minute and how bright they are; and the faint glow of the night air between the stars a brightness of its
  own. "Go to night" and "Time passes" are on the page, so you can look up while you drag; "Reset the night sky" puts
  everything back. By default the night sky looks as it did.
- **The constellations' stars are a layer of their own.** They were part of the nebula picture, so they could not be
  changed apart from the nebulae; now they come out with the first stars at dusk, while the Milky Way and the nebulae
  still wait for full darkness. A part turned down to 0 also leaves video memory (the nebulae free 89.5 MB). Runtime
  patch 0099; the package carries the nebula without the constellations and the constellations' own texture.

### A crash soon after a start or at a level change, after an update of RTX content (2026-11-15)

- **The game no longer closes, rarely, a few seconds into a start or while changing level, right after the RTX
  package or an RTX map or character pack was updated.** After such an update RTX Remix loads the changed mods again
  in the background, and when it finished it rebuilt a list (the "Secrets" of the RTX Remix menu's About tab) while
  the menu's code, which runs every frame even with the menu closed, read that same list, so the game could read it
  half rebuilt and close. Remix now builds the list on its own and hands it to the menu whole (runtime patch 0098).
  Seen once in the field and once in a test, each in a start that had just deployed a new build of a map pack.

### Radeon graphics cards: the crash at the main menu and in maps (GitHub issue 12)

- **On Radeon cards the game no longer crashes ("0xC0000005") at the main menu after a minute or two, a few
  seconds into a map, or as soon as a map without RTX content starts.** To save memory on computers with less than
  32 GB of RAM or 16 GB of video memory, the RTX runtime lets go of its copy of textures the game is not using.
  When the game changed such a texture again (the main menu's background pictures every 30 seconds, text and
  pictures in a map), the runtime read it back from the graphics card with a request to resolve the texture into
  itself: invalid, ignored by NVIDIA's driver, a crash in AMD's. It now reads such a texture back directly
  (runtime patch 0097). Nothing changes on NVIDIA cards.

### The RTX Remix menu (Alt+X) with frame generation on (the user's report of 2026-11-15)

- **Alt+X shows the RTX Remix menu again with frame generation on.** Since the update that kept the crosshair
  still under DLSS frame generation (2026-11-15, runtime patch 0094), Alt+X took the mouse and keyboard from the
  game but drew no menu, and the frame counter was gone too: both were drawn into the copy of the frame that
  frame generation only reads, never into the picture on screen. They are drawn on screen again, and frame
  generation still keeps the crosshair, the HUD and now the menu in place (runtime patch 0096). With frame
  generation off nothing changes.

### The poster command under RTX (GitHub issue 3, the user's request of 2026-11-15)

- **`poster` works with RTX: a path traced screenshot several times the size of your screen.** Type `poster 2` in
  the console (or `poster 4`) and the picture is saved in `garrysmod/screenshots` as before, now path traced. It was
  broken under RTX: GMod draws a poster in tiles through off-centre views, which Remix refused, and saved the raster
  picture. RTX now renders the poster itself in tiles of the window's own size, so DLSS and the denoisers never change
  size: each tile is traced until it is clean (64 frames), the tiles overlap and are blended where they meet, and
  the console says the poster's size, then "Saved poster to ...". Hold still while it renders (the screen shows each
  tile magnified): the runtime's clock, the sky's time of day and the weather wait meanwhile, every tile keeps the
  same exposure, and vignette and motion blur are left out. At most 16 times the window and 16384 x 16384 (4 times
  a 4K screen); `poster 2 1` also keeps each tile. Moving the view, resizing the window or starting VR stops it
  ([ADR 0226](docs/decisions/0226-the-poster-command-rendered-in-tiles-by-the-runtime.md), runtime patch 0095,
  the engine guard).

### The Advanced MMD Animation Player: no hitch on each click, three new options (the user's report of 2026-11-14)

- **Selecting and assigning in the Advanced MMD Animation Player no longer stalls the game.** Every selection,
  assignment, finished build or cleared selection made the add-on fetch the details of every motion again: the
  server re-read each motion file's date and size (about 2,000 file checks for 255 motions, in one frame), sent all
  of them back, and the tool's motion list (thousands of panels) and the Motion Manager were rebuilt, twice per
  click, half a second apart. With the user's motion library in the test install a click stalled the game for
  110 to 185 ms twice at 1600x900, and 170 to 390 ms at 4K with the Motion importer tab open; now a click takes no
  frame longer than the frames around it (under 35 ms at 1600x900). A click asks only which motions are built for
  the selected character (one look at the built folder), the lists keep their rows and only update the Built column,
  and the details are fetched again only when the motion list itself changes
  ([ADR 0224](docs/decisions/0224-the-animation-player-answers-a-click-with-its-built-flags.md)).
- **Keep expressions the motion does not animate** (the tool's Build & Playback tab, off by default): a dance then
  sets only the flexes its motion animates and gives them back their earlier values when it stops; selecting a
  character and the debug window leave its other flexes as they are. Off, a dance starts from a neutral face, as
  before.
- **Dancing NPCs collide with their ragdoll's body** (Build & Playback tab, on by default): while an NPC dances, the
  main bodies of its ragdoll (an imported character's 18) follow the dance, and players, NPCs and props collide with
  them instead of the NPC's box. The dance itself and the MMD hair and clothing physics stay as they are (the Model
  Hotloader leaves these bodies out of what hair and clothing collide with).
- **The debug window has a timeline**: a slider across the window, above its buttons, from the motion's first frame
  to its last; drag it to preview any frame on the selected character. The bone and flex lists follow when you let
  go.
- The motion list is printed to the console only for `mmdvmd_list` and the Refresh motion list button, not at
  every refresh.

### Issue forms on GitHub (the user's request of 2026-11-14)

- **Reporting a problem on GitHub now asks for what it takes to fix it.** A new issue opens a bug report form: what
  happened, the steps, whether other add-ons are part of it, a screenshot or video, the RTX Remix diagnostics from
  the main menu (the Copy diagnostics button at the bottom right) and, for each kind of problem, which logs to
  attach. A feature request form sits beside it, and blank issues are left to maintainers.
  [test_issue_forms.py](tools/tests/test_issue_forms.py.md) keeps the forms valid for GitHub and the files and
  buttons they name true.

### The crosshair under frame generation, noclip and broken glass, the changelog on the Workshop (the user's requests of 2026-11-14)

- **The crosshair and the HUD stay still under DLSS Frame Generation.** In the generated frames they smeared or
  doubled while the view turned: frame generation was given only the finished frame, and it moved every pixel with
  the scene, the UI's too. The runtime now also gives it the frame as it was before any UI was drawn (NGX's
  HUD-less input), and DLSS Frame Generation keeps the crosshair, the HUD and menus where they are. Runtime patch
  0094 ([ADR 0223](docs/decisions/0223-frame-generation-gets-the-frame-before-its-ui.md)); with frame generation off
  nothing changes.
- **Flying through broken glass in noclip no longer moves it.** Since R14 the player passed through the pieces, but
  the weapon in the player's hands counted as a loose object and kicked them around. A player's weapon is never an
  object of its own now, and whatever rides on a player in noclip or spectating passes through with it
  ([debris_scene.lua](glass/addon/lua/nlglass/debris_scene.lua.md)).
- **The Workshop change notes carry the changelog.** Each update of the RTX package now lists, in full, every
  changelog entry since the previous update on the item's change notes page (the user's standard,
  [ADR 0222](docs/decisions/0222-the-workshop-change-notes-carry-the-changelog.md)). `tools/publish_workshop.py`
  posts them in Steam's markup; what one note (8000 characters) cannot hold goes up in further notes with the same
  package, and `--show-notes` previews them.

### Earlier on 2026-11-14

- Source eyes show their irises under RTX (GitHub issue 1, [ADR 0220](docs/decisions/0220-source-eyes-show-their-irises.md)):
  the package's Remix defaults turn the runtime's eye shading on (`rtx.eye.enable = True`), and the RTX fixes'
  thirteenth native patch, [eye-texgen](packages/fixes/licenses/oversized-skinning/eye-texgen/README.md), keeps the
  eye shaders' camera-space TexGen to the eye's draw, so the first EyeRefract eye of a model (Workshop player models
  such as GTA 5 Improved Models) is not left white. `$color2` and render colours, skins and painted anime eyes were
  checked and work; `$selfillum` glows with Legacy Emissive, still off by default.
- The main menu's PBR note ([ADR 0219](docs/decisions/0219-the-pbr-note-one-line-three-buttons-ten-seconds.md)):
  "Obtaining more PBR resources" and one line, with Open the collection (now through `gui.OpenURL`, which opens
  where Steam's overlay is off; the button did nothing there), Hide and Don't show again; it hides itself after ten
  seconds on screen. The "Maps without PBR" card is gone.
- The RTX Remix runtime follows NVIDIA's dxvk-remix `main` of 2026-11-14, 57 commits past RTX Remix 1.6.1 (runtime
  patch 0093, [ADR 0218](docs/decisions/0218-the-runtime-follows-upstream-dxvk-remix-main.md)): NVIDIA's eye
  shading fixes (corrupted reflections, dark eye whites, iris parallax and a limbal ring), BLAS refit, bindless,
  decal, PSR, skinning and particle fixes, RTXDI's compact reservoirs, USDG mesh packages (`usdg.dll` ships beside
  `d3d9.dll`), a water simulation and an alpha blend dissolve for faded objects. The fork's Remix API becomes
  0.1000.2: upstream's additions follow the fork's own, so the package's modules built against 0.1000.1 keep working,
  and `rtx.eye.irisDepth` gives way to upstream's `rtx.eye.irisDepthScale` and `rtx.eye.limbalRingScale`.
- The RTX flashlight adjusts its brightness to what it lights, on by default: seven traces across the beam find how
  far it lands, near hits counting most, and the light eases to the level that keeps that distance as bright as the
  normal distance (256 units), dimming within a few frames for a wall up close and brightening gently for far ones, up
  to Max Boost (8). Brightness stays the level at the normal distance; the haze is not boosted; the player's own car
  is left out; `rtx_flashlight_auto 0` is the fixed light as before. Lights > Flashlight has an Automatic Brightness
  section (switch, Strength, Normal Distance, Max Boost; Reset restores them). Works the same in VR, where the light
  follows the head ([ADR 0208](docs/decisions/0208-the-rtx-flashlights-automatic-brightness.md)).
- The dance animation player's light (MMD VMD NPC, the tool's Lighting tab) gets uniform lighting: its intensity
  follows the inverse square of its distance to the dancing character the camera frames (else the one its beam points
  at, else what it points at), so the dancer stays equally lit through a camera path's close-ups and wide shots, set at
  once across cuts; Strength, Normal distance and Max boost. Also new: aim at the character, a colour temperature, a
  rim light behind the character and four presets (Camera light, Uniform camera light, Follow spot, Stage with rim
  light). All off by default, so the light stays as it was; translated into the add-on's nine languages
  ([ADR 0209](docs/decisions/0209-the-dance-lights-uniform-lighting-and-options.md)). Both lights share one distance
  maths file, shipped in each part and checked byte-identical.

- **A note on PBR for maps in the main menu** ([ADR 0217](docs/decisions/0217-a-main-menu-note-on-pbr-for-maps.md)).
  In an RTX start a small panel at the top right of the main menu says that maps look their best with PBR materials
  and that demo PBR resources are in SheepyLord's RTX Remix collection (Workshop item 3834474695), with buttons to
  open the collection, to read what a map without PBR looks like (path traced light on colour-only textures: flat
  walls, plastic-like metal, painted shine that looks doubled) and to hide it. Never over a loading or running game;
  "Don't show the note again" keeps it away (`nativeloader_pbr_note_reset` brings it back).
- GitHub issue 6, "Gmod ToPBR stopped loading?": ToPBR's materials show again. Its publication scans the other mods
  to leave out what they cover, and since R11 it published nothing at all when it could not read every file: one
  binary USD (the RTX Remix Toolkit's meshes, common in map packs), one over 16 MiB or more than 64 MiB of text was
  enough, so `rtx-remix\mods\~gmod_topbr\textures` filled while no material showed, and Imported game PBR's maps
  vanished with them. The runtime already ranks the generated mod after every authored one (patch 0020), so the scan
  now only leaves out the hashes it can read; it runs at most every 30 s, re-reads only changed files and names the
  first file it could not read once in the console. ToPBR stays (it is the only conversion of map and prop materials;
  Imported game PBR covers imported characters): its page is now **Map and prop PBR (ToPBR)** and says so, its
  metallic switch (a no-op since R11) is gone, and turning it on converts the materials already drawn without a map
  reload. The RTX fixes' module rebuilt with its eleventh patch; package only
  ([ADR 0212](docs/decisions/0212-topbr-kept-and-publishes-past-unreadable-mods.md)).
- Automatic categorization (Utilities > RTX Remix > Auto-Categorization) is sturdier: its World Geometry switch works
  (it was never read), the map scan runs 2 ms a frame instead of stalling one, reads each VMT once and goes on past a
  material it cannot read, blended displacements are found under the names the game draws them with, the queue holds
  one entry per material and checks 64 a frame, and switches and map changes drop automatic work. A texture the
  player takes out of a category in the Remix developer menu and saves to `rtx.conf` is no longer put back every
  session (the RTX fixes' twelfth patch). Package only ([ADR 0213](docs/decisions/0213-automatic-categorization-hardened.md)).

- The load overlay no longer leaves the player at "Ready to play!" (the user's request of 2026-11-14, package only;
  branch `qol-load`). It stays after the engine's load until the game runs steadily (two seconds of the menu's frames
  without a freeze, at most two minutes), with "The map has loaded; the game is starting". A new line says in plain
  words what the main thread is doing: "RTX Remix is preparing the scene", "Running add-on scripts", "Building the
  spawn menu" or "Loading game files". The engine guard classes each sample by the module the main thread is in, or
  for a waiting thread by its nearest known caller. The Workshop's own fetching, downloading and extracting go on the
  status line. The console line now gives both parts of the wait and the main thread's busiest activities
  ([ADR 0214](docs/decisions/0214-after-ready-to-play-the-overlay-stays-until-the-game-runs.md)).
- Map loads get an estimate learned from the loads before: "about 25 s left" with a bar that the module moves by
  itself while the game is blocked. It reads "(rough estimate)" when it comes from other maps, "Taking longer than
  usual" (amber) past it, and says the load is being timed when there is no history yet. The estimate is this map's
  median of its newest five loads, scaled to today's add-on count and first-load state. A map not loaded before gets
  the machine's other maps fitted to its size. Each load is kept in `garrysmod/data/nativeloader/load_times.txt`
  (200 loads at most), which the engine guard reads and writes for the menu realm
  ([ADR 0215](docs/decisions/0215-the-loads-estimate-learned-from-the-loads-before.md)). Fifteen new messages, in all
  seven languages.
- The crash most players report, "Crash detected ... 0xC0000005" 7-35 s after start (`nvoglv64.dll+0xe622f8`): the
  Remix runtime read a new pipeline's handle after releasing its lock while DXVK's state-cache workers could reallocate
  the list it was in, and bound a freed handle. Runtime patch 0091 ports NVIDIA's upstream fix (dxvk-remix
  `c1a891bf85`, MIT): the handle is read under the lock, for compute pipelines too; a finished command list is recycled
  before its waiters wake; frame generation waits once on the swapchain image ([ADR 0216](docs/decisions/0216-the-runtimes-pipeline-handle-race-and-in-present-message-dispatch-fixed.md),
  [report](docs/handover/crash-0xc0000005-report.md)).
- When another Source game (a second Garry's Mod, SFM, Hammer) creates its device during an RTX session, GMod no longer
  handles its release/reacquire message inside the frame: runtime patch 0092 keeps the Reflex latency ping from
  dispatching sent messages inside Present (ADR 0216). `d3d9.dll` with patches 0001-0092: SHA-256 `e242dfdb...`.
- `tools/tests/test_runtime_crash_fixes.py` checks that patches 0091 and 0092 hold their fixes (ADR 0216).
- The Moon by day (the user's request of 2026-11-14): the physical sky shows the moon while the sun is up wherever its
  phase puts it, a first quarter in the afternoon, a waning moon in the morning. Its light is added to the sky in
  front of it, so the blue shows through its dark side, and by day it is as bright as the real Moon at its phase: a pale
  disc 10 to 70 % brighter than the sky around it, a crescent faint near the sun. As the sun sets it hands over to the
  night's moon, which is unchanged ([ADR 0207](docs/decisions/0207-the-moon-by-day.md), runtime patch 0090).
- Moon by day (ADR 0207), a slider under Moon in the Sky and weather panel (`nativeloader_sky_moon_day`, 1, 0-4): how
  bright the moon is by day against the real Moon; 0 hides it while the sun is up. It sends the runtime's new
  `rtx.atmosphere.daytimeMoonBrightness`, also in the Remix developer menu (Moons, Global Lighting, Daytime
  Brightness). Translated in all six languages.
- The physical sky no longer draws a moon below the horizon, where it showed through the ground's haze, except with No
  horizon; with eclipses off a moon in front of the sun now covers its disc (ADR 0207).
- `tools/sky/moon_daylight.py` rebuilds the runtime's sky and Moon offline and prints how the Moon shows against the day
  sky for a time, a phase and a weather (ADR 0207).
- VR grabbing is precise and hands-on (V8, approved by the user on 2026-11-13): a held object keeps its pose in the
  hand, comes to rest against the palm and follows the hand's movement and wrist turns with the hand's own velocity
  and spin fed forward, so turning the wrist turns it; light objects follow within millimetres while heavy ones still
  lag. Both hands can hold one object, which then sits on the line between them and rolls with both wrists, and
  neither the second grab nor letting go of one hand moves it. Held props are drawn where the hands are now, not where
  the server last had them ([ADR 0203](docs/decisions/0203-precise-vr-holds-follow-the-hand.md)).
- VR freezing (V8): pulling the trigger of a hand that holds something freezes it in place, a ragdoll's held
  bone or a whole prop, as the physgun does; gripping a frozen object and pulling the trigger frees it into the hand
  ([ADR 0204](docs/decisions/0204-the-holding-hands-trigger-freezes.md)).
- VR frame generation (V8): a Frame generation switch on the VR page keeps rendering half the headset's
  frames so SteamVR's Motion Smoothing makes the rest, or renders every frame when off; the page says whether Motion
  Smoothing is making frames, is off in SteamVR or is unavailable. Remix's DLSS frame generation stays off in VR: it only
  adds frames to the desktop window ([ADR 0205](docs/decisions/0205-frame-generation-in-vr-is-motion-smoothing.md)).
- VR test fixtures (V8): the weapons and reload drivers face their requested 180 degrees again (V4's shared adapter
  had turned the room to 0), and every scripted session clears physical mouse input before the move module can turn
  the room with it.
- VR test checks (V8, found by the first PoC runs): the reload button's delivery is read on one clock (the server's
  ran up to 75 ms behind the client's, so B seemed to arrive before its release), readiness stops at the first B
  record in the console's order, an empty gun's hold counts from when it was applied (an unloaded RPG is held from the
  session's start), the guns fixture's rocket phase runs with physical reload off (it never loads a rocket by hand),
  its left-hand melee-walk steps toward the gun hand's side, its hands-phase can no longer starts inside the hand's
  physics sphere (which bounced it out of reach), and the grab session measures the two-hand roll from a plank held
  level first. With them, V8 passed both hands' weapons and reload sections and the grab session, simulated and on the
  Index, where Motion Smoothing made frames and Frame generation off doubled Auto's target.
- GitHub issue 5: "Default texture pack is not ready: resource_sampling_unsupported:[[0,0,0],...]" no longer stays in
  the middle of the screen in RTX sessions. The line is MineMod's (a Minecraft blocks add-on): its texture pack probe
  draws with its own shader, which the render guard keeps inert under RTX, so its bake failed and the line showed on
  every map. The guard now skips that one MineMod callback while that is the failure, with one console note
  (`[nativeloader] RTX guard: hook.HUDPaint: MineMod's default texture pack cannot be baked ...`); the shader policy
  is unchanged, so MineMod itself still needs a start without RTX. Package only
  ([ADR 0210](docs/decisions/0210-an-add-ons-notice-of-the-guards-refusal-stays-off-the-screen.md)).
- RTX a removed loader left removes itself, and the package's Lua stays out of every start without RTX (a
  player's report of 2026-11-13: "the RTX Remix menu is still showing in-game, and the skybox now has a missing texture
  error" after removing the add-on; package only, [ADR 0206](docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md)).
  With `bin\win64\winmm.dll` deleted before the unsubscribe took effect, the RTX client module now runs the loader's
  own uninstall from the server realm of the next local game (an earlier RTX installation archived, files the game
  holds open moved to `native-loader\backup\in-use`), the console settings RTX sessions changed are set back, and the
  chat tells the player to restart. The companion's and the RTX fixes' autoruns return at once in any start where this
  machine's loader did not activate RTX (`NativeLoaderRTXStart()`), so off switches and leftovers no longer show the
  RTX Remix tab or run the fixes without the runtime. The fixes' debug add-on and the load accelerator no longer load their modules in such starts either. The player README's "Removing" no longer says leftover files are
  unused.
- VR true stereo (V7, approved by the user on 2026-11-13): a switch on the VR page path traces each eye with its own
  history instead of warping one centre view to both eyes, at about a quarter more GPU work (1.19 times on the
  Index, 1.28 simulated), with DLSS Ray Reconstruction and the physical sky; the page says which mode runs. Runtime patch 0089 keeps the right eye's view
  state beside the left's behind the runtime's own accessors, so no shader changes
  ([ADR 0198](docs/decisions/0198-vr-true-stereo-by-swapping-the-eyes-state.md)).
- VR quality is Auto by default (V6, approved by the user on 2026-11-13): seven steps from V1's preset down to
  a floor, moved one at a time to hold half the headset's refresh rate; a fixed step can be chosen on the VR page
  or in the headset, the render-scale slider is a ceiling that applies at once, and the page shows the step and the
  measured frame rate and GPU time. Runtime patch 0087 adds `rtxvr_SetQuality` (API 4)
  ([ADR 0199](docs/decisions/0199-vr-auto-quality-ladder.md)). Auto steps down only for frames the GPU lost: when
  frames are missed while the GPU has room it keeps the step and the page says why
  ([ADR 0200](docs/decisions/0200-vr-auto-counts-only-the-gpus-misses.md)). It judges the GPU by its work, which runtime
  patch 0088 reports without the frame's pacing waits ([ADR 0201](docs/decisions/0201-vr-auto-reads-the-gpus-work.md)).
- VR is single-player only for now: Start VR refuses multiplayer games, the listen-server host included, and the
  VR milestone V5 (body and multiplayer) is skipped at the user's request ([ADR 0197](docs/decisions/0197-vr-is-single-player-only.md)).
- VR movement: the camera no longer stops for a frame or jumps ahead when the movement buffer changes, and walking
  after a blink, respawn or pause no longer stutters for its first half second; the buffer learned from the shared
  connection is kept across those resets ([ADR 0196](docs/decisions/0196-vr-motion-keeps-the-wires-cadence.md)).
- **VR V2, V3 and V4 in the RTX package** (approved by the user on 2026-11-12 as a deliverable at this stage):
  after Start VR the headset gets hands with fingers, movement that follows the head, teleport and comfort
  settings, wrist menus and laser panels (V2); physical hands, grabbing and throwing, gravity gloves, climbing,
  Use by hand and melee (V3); weapons held in the hand and aimed along the gun, foregrips, physical reload with
  the ammunition shown on the gun, the weapon wheel, the physgun and the toolgun (V4). All of it stays off until
  Start VR. The [V4 report](docs/handover/VR-V4-report.md) lists what is still untested. The VR lines below
  record the work while it was on the branch.
- VR review restores measured weapon handles, checks their orientation, keeps small
  ladder stick deviations straight, preserves physgun push/pull while climbing, and
  keeps hand-directed noclip flight working underwater (branch-only, awaiting approval).

- VR test transactions can pin the PoC's official depot manifests when the field game's
  Steam revision differs, preserving complete stock verification through restoration.

- VR review: ladders preserve intended direction through head-sync jitter, and swimming follows the head equally with or without a gun. Camera cleanup removes only its owned token after other edits; trigger-only menu claims leave healthkit grabs available. Stock weapon holds use the model's authored hand bone (branch-only, awaiting approval).

- VR review: opening numeric settings preserves the player's exact saved value; edits still apply normally (branch-only, awaiting approval).

- VR review: stock melee uses the posed mesh's real hand-specific strike offset; independent mesh/hand-bone and barrel/emitter witnesses reject wrong placement instead of certifying product tables. Shared hook dispatch and live competing callbacks now cover ULib snapshots and restart.

- VR review: ending a control claim no longer activates a stale button/door touch; off-hand damage survives an off grip claim, explicit whole-hand ownership remains authoritative, and released grenades retain grab/release feedback without a fake grab.
- VR review: camera cleanup restores only its still-owned value and always cleans the screen; pitch-sensitive movement has a shared movement basis, and emitter fallback is world-model data.

- VR acceptance WIP: dominant-hand layout/calibration adapter groundwork is retained with pure tests; the one permitted combined-session retry hit the same pre-existing fixes-module crash, so complete acceptance and the Release gate remain pending.

- VR acceptance driver: retain exact-PID WER dumps without writing to the legacy install, classify the reviewed fixes-module render crash from the exception-context stack and allow one complete fresh-folder retry after verified restoration; unknown/repeated crashes still stop.

- VR V2 draft, awaiting the user's approval: controller-frame hands, movement and comfort settings, room-scale following, wrist menus and laser-operated panels; Q4's full acceptance stopped at a native crash and is not complete.
- VR V3 draft, awaiting the user's approval: physical contacts, grabbing/throwing, gravity gloves, ragdolls, touch Use, climbing and melee; armed-hand ownership and released-projectile grace now live in the interaction module, with the player's Keep corpses choice retained.
- VR V4 draft, awaiting the user's approval: hand-held weapons and muzzle aim, foregrips, physical reload and ammunition display, the weapon wheel, physgun and toolgun; fresh simulation integrates all modules, while complete both-hand/Index acceptance and flat parity remain pending.

- VR acceptance (branch only): check the selected physical grip separately from different rigs' wrist markers, retain their distances, and test actual armed noclip flight with both dominant hands.

- VR weapons (branch only, awaiting review): ten additional stock world models use measured grip regions, and physgun aim uses its rendered beam emitter.

- VR integration (branch only, awaiting review): noclip keeps its direction under weapon aim; armed hands respect interaction ownership, released grenades have shared hand grace, and overlapping camera overrides restore after their last user exits.

- VR Q3c verification: preserve ULib's empty hook tables across Exit/restart, detect lost camera dispatch, exclude walking velocity from held melee, suppress repeated idle overlay hides, and require sustained heavy-prop lag in acceptance.

- VR Q3b follow-up: sustain heavy-prop lag with stable mass-scaled gains, route background painted-control drags through their original callbacks, and verify functional inputs on simulation ticks with rendered-scene temporal measurements. Full simulated verification remains branch-only; controller-frame integration and Index acceptance follow C.

- VR Q3b acceptance retains >3-unit heavy-prop lag with slower stable heavy gains, requires logical overlay roles even without handles and four painted arc roles, and protects simulated functional input windows from capture I/O while retaining separate native-clock temporal checks.

- VR verification follow-up: preserve relative hand velocity for punches/gestures while physics follows world velocity; release obstructed or constrained teleport holds; report refused flat windows with a visible fallback; bound moving-hand glove queries; cancel pending overlays; isolate CalcView under ULib and refuse unknown detached hook libraries safely.

- VR branch Q3: repaint static overlay canvases when a native handle is bound or recreated; stage capture requests after paint and retain strict visible-image checks. The review fixtures verify thin-wall lifecycle protection and fresh hand tracking through paused room motion.

- VR branch review: retire hidden overlays and bound image requests; correct moving hands/throws, light-body holds, melee impulses and teleport carry; recover paused room following and stale movement; preserve borrowed menus and the player's corpse setting; cache unchanged pose resolution.

- The shared VR damage helper keeps its legacy two-argument weapon curve; bare hands explicitly select the 25-damage cap, preserving the newly merged weapon callers.

- VR test sessions reserve capture space and keep a shared unfinished-transaction marker until verified rollback; a failed preparation cannot silently become a new baseline. The integration retains full failed evidence with byte-verified NTFS compression.

- Simultaneous VR hands share the existing Use cooldown for the same player and object, preventing a toggle from immediately switching back off.

- VR movement buffers the actual coalesced server receipt cadence while keeping physical head motion immediate; climbing cancels delayed common body translation instead of multiplying a pull.

- VR client prediction also ignores its own held body through the authoritative collision bridge; UI debug rows are reused after the keyboard follow-up. Combined tests now include holding while moving and guarded native Resume/fallback key input.

- VR combined-session fixes: explicit movement/teleport traces ignore the player's own non-colliding hand bodies; the bounded overlay budget holds movement, hands, menus and keyboard together.

- VR V2/V3, branch-only integration: a dormant local-host client/server framework with validated tick poses and owned module cleanup; finger-tracked player-model hands and ghost overlays; hull-checked room walking, stick movement, turns, teleport and comfort; controller-operated sandbox/window panels; authoritative physical hands, surface/bone grabs, throws, gloves, use, climbing, melee and haptics. Native simulation and typed input support unattended tests without OpenVR. Review and whole-package acceptance remain separate from the implemented feature tasks.
- VR integration tools run all modules together, retain failed subsystem evidence, measure full-rate head/locomotion response, distinguish GPU/CPU/network quantities, compare five alternating published flat controls and exercise the real manual look in a fresh Python venv without Pillow.

- VR V2/V3 integration review: hide hands with unresolved solid starts, cap bare punches at 25 damage, reuse debug tables, identify captured overlays by role, and explain calibration restarts and session NPC ragdolls (branch-only, awaiting acceptance).
### "Loading enhancements" at every start (the user's report of 2026-11-12; package only, no loader change)

- **Faster: later starts no longer reread every replacement texture.** The box "Loading enhancements / Processing
  Materials (N processed)" is the Remix runtime loading the `rtx-remix\mods` USD mods. At every start it opened each
  DDS file their materials name twice (the headers, then the five smallest mips), about 33,000 opens for the field's
  16,700 files, and again for every further material naming the same file. Runtime patch 0086 keeps what those reads
  give per mod in `rtx-remix\cache\mod-textures` and uses an entry only while its file has the same size, write time,
  change time and file id (one folder listing per texture folder, no file opened); anything changed is read again. In
  the PoC with the user's 12 subscribed content packages (19 mods, 9,042 files) the load fell from 11.5 s to 1.4 s at
  a start with an empty file cache and from 1.8 s to 1.1 s warm, so the box (shown after 1.5 s) no longer appears there;
  the first start with the patch takes as long as before and writes the cache (7.2 MB). The textures are the same
  (every cache entry checked against its file, byte for byte).
  `rtx.initializer.modTextureCache` (default on) turns it off; deleting the folder is always safe
  ([ADR 0195](docs/decisions/0195-the-mod-loader-keeps-its-texture-reads-between-starts.md),
  [report](docs/handover/mod-load-cache-report.md)).
- `remix-dxvk.log` has an `[RTX Mod Load]` line per mod (stage, materials, textures with their USD, file and staging
  times, meshes, lights) and one for the whole load, and an `[RTX Mod Texture Cache]` line per mod (hits, misses).
- Tools: [`tools/qa/mod_load_session.py`](tools/qa/mod_load_session.py.md) times the mod load at PoC starts with the
  subscribed content deployed, `--cold` after [`purge_file_cache.py`](tools/qa/purge_file_cache.py.md) empties the
  file cache of the mods (no administrator rights); [`check_mod_texture_cache.py`](tools/qa/check_mod_texture_cache.py.md)
  checks a cache against its DDS files; `test_mod_texture_cache.py` in the gate compiles and runs the store's unit test
  from the patch.
- Seen in the field's mods: two pairs load the same content twice (`gm_brmovie_complete_rtx` and
  `gm_brmovie_complete_rtx_pack`, `blood_overhaul_rtx` and `nl_blood_overhaul_rtx`); removing one of each would
  shorten every load further. Not changed (the user's folders).

### The RTX fixes' crash on the queued render thread (found in the VR work's crash triage, 2026-11-12; package only, no loader change)

- **Fixed: removing props, gibs or other entities in view could crash the game** with no crash dialog and no dump of
  its own (instruction pointer 0; Windows Error Reporting kept the only dump). With queued rendering studiorender draws
  each model on the render thread from a copy of its draw data, and the RTX fixes' prop lighting hook called
  `GetModel()` through the entity's renderable to count the model's bones. When the main thread had already deleted
  the entity, the call ran whatever the freed memory pointed at. Four VR test crashes on 2026-11-11 and 2026-11-12 had
  that chain (return address `gmcl_RTXFixesBinary_win64.dll+0x41605b`); the published package has it too. The hook
  now takes the bone count from studiorender's own state for the draw and never reads the renderable; which models
  get hardware lighting is unchanged. The skinning hooks read an entity's model-to-world matrix only in the two
  diagnostic `r_hwskin_transform_chain` modes that use it
  ([ADR 0192](docs/decisions/0192-the-fixes-never-read-a-queued-draws-renderable.md)).
- The fixes' tenth native patch, `packages/fixes/licenses/oversized-skinning/queued-draws`, with an SDK-free
  regression (`studio_draw_policy_test.cpp`: a deleted entity's renderable is neither read nor called) that the
  Release gate compiles and runs (`tools/tests/test_queued_draws.py`); `gmcl_RTXFixesBinary_win64.dll` rebuilt with
  `tools/ci/build_modules.ps1 -Only fixes` (SHA-256 `a2f091ab...`) and imported.
- `tools/qa/queued_draws_session.py` with its probe and server script: RTX sessions on the PoC that break props and
  churn props and doors in view, and a still scene for before/after lighting captures.

### Eleven more map packs from other authors' ModDB mods (the user's request of 2026-11-13; skills only, no loader or package change)

- **Packs built, with the authors' permission the user obtained**, not uploaded: Valley View Mall RTX, Funkis RTX,
  Country Estate RTX, BigCity RTX (skurtyyskirts) and seven maps of HamzaPOPO's Map Pack RTX (Abandoned Mall,
  Alley Triste, Backrooms, Old Russian Sauna, Dark Forest, Jupiter Underground, Gold Dust), one package per map
  item ([ADR 0211](docs/decisions/0211-other-authors-map-mods-as-content-packs.md)).
- **Three of the mods never applied under the RTX package:** made with Remix's default XXH3 texture hash where the
  package keys by XXH64. Re-keyed (418 of 420, 440 of 448 and 402 of 413 materials) and fitted from 7.9-8.7 GB to
  one 3.85 GB item each without re-encoding.
- **Map Pack RTX's parallax toned down** (the user saw Abandoned Mall's ground): its materials, props and decals
  included, were 0.05-0.145 deep, which drew floors as stacked blocks and tore props; models and decals now have
  none and world materials at most 0.008, in all eight of its packs (Pool Day RTX's archive rebuilt too).
- **Pool Day RTX's hidden item 3838671223 updated** with that tuned archive at the user's request (2026-11-14,
  `gmpublish update`): its floors draw flat under RTX for whoever has the item.
- **BigCity RTX no longer looks like plastic** (the user's item 3839835474, updated 2026-11-14,
  [ADR 0221](docs/decisions/0221-bigcity-rtx-roughness-by-material-and-grain-restored.md)). The mod's PBRFusion
  roughness was PBRify's raw output, near 0.5 on everything. It is now set by material: brick and plaster
  0.74-0.95, concrete 0.68-0.94, cobbles 0.60-0.90. The painted windows of 35 facades are glossy glass, and the
  game textures' grain is back on the 92 albedos whose upscale had smoothed it. New in the
  workshop-content-pack skill: `retune_roughness.py` with its tests, step 5 of "Another author's map mod",
  pitfall 34.
- **Valley View Mall, Funkis and Country Estate RTX made again by material class** (the user's request of
  2026-11-15, [ADR 0225](docs/decisions/0225-other-authors-map-mods-get-new-maps-by-class-sized-by-the-map.md);
  built and checked in the field, not uploaded). The author's PBRify maps had been made on 4x upscales: nearly
  flat relief (the mall's floor tile 0.027 mean slope) and roughness near 0.5. Every material now has new normal,
  roughness and, on world tile, brick, stone, cobbles and ground, height maps in its map's style:
  - the mall's stone tiles, terrazzo and food-court tiles are polished and mirror the store windows and lights;
  - its stucco and brick walls have relief;
  - Funkis' forest floor and cliffs use the map's own grass and rock, upscaled 4x, instead of the author's
    dark mud scans;
  - the author's tree scattering, which made Funkis' trees glow green, is brought down to the remasters'
    0.05.

  Every texture is sized by where it shows on the map, so the main floors and walls keep 4096 within one
  3.85 GB item. New in the workshop-content-pack skill: `repbr_map_mod.py`, `map_usage.py`, per-map rules
  files (`rules/`), their tests, step 6 of "Another author's map mod" and pitfall 35. Uploaded at the
  user's request as hidden Workshop items (2026-11-15): Valley View Mall RTX 3840655317, Funkis RTX
  3840655643, Country Estate RTX 3840656009. `usd_refs.prim_spans`
  now gives each material only the inputs inside its own braces, which `retune_roughness.py` uses too.
- **workshop-content-pack skill:** "Another author's map mod (ModDB)"; `rekey_mod_hashes.py` (XXH3 to XXH64, and
  which hash a mod uses), `vtf_hash.py` (both hashes of every VTF in map items, legacy .bin, BSP pakfiles and VPKs),
  `fit_mod.py` (any mod under one item's budget, by role and upscale factor); tests; pitfalls 29-31.

### Pool Day and Safehouse ported as content packs (the user's request of 2026-11-12; skills only, no loader or package change)

- **Two map packs built from the classic install's finished Remix mods**, uploaded as hidden Workshop items at the
  user's request (Pool Day RTX 3838671223, Safehouse RTX 3838671355): `pool-day-rtx` (Pool Day RTX,
  347 MB: the `Poolday` mod with its mirror and water fixes, for `gm_new_pool_day2`) and `safehouse-rtx` (Safehouse RTX,
  2.82 GB: photoscanned textures and 13 Poly Haven models, for `gm_csgosafehouse`). Each is a Remix mod only, named after
  its map; the three Poolday folders became one mod whose sub-layers keep the classic order, after a check that no
  hash changes winner; 39 references to maps Poolday never had are blanked
  ([ADR 0191](docs/decisions/0191-classic-map-mods-ported-as-content-packs.md)). Checked in the field: Pool Day
  drew 19 of its 22 texture hashes, Safehouse 59 of 60 with its replacement models and lights.
- **workshop-content-pack skill:** the procedure "A classic install's map mod"; `port_classic_mods.py` (merge mod
  folders as the runtime ranked them, refuse a merge that changes a hash, blank dangling references); `usd_refs.py`
  (every layer and file a mod references, binary crate `.usd` layers included, without `pxr`); tests.
- **Fixed in `check_pack.py`:** the Remix Toolkit's `asset default = @@` made its reference check report nonsense, and it
  read only `mod.usda`'s direct sub-layers; it now follows every layer, nested and binary.
- **remix-map-pbr skill:** a finished map mod is ported, not remade; how the runtime picks a hash across mod folders
  (whole, first folder) and inside one (attribute by attribute), and that an empty mesh override registers nothing.

### Material colours above 1 under RTX (the user's report of 2026-11-11; package only, no loader or runtime change)

- **Fixed: a tint above 1 darkened or discoloured a surface under RTX** (`$color2` on a model, `$color` elsewhere, a
  render colour): the citizen of the report, gm_construct's tree cards (`$color2 [1.3 1.4 1.5]`, dark blue-grey
  instead of green). `shaderapidx9.dll` turns the tint into the 8-bit texture factor Remix reads with `cvttss2si` and
  its low byte, so 1.5 arrived as 0.49 and 1.3 as 0.29. The engine guard now clamps each component to at most 1
  (and at least 0) before that conversion, in Remix starts only, as the user asked ("capped at 1 wherever it exists");
  tints within [0, 1] are unchanged, flat starts are unchanged
  ([ADR 0190](docs/decisions/0190-material-colours-above-1-capped-for-remix.md)). `nlengineguard.ColourCap(false)`
  turns it off for a comparison. Tested offline with a stand-in `shaderapidx9.dll` and on the PoC.

### Unsubscribing from the RTX package (the user's report of 2026-11-11; package only, no loader change)

- **Why RTX stayed.** Steam keeps a Workshop item on a computer while any other Steam account there still subscribes
  to it ("keeping unsubscribed item" in its workshop log), and the loader installs per computer: on the user's
  computer three accounts subscribed, and RTX went only after the third unsubscribed. On a computer with one account
  the next start already removes RTX (ADR 0025). Loader 0.16.0 is unchanged: the user declined a loader release
  ([ADR 0188](docs/decisions/0188-unsubscribing-with-the-loader-already-installed.md)).
- **A notice for the unsubscribed account.** In an RTX start, the companion's menu script `unsubscribed_notice.lua`
  compares the item the package came from with the account's subscriptions and, when it is not among them, says why
  RTX stays and that it goes once no account on the computer subscribes. "Don't show this again"; translated into the
  six languages.
- **A clean uninstall.** The uninstall had left an earlier RTX installation the loader found when it first deployed
  (all of the field's 2026-11-06 RTX add-ons and binaries): files that differed were put back as originals, identical
  ones had been adopted and are never deleted, and `remixbinary`'s Lua then failed without the runtime. The RTX client
  module (`gmsv_nlrtxclient`, rebuilt) now moves such originals below `garrysmod/addons/` and `garrysmod/lua/bin/` into
  `native-loader/backup/former-rtx/<time>/` in every RTX start, and the adopted ones at the end of the session (no
  client realm left, no other game of the folder running), so the next start installs the package's own copies and an
  uninstall removes them. Nothing is deleted. Verified on the PoC with the released loader 0.16.0.
- **The field.** The 1,164 files the uninstall had put back were moved to `out\unsub\field-backup\2026-11-11\`.
- **Switched off in Steam ([ADR 0189](docs/decisions/0189-steams-per-account-switch-turns-rtx-off.md)).** Disabling
  RTX in GMod's own Addons list already removed it (GMod writes `garrysmod/cfg/addonnomount.txt`, which the loader
  reads; measured on the PoC). Steam's own per-account switch ("disabled locally") did not: GMod hides such an item but
  Steam keeps it installed. The RTX client module now reads the signed-in account's switch, writes the RTX item into
  GMod's list when it is off (the next start removes RTX), and the menu says how to turn it back on; the unsubscribed
  notice no longer appears for a switched-off item.

### VR V1: RTX in the headset (approved by the user and merged on 2026-11-10)

- **Approved and merged.** The user looked with the headset on and approved V1 on 2026-11-10; the branch `vr`
  was merged into `main` as one commit. The RTX package now carries the VR runtime, the module
  `gmcl_nlvr_win64.dll`, OpenVR and the VR page; nothing of it runs until Start VR.
- **A manual look no longer depends on screenshots.** Both of the user's looks were ended by the session tool
  a minute after it failed to take its one desktop screenshot: their terminal's Python (Miniconda) has no
  Pillow, and the tool treated the failed screenshot as a failed run. `tools/vr_session.py --look` now takes no
  screenshot and has no time limit of its own (`poc_session.py run --lua-manual`), closing the game window ends
  a look cleanly with the PoC restored, and unattended runs check for Pillow before they take a lock or touch
  the PoC (exit code 2 with the remedy). Proven with a Python that has no Pillow: 171 s in VR, 3,526 eye pairs,
  none refused or unmatched.
- **The V1 report** ([VR-V1-report.md](docs/handover/VR-V1-report.md)) with Claude's own check of the final build:
  with another game on the GPU, gm_construct ran at a steady half rate (45 frames a second at 90 Hz, 13,925 eye
  pairs, none refused, unmatched or dropped) where the idle GPU held 85, so the fixed preset has no reserve; 13
  flat launches of each runtime showed no measurable cost with VR off (10.19 against 10.12 ms, first screenshots
  equal within a path-traced picture's own noise); and the start-up crash seen in the tests is the old driver
  crash at `nvoglv64.dll+0xe622f8`, which the published runtime had in the same series and before any VR patch
  existed. `main` was merged into `vr`; the branch's decision records 0152 to 0154 are now 0156 to 0158.
- The second runtime review corrects foreground edges in the depth warp: a near-to-far search now finds the
  nearest surface seen by the centre view, with steps derived from depth texels
  ([ADR 0156](docs/decisions/0156-the-vr-warp-finds-the-nearest-visible-surface.md)). The module defers IPD
  updates to pose acquisition, and one busy camera push holds the last camera. The wrist repaints until its
  first runtime copy is acknowledged, including with rendering unqueued.
- Temporary SteamVR focus loss keeps the session and resumes output when focus returns. A first eye frame
  requires its own latched VR projection and an actual camera match, so a queued flat camera cannot become
  the first headset view ([ADR 0158](docs/decisions/0158-the-first-headset-frame-must-match-its-camera.md)).
  Allocation failures report a VR resource error; overlay observation
  stays on its render context; captures survive an untraced frame; storage images get an explicit initial
  layout transition; the preset follows DLSS support, and timing records stay bounded. SteamVR's required
  memory extension is enabled independently of the FSR DLL
  ([ADR 0157](docs/decisions/0157-steamvr-requirements-do-not-depend-on-fsr.md)).
- The final local package has renewed Index acceptance, original-scale foreground crops, renderer
  allocation/focus probes and queued/unqueued wrist checks. The report keeps the loaded-host frame rates
  separate from the earlier pacing comparison, with repeatable commands for inspecting the final package
  ([runtime review report](docs/handover/VR-V1-Q-runtime-review-report.md)). It stayed local until the approval.
- Start VR and Exit VR in the RTX tab's VR page start a local single-player or listen-host session in SteamVR
  and return to the flat game with its settings. The module and add-on stay inactive before Start; missing
  dependencies, another VR add-on and unsupported servers have an explanation on the page. This milestone
  stayed on `vr`, unpublished, until the user approved it
  ([ADR 0145](docs/decisions/0145-vr-in-the-rtx-package.md)).
- The path-traced view follows the head and becomes two eye images through a depth warp; the desktop mirrors
  the left eye and keeps its normal flat HUD. The wrist overlay shows health, armour and ammunition on the left
  controller. `nl_vr_recenter` and the page's Recentre VR button reset the standing position and play-space yaw.
  V1 uses the mouse and keyboard for movement and turning; hands, controller movement and menus are V2. One
  centre view cannot reconstruct hidden surfaces or separate eye-dependent lighting; true stereo is V7
  ([ADR 0146](docs/decisions/0146-one-centre-view-warped-to-the-eyes.md),
  [ADR 0148](docs/decisions/0148-vr-ui-through-exact-sized-overlay-targets.md)).
- Frames are paced on the render side, with predicted poses on the game thread. On gm_construct, RTX 5090,
  Index at 90 Hz and the recommended 2468 x 2740 pixels per eye, the corrected 310 s comparison improved from
  45 to 89 frames a second. Both modes had zero failed submissions; the render-paced run had zero
  dropped frames. The heavier modern_house scene reached 33 frames a second and reprojected, because both
  its CPU and GPU work exceed the native refresh budget
  ([ADR 0147](docs/decisions/0147-frame-poses-and-render-side-pacing.md)).
- VR uses scale 1, DLSS Performance with Ray Reconstruction and one to four bounces. A temporary runtime layer
  turns off frame generation, motion blur, chromatic aberration, vignette and camera shake, then restores the
  flat settings on Exit. No Remix `user.conf` is changed. Automatic quality selection remains V6
  ([ADR 0151](docs/decisions/0151-the-fixed-v1-vr-preset.md)).
- Any client script can call the module, so Lua cannot choose a DLL, manifest or arbitrary output path.
  Captures and timelines take names inside the game's VR data folder. The module answers SteamVR quit itself,
  including while single-player is paused; Start stays disabled until shutdown acknowledges completion
  ([ADR 0150](docs/decisions/0150-vr-client-lua-boundary-and-native-quit.md)).
- Developers get the pinned OpenVR SDK, a standalone probe, offline module/add-on/runtime-maths tests and
  [`tools/vr_session.py`](tools/vr_session.py.md), which records compositor counters, thread and GPU timings,
  pose scheduling and eye/mirror images in the PoC under both shared test locks. The small flat-mode Vulkan
  change and its alternating controls are recorded in
  [ADR 0149](docs/decisions/0149-steamvr-vulkan-extensions-at-device-creation.md) and
  [RESEARCH](docs/RESEARCH.md). No loader change.

### The fixes' maps leave the RTX package

- **No more gm_construct_rtx in the RTX package**
  ([ADR 0154](docs/decisions/0154-gm-construct-rtx-leaves-the-rtx-package.md), the user's request of 2026-11-10):
  the fixes' separate map gm_construct_rtx (its `.bsp`, thumbnail, `.prt`, `.vmf`, `.vmx`) and its Remix layer
  `base_mod/maps/gm_construct_rtx.usda` are out of `packages/fixes`, and `base_mod/mod.usda` no longer lists the
  layer. Next to the gm_construct RTX remaster of GMod's own map, players did not know which to use. The loader
  removes the deployed map at the next deployment.
- **gm_construct_in_flatgrass_rtx leaves too** ([ADR 0155](docs/decisions/0155-gm-construct-in-flatgrass-rtx-leaves-the-rtx-package.md),
  the user's answer "Remove it too"): the fixes' other map (its `.bsp`, `.prt`, `.vmf`, `.vmx`), whose name mixes
  the two remastered maps, is out of `packages/fixes` as well; the RTX package ships no map of its own.
- Tests: [`test_removed_content.py`](tools/tests/test_removed_content.py.md) keeps removed content out of a later
  import of a part from its source repository.

### Seamless Portals off the GetRenderMesh crash path (after the Hotloader report, 2026-11-10)

- **Portals no longer draw through `GetRenderMesh`**
  ([ADR 0153](docs/decisions/0153-no-entity-hands-gmod-a-lua-mesh-to-draw.md),
  [handover](docs/handover/portals-render-mesh-report.md)): the fixes part's Seamless Portals drew a portal's frame
  with `DrawModel` through `ENT:GetRenderMesh`, the path that crashed the game under queued rendering
  (`mat_queue_mode 2`, `studiorender.dll+0x6603b`; ADR 0152). A portal the Remix runtime does not render itself (an
  unlinked one, a pair past its portal slots, or `seamless_portals_remix 0`) now draws the same mesh under its model
  matrix with its material. A test fails on any Lua in the package whose `GetRenderMesh` returns a mesh.

### The Model Hotloader's imports (the user's report of 2026-11-10)

- **A new import no longer crashes the game when the importer shows it**
  ([ADR 0152](docs/decisions/0152-hotloader-imports-fast-by-default-and-props-drawn-without-render-meshes.md),
  [handover](docs/handover/hotloader-import-report.md)): static props were drawn through hidden client entities whose
  `GetRenderMesh` handed GMod the prop's Lua mesh, drawn with `DrawModel`, the path that faults on the material
  system's render thread under queued rendering (`mat_queue_mode 2`; `studiorender.dll+0x6603b`, the user's crash,
  0xC0000005), and the importer previews every new import at once. Static props now draw their meshes themselves
  under their model matrix, with materials of the prop's colour for tinted ones and released meshes destroyed eight
  frames late, as the glass add-on's shards do.
- **Detailed static-prop collision serves one import** (ADR 0152): CoACD's decomposition took 26-54 s for a
  1,584-triangle flower that the single hull does in 0.08 s, and it was a remembered choice, so a game where it was
  picked once (the user's) decomposed every later import. An import that starts with it sets the choice back to the
  single hull; a remembered choice goes back once; a reimport keeps a prop's own detailed collision. The option says
  "next import only" in all seven languages.
- **Every slow import stage shows a percentage** (ADR 0152): detailed collision's percentage follows CoACD's passes,
  read from its log through a pipe on the worker's standard output, and estimates its silent merge (that stage spans
  10-95 % of such an import's bar); a character's Source materials report per material and their package per byte.
  The Hotloader's natives were rebuilt from the source copy (`source/import-progress.patch`), with the add-on's hash
  records regenerated.

### R28: GitHub issue 2 (memory at a crash, lag from add-ons) and what else lags an RTX frame

- **A crashed RTX game no longer fills the memory while Windows reports it**
  ([ADR 0154](docs/decisions/0142-no-crash-snapshot-of-the-game.md), [R28](docs/handover/R28-report.md); GitHub
  issue 2 and its [diagnosis](docs/handover/issue-2-memory-report.md)): Windows Error Reporting copied the dying
  game before reporting it and charged the copy the game's whole memory again (+22 to +26 GB with a player's 654
  add-ons: the memory gauge at 97-99 %, a frozen desktop, a gmod.exe that stayed after End task). The engine guard
  module now sets `WER_FAULT_REPORTING_DISABLE_SNAPSHOT_CRASH` and `_HANG` for the game in every realm, from the
  menu's start: the same report and dump, made from the suspended process (+0.06 GB, gone in half the time). No
  loader change; the flags reach players with the Workshop item.
- **No texture preload at the end of a load in RTX sessions** (ADR 0142): `mat_forcemanagedtextureintohardware 0`
  is one of the package's session settings. Source drew one triangle with every loaded texture, and the runtime made
  a GPU image for each: 7,574 images (4.9 GB) at once with the 654 add-ons, most of them precached and never seen,
  and a peak of 11 GB of VRAM where 7 are needed.
- **Add-ons that read the screen back many times a second no longer stall the game under RTX**
  ([ADR 0143](docs/decisions/0143-read-backs-font-definitions-and-slow-render-hooks.md)): each
  `render.CapturePixels` waits one to two frames for the path tracer (20-29 ms at 82 frames a second, about 200 ms
  at 7), which is what made HyperReal FX take 67 ms of every frame in the issue. Each reader (a file and the file
  that calls it) has an allowance of eight read-backs at once, refilled at 1.25 a second; one that uses it up gets
  no more until its requests fall back or it has been quiet for five seconds, and `render.ReadPixel` is answered
  from the last picture really read by the same call (the calling line and the render target). A reader of about one sample a second, a single batch, a file
  that scans a whole image, screenshots and the package's tools are not limited; `nativeloader_guard_readbacks 1`
  allows everything.
- **A font defined again and again is made once** (ADR 0143): `surface.CreateFont` with the definition a name
  already has made the engine rebuild every font's glyph pages (twenty such calls a frame: 12 ms frames became
  29 ms). The same definition is made again only after ten seconds.
- **`nativeloader_lag_report`** (ADR 0143): a console command that times every Lua hook, every function of the
  gamemode and every net receiver of the client and of the local server for ten seconds and lists the most
  expensive ones with their add-ons; the same text is written to `garrysmod/data/nativeloader/lag_report_client.txt`
  and `lag_report_server.txt` for an issue report. It works with ULib's hook library too (a hook keeps its
  priority). The render guard also names, once, any render hook that takes 4 ms or more of every frame
  (`PreDrawViewModels` hooks are now among those it protects). The guide's Performance and memory page says so
  ("When add-ons slow the game", in the six languages).
- **The light updater draws what the runtime needs** ([ADR 0144](docs/decisions/0144-the-light-updater-draws-what-the-runtime-needs.md)):
  it drew one helper model for every map light every frame (1.1 ms on gm_construct, about 49 ms on a map with 4,606
  lights). A helper's draw sets the engine's four strongest lights where it stands, and the runtime keeps a point
  light out of view for 1000 frames but drops every other light the frame it is not set. So on a map with 256
  lights or more the updater works out once, from the map's world lights, which helpers set steady point lights
  alone, and draws those only while such a light is in view, within 450 units of the eye or of a lamp or Lua
  dynamic light, and in turns, once in 120 frames; a spot light's or a switched light's own helper, and
  any helper that may set a texture light or the sun, is drawn every frame as before. On a map with 1,126 point lights a frame went from
  39 ms to between 9 and 26 ms, depending on the view, with the same picture; on one with 1,800 texture lights as
  well (modern_house) from 38 ms to between 16 and 28 ms.
  `rtx_lightupdater_all 1` is the old behaviour (use it with the Remix free camera, which keeps no light out of
  the game's own view), `-1` the list on every map, `rtx_lightupdater_status` the counts.
- **The effect categories' lists are rebuilt only when something changed** (up to 4.7 ms of a frame every quarter
  second with thousands of observed materials).
- **What the issue's crash was** (RESEARCH, R28): the fail-fast in `engine.dll` that Windows reported is GMod's own
  crash handler failing while it writes its report's console section; the first faults are access violations in
  `studiorender.dll+0x6603b` and `shaderapidx9.dll+0xd7ff`.
- **Test installs leave the user's other subscriptions out** (the user, 2026-11-10: the PoC took long to unpack
  assets at each launch since a Workshop item was subscribed): [`poc_session.py`](tools/poc_session.py.md)
  `install` and `config` write `"allow": {"subscribed_content": false}` unless `--subscribed-content on`, so the
  loader deploys only the packages a test names. The PoC's loader had been deploying ten of the user's content
  packages (map and character packs of 1-4 GB each) at every fresh deployment.
- Tests: the render guard's `cost_safeguards` scenario, the effect categories' `quiet` scenario, the lag report's
  harness ([`test_lag_report.py`](companion/tests/test_lag_report.py.md)), a harness for the fixes' light updater
  ([`test_light_updater.py`](tools/tests/test_light_updater.py.md)) and the engine guard's `test_crash_report.cpp`.

### R27: HUD add-ons that turned the screen white

- **No white screen from HUD add-ons under RTX**
  ([ADR 0141](docs/decisions/0141-depth-only-colour-targets-and-refused-base-textures.md),
  [R27](docs/handover/R27-report.md); the user's report of 2026-11-09 with HUD Mk.2 and SYNTHETIK targets health bars):
  HUD Mk.2 draws its HUD into a full-screen render target it asks for as "depth-only" in a colour format and then
  that target over the screen. The render guard refused the target, then the materials' binding to it, so the
  composite drew their white placeholder over everything. Now a depth-only request in a colour format becomes a colour
  target with its own depth buffer (stock GMod gives these add-ons a colour target too), so HUD Mk.2 draws as designed;
  and, for any add-on, a material whose base texture the guard refuses draws nothing instead of its placeholder, and
  the name of a refused target is refused like the target. SYNTHETIK targets health bars drew correctly throughout.
  HUD Mk.2's scanlines show faintly over the whole screen under RTX (the runtime's blending in render targets);
  `hud_mk2_scanline 0` turns them off.
- Tests: the render guard's `hud_composite` scenario ([`test_render_guard.py`](tools/tests/test_render_guard.py.md)).

### Skills: the A24 Backrooms Movie map remastered

- **`remix-map-pbr` learns from gm_brmovie_complete** (the user's request of 2026-11-09: an RTX Remix
  version of Workshop 3761466972, "A24 Backrooms Movie (EVERYTHING MUST GO!)"). The remaster itself lives
  on a local branch of the user's fork (`claude/brmovie-rtx`, its doc `docs/GM_BRMOVIE_COMPLETE_RTX.md`)
  and in the user's game; its textures derive from the map's and stay local (the authors ask to be
  contacted before a port or redistribution). The skill records it and what it taught
  (`references/lessons.md`): gmRTX's solid-colour fix gives each solid-colour material its own texture,
  so mirrors and 42 other textures needed live hashes; a store's "off" lights sharing the lit texture
  get a tag material per entity; following a map's light switches from the server; pole lights hung
  under their heads; the 3D skybox drawn at its true scale (16 x its offset from the sky camera, props at
  `modelscale` x 16, displacements decoded, the skybox's copy of the playable area left out); the AI
  stage and a game on one GPU losing the device. With PAS visibility and API lights on the fixtures the
  map runs at 13.4 ms a frame where stock GMod RTX takes 79.2 ms (median of 32 cameras, 4K, RTX 5090).
- **The remaster as one package under 4 GB** (the user's request of 2026-11-09). The fork's `pack_mod.py`
  fits the 8.7 GB mod into 3.92 GB by leaving out top mip levels (no second encode): the surfaces covering
  0.2 % of the map or more keep 4096, normal maps keep their albedo's size, props are sized by their
  model's bounding box and never fall below the game's own texture. The package (`gm-brmovie-complete-rtx`,
  3,923,816,786 bytes) deploys its mod as `gm_brmovie_complete_rtx_pack`, apart from the full build, which
  it would otherwise take over; it is built, checked in the game and not uploaded. The skill records when to
  keep what shows instead of `fit_map_mod.py`'s placement-ranked tiers.
- **No "You have enabled r_3dsky" dialog on gm_brmovie_complete:** the map's own `lua_run` switched the 3D
  skybox on as it spawned, which the RTX fixes answer with a warning; the remaster's add-on now replaces that
  code before the entity spawns (`EntityKeyValue`). The skill records how to find and stop such map commands.

### R26: the sky without a horizon

- **No horizon, for maps that float in the sky or in space** ([ADR 0139](docs/decisions/0139-the-sky-without-a-horizon.md);
  the user's request): a checkbox under Sky in the RTX Remix tab's Sky and weather panel
  (`nativeloader_sky_no_horizon`, off by default). The physical sky was a planet's: wherever a map let
  the camera see below the horizon, it showed an even haze in the ground's place, without clouds or
  stars, under a sharp horizon line. With No horizon the sky goes on below the horizon: its colours are
  the mirror image of the sky above, it has clouds and high clouds (the antipode's, so they are not a
  reflection), the sun's glow and halos stay around the sun, and the stars, the galaxy and the moon
  show in every direction. The sun still sets: below the horizon it is night. Reflections and indirect
  light see the same sky. The setting reaches a map add-on's own sky too, without taking it over. The
  runtime's option `rtx.atmosphere.noHorizon` (patch 0041; the dev menu's No Horizon under Atmosphere)
  changes nothing while off; on, the clouds are also marched below the horizon (at 3840x2160, 0.5 ms
  more in clear weather, 1.2-1.8 ms partly cloudy, up to 3.2 ms overcast). The guide's Sky and weather
  picture shows the new checkbox; the texts are in the six languages.

### R26: faster map loads

- **The load accelerator** ([ADR 0140](docs/decisions/0140-the-load-accelerator.md),
  [R26](docs/handover/R26-report.md); the user's load speed-up request of 2026-11-09): a new package part,
  `load-accelerator` (`fs_accel/`: `gmcl_`/`gmsv_nlfsaccel_win64.dll` and the add-on `nlloadaccel`), in RTX starts. It
  answers two things GMod's file system is slow at with hundreds of add-ons from memory: a lookup of a file that is
  not in a loose add-on folder (import hooks on `filesystem_stdio.dll` answer from directory listings; GMod tried every
  folder on disk for every lookup, a missed open twice), and `file.Find(pattern, <add-on title>)` (from an index of
  GMod's add-on table, where GMod walked every file of every add-on for each search: Extended Spawnmenu's 2,263
  searches froze the game for about 5 s after each map). Positive lookups still reach the disk, so edited files show;
  a folder that changes stops being cached. In the PoC with 774 subscriptions a warm RTX load of gm_construct went
  from 26.2 s to 17.2 s between the server's first Lua and a responsive game (the load itself 18.8 s to 12.6 s by the
  overlay's measure). The companion's menu script `load_accel.lua` installs it at menu start,
  and the load overlay's status line counts the lookups answered. A start that ended before a map had loaded with the
  hooks leaves them out once (the module's own marker in `data/nativeloader`). Off: `nativeloader_load_accel 0` (in a
  game; the client keeps it for the menu realm as `data/nativeloader/load_accel_off.txt`); checks:
  `nativeloader_load_accel_verify 1`. **Not in starts without RTX:** the loader leaves the RTX package's
  add-on folders out of those (ADR 0013) and GMod never mounts the package's archive, so nothing of the package runs
  there; that needs a loader change, which the package-only answer leaves out (reported).
- **No spawn-menu rebuild on every start** (the bundled bullet-break simulator, and the user's Workshop item
  3789611737 as 0.19.16, which every start mounts, RTX or not): its settings-layout migration rebuilds the menu only in
  a running game (a Lua refresh).
- Tests: `nl_fs_accel_tests` (CTest: the path rules, the cache against Windows' own answers, the hooks, the watcher,
  the start-up marker, the index on a table laid out as GMod's) and
  [`test_load_accel.py`](tools/tests/test_load_accel.py.md) (20 scenarios of the add-on's and the menu script's Lua).

### After R25: Endfield NPC, weapon and item maps; game emission maps glow

- **Imported game characters' emission maps glow** ([ADR 0138](docs/decisions/0138-imported-game-emission-glows.md);
  the user's choice): ToPBR converted a game family's `_E` map (Arknights: Endfield, Silver Palace) but never enabled
  emission, and the RTX runtime gives a material with emission off none, so weapon runes, tech lines and lights stayed
  dark. An imported game material with an emission map is now written with `enable_emission = 1` at its fixed
  intensity 1: the parts the game lights (a median 0.6 % of an Endfield sheet) are bright by day and glow at night.
  World conversion keeps its emission off. Nothing converts again; the next session's published layer carries the
  flag. The fixes' ninth native patch (`packages/fixes/licenses/oversized-skinning/game-emission`),
  `gmcl_RTXFixesBinary_win64.dll` rebuilt; [`test_game_emission.py`](tools/tests/test_game_emission.py.md) checks its
  files and the writer in the Release gate, and the fixes' native `to_pbr_test.cpp` fails without the patch.
- **Imported Arknights: Endfield NPCs, weapons and items get their game PBR automatically**
  ([ADR 0137](docs/decisions/0137-endfield-npc-weapon-and-item-maps.md)): ToPBR's matcher took the Endfield layout
  only for `T_actor_*` sheets, so `T_npc_major_*` (NPCs, the unmasked Endministrators), `T_wpn_misc_*` (Laevatain's
  sword and other weapons) and `T_item_widget_*` sheets, with the same `_N`/`_HN`, `_P` and `_E` maps, got none
  unless the player chose their maps in the Imported game PBR panel. Outside `t_actor_` a `t_` family is now Endfield
  when a `_P` map lies under its `t_<word>_` prefix (its own, or a sibling's for faces and bodies, which ship only
  `_N`), after the Silver, `t_actor_` and WuWa rules; it pairs by its exact name or by hand, never by UV evidence
  alone, so R12's UV matching is unchanged. Measured on 41 Endfield models: the 17 sheets that abstained with maps
  pair by name and convert to the bytes of the same maps chosen by hand; across R12's corpus of every game nothing
  else changes. The conversion recipe is unchanged, so no cached map converts again. The fixes' eighth native patch
  (`packages/fixes/licenses/oversized-skinning/endfield-maps`), `gmcl_RTXFixesBinary_win64.dll` rebuilt with
  `tools/ci/build_modules.ps1`; the regression runs in the Release gate
  ([`test_endfield_maps.py`](tools/tests/test_endfield_maps.py.md)).

### Skills: rpai's offline hash prediction

- **`rpai` predicts the hashes the game uses again** (`skills/mmd-remix-pbr`, `remixhash.py`). It took the
  hash function from the game root's `rtx.conf` alone, but in the native loader's install
  `rtx.useObsoleteHashOnTextureUpload = True` comes from the RTX package's classic defaults, which the loader
  lists in `DXVK_CONFIG_FILE` (`native-loader\remix\dxvk-1.conf`): from 2026-10-29 every prediction was XXH3,
  and none of the 191 live hashes recorded since matched one. It now decides the option as the runtime
  does: `user.conf`, the Remix Config files, the DXVK Config files (the first listed file that holds it wins),
  then Remix's default; the lists come from the loader's `status.json` of its latest RTX start, else the
  deployed package in its journal, and each conf is read as the runtime's parser reads it. `hashes` prints
  the function and the file and line that decided it. One hash is predicted per texture (BGRA with the
  alpha flag, BGR0 without, raw blocks for DXT), both functions' only when the option cannot be told
  offline: this reproduces 251 of the 264 live hashes rpai recorded whose VTF the field still has, and 3 of
  3 ToPBR recorded; the 13 misses predate the runtime's zeroed pad byte. Tests:
  [`test_remix_hash_prediction.py`](tools/tests/test_remix_hash_prediction.py.md) (15 tests; two recorded
  live hashes reproduced from VTFs the test writes).

### R25

- **ARC9's magnified scopes are path traced** ([ADR 0136](docs/decisions/0136-arc9-scopes-path-traced.md),
  [R25](docs/handover/R25-report.md); the user's items 2 and 3): ARC9 drew a scope's picture as a second view of the
  world in a render target and put it on the lens through screen-space shaders RTX cannot run, so the lens showed the
  error material and nothing was magnified. Under RTX the RTX fixes' ARC9 patch now draws the lens with a render target
  of its own that the RTX runtime treats as a raytraced render target: rays that hit the lens go on from the scope's
  camera with ARC9's field of view, so the view through the scope is path traced, and one empty triangle a frame gives
  the runtime that camera (no second view of the world is drawn). The lens copy's texture coordinates are its place on
  the screen as ARC9 maps its picture, so the magnification is ARC9's (cheap sights such as collimators show ARC9's
  view 1:1, as ARC9 does); the reticle is drawn over the lens where ARC9 would have drawn it. A lens nobody looks
  through is black, as in ARC9. Off: `rtx_patcher_arc9_scopes 0`; state: `rtx_patcher_arc9_scope_status`. The target's
  hash joins the RTX runtime's user layer from the first magnified scope of a session (saving the RTX settings then
  writes it to `user.conf`; harmless).
- **ARC9's gun is path traced** (the user's item 2): the RTX runtime finishes a frame's path-traced image at its first
  2D draw or read of the back buffer and rasterizes what follows. ARC9 copied the screen just before its view model in
  every frame (for its sight blur, `arc9_fx_adsblur_bleeding`, on by default), drew a full-screen 2D background or blur
  quad there in its customization view and with its blur options, and copied the screen again before its translucent
  parts: the gun, the hands and the accessories were rasterized, unlit by the scene. Those draws and copies are skipped
  in RTX sessions (the customization view loses its darkened background), and the screen is read once after the view
  models instead, so ARC9's HUD (partly drawn in perspective) and its own scope picture stay rasterized over the image,
  as before. ARC9's holosights (a screen read) and the view model's lens flares (2D), which ARC9 draws inside each of
  the view model's two passes a frame, are drawn after the view models too.
- **No black copy of the scope over the real one** (the user's item 2): ARC9's sight blur drew the scope again every
  frame, black with a white lens, into a mask target the render guard leaves inert, so the copy went into the image.
  ARC9's sight blur and its mask are skipped in RTX sessions.
- **A spawn-menu icon no longer stays on the screen** (the user's item 1,
  `companion/.../autorun/client/nativeloader_dragdrop.lua`): GMod ends a drag only when the dragged panel gets the mouse
  release (its own "no button held" check is commented out), so an icon held while the spawn menu closed was painted
  at the cursor for the rest of the session (the user's "M249 SAW" card). The companion ends such a drag once no cursor
  is visible, or once its panel has been hidden for two frames with the button up.
- Tests: [`test_arc9_scope.py`](tools/tests/test_arc9_scope.py.md) (20 scenarios: the scope's view, targets, lens copy
  and reticle, the black lens, cheap sights, scopes in the weapon's own view model, the skipped 2D draws, screen reads
  and blur, the translucent pass, the read after the view models and before ARC9's own scope picture, holosights and
  flares after the view models, the gun's front
  from the view model's attachment points, parts ARC9 has not placed, the off switch, no runtime, a failing camera
  draw, the hash override) and [`test_stuck_drag.py`](tools/tests/test_stuck_drag.py.md)
  (10 scenarios).

### After R24: the two Astra map companions on the native loader

- **A map's Astra RTX companion converts into a native-loader content pack**
  (`skills/workshop-content-pack/scripts/astra_companion.py`, the user's request of 2026-11-09 to migrate the
  public Workshop items Cathedral of Mercury RTX, 3797839157, and the Korolevskiy Theater's PBR resources,
  3803057911, and optimise them). Both were made in September for the RTXLauncher route: the Astra startup
  loader (a `d3d9.dll` proxy the legacy migration removes) unpacked their Remix mod from `data_static` and a
  bridge module published it, so under the native loader their Lua waited for `AstraRTXBridge` and no material
  or light loaded. The converter writes each mod as it was published (every payload checked against
  `startup.json`'s SHA-256) and a new add-on: one runtime (`astra_companion/runtime.lua`) with the map's
  profile (`astra_companion/<map>.json`: the old Lua's tone curve, haze, tints, categories and switched-off
  raster effects, as data). The runtime creates the Blender scene's Remix lights, scopes the Remix options to
  the map and puts them back, keeps the map's sky and haze against the companion's physical sky and weather
  (`NativeLoaderSkyOwner`, `NativeLoaderRemixFogOverride`) but leaves the sun to a player who chose their own
  sky, keeps Light2RTX from adding the map's `light_environment` as a second sun, and neutralises the vanilla
  bake's `$color`/`$color2` on the replaced materials. The ToPBR glass and water conversions of the old
  Cathedral runtime are left out (since R19 a map add-on cannot switch ToPBR on); RTX Water takes the pool.
- **Performance**: no per-frame Lua (the old Cathedral runtime deep-copied its whole status in two `Think`
  hooks: 0.6 ms and 750 KB of garbage per frame in LuaJIT); the PNG fallback atlases left out; the Theater's
  189 BC7 roughness and metallic maps re-encoded as BC4 (Remix reads one channel; 236 MiB less on disk and in
  video memory, every mip of 16 px or more within 36 dB PSNR of the BC7, 24 detail-heavy maps kept as BC7).
  Cathedral of Mercury 3.38 GB to 2.21 GB, the Korolevskiy Theater 1.75 GB to 1.10 GB. On the PoC both
  deployed with every light and option, and all 176 and 144 materials uploaded with hashes the mod replaces;
  the Cathedral's nave ran at 68.9 fps (median 14.3 ms) with the remaster against 73.7 fps (13.7 ms) with the
  RTX package alone, at 1280 x 720. Both public items were updated with these builds on 2026-11-09 (the
  user's go-ahead): `gm-cathedral-of-mercury-rtx` `+2b73d976` and `gm-korolevskiy-theater-rtx` `+a377ad1c`.
- `check_pack.py` checks a `mod.usda` that holds its material overrides itself (a converted companion's).
- **Fixed: a lavender sheet under the Korolevskiy Theater's stage** (the user's report from the field game,
  2026-11-09). The map's mesh has no ground beside and under the stage, and its BSP is only a skybox box
  around the mesh, so a camera there saw the skybox, a uniform navy that Remix lights as sky. A profile's new
  `shell` closes such a map: the runtime draws a box between the mesh and the skybox (24 triangles, one
  `PostDrawOpaqueRenderables` draw a frame) in a dark matte material the add-on ships
  (`materials/<addon>/shell.vtf`, `.vmt`). The theater's is 64 units outside its mesh, sRGB 20 20 22. The
  converter can now take a folder for `--gma` and copy the mod from an earlier conversion (`--mod-from`), since
  the Workshop update had replaced Steam's copy of the companion. Item 3803057911 updated with
  `gm-korolevskiy-theater-rtx` `+494cf32b` (only the add-on changed; the mod is byte-identical).

### Skills: the lestnicha3 remaster

- **`remix-map-pbr` updated from the lestnicha3 remaster** (Workshop map 3756151906, the user's request of
  2026-11-08; the remaster itself is on the fork's local branch `claude/lestnicha3-rtx`): gmRTX marks every world
  and BSP-prop texture DECAL_STATIC, so Remix applies material tints live and a baked tint applies twice; a tint
  above 1 is fixed by taking that texture out of the category; `$detail` passes are invisible under gmRTX and are
  baked, except strong grains, which the upscaler turns into blobs and which come back from CC0 scans; CC0
  photoscans replace low-resolution ground and painted plants (`plant_atlas.py`, with a dandelion clock drawn as
  seeds and parachutes on a sphere); thin-opaque foliage needs a green scattering albedo (a grey one made backlit
  grass lavender); a model's lip floating over the floor leaves a slot the path tracer shows as a dark line, closed
  by fillets the addon draws (`gen_skirts.py`); a mod under about 1 GB is preloaded; outdoor maps get the 3D skybox
  off, a haze sun for the volumetrics, night lights by the sun's elevation, and follow the native loader's sky when
  it drives the time of day; frame times taken while another program uses the GPU count only as same-session
  ratios (other programs never block a test). The
  skill's description, workflow, standards, troubleshooting, lessons, pipeline and testing references say how,
  with the measurements.
- **lestnicha3 RTX uploaded as the hidden Workshop item 3840675944** at the user's request (2026-11-16 UTC): the
  content package `lestnicha3-rtx` (the add-on and the Remix mod, 649 MB), built from the field install's copy
  after the fork worktree was removed, checked with `nlctl` and `check_pack.py` and in the PoC game. New pitfall 36
  in the workshop-content-pack skill: a PoC whose `config.json` allows a local archive that no longer exists keeps
  its old deployment and never deploys the pack under test.

### After R24: a map remaster too big for one Workshop item

- **A remaster's Remix mod is split by map and fitted under each item's size**
  (`skills/workshop-content-pack/scripts/fit_map_mod.py`, the user's request of 2026-11-09 to put the
  Backrooms remaster on the Workshop in two items of at most 4 GB): the first part takes everything its map
  draws and the Lua add-on, a later part only what its own map alone uses. Nothing is re-encoded: a cut
  texture is the remaster's own next mip (the DDS files hold full chains), constant BC4/BC5 maps keep a 16 px
  tail, identical files are stored once, and the cuts go in a fixed order of what shows least (roughness,
  metal and height maps to half their albedo, models to twice their source size, the largest world textures
  that cover least of the map to 2048, then normals), each on the least important textures first. The
  Backrooms' `gm_br_rtx` (14.25 GB, 3,712 files) became two packages of 3.85 GB: `gm-br-complex-rtx` (the
  add-on for both maps and the 540 materials gm_br_complex draws) and `gm-br-pitfalls-rtx` (the 587 materials
  only gm_br_pitfalls draws). Merging maps into one texture's channels was measured and dropped: 92 of the 94
  metallic maps and 26 other maps were exact constants (now 22 tails of 16 px), and the remaining
  single-channel maps are already BC4 at half a byte per texel, so packing would save little and need a
  runtime change; leaving out top mips needs none. The parts' mods are named `gm_br_rtx_complex` and
  `gm_br_rtx_pitfalls`, so a subscription never takes over (ADR 0035) a full local build named `gm_br_rtx`.
  On the PoC at 16 cameras (32 views), the packages differed from the full mod by a median 0.94 of 255 (wide)
  and 0.81 (zoomed 3x) against 0.78 and 0.68 between two sessions of the full mod, and kept a median 99.3% of
  its fine detail; the cistern lost the most (92.6%).
- `check_pack.py` accepts a map remaster's root `materials.usda`, whose references are `./textures/...`
  (it knew only the character layers' `../textures/...`).

### R24

- **The multiplayer notice moved into the add-on, as Lua; the loader's own is turned off**
  ([ADR 0133](docs/decisions/0133-the-multiplayer-notice-in-the-companion.md), [R24](docs/handover/R24-report.md); the
  user's item 1): the RTX client module (`gmsv_nlrtxclient_win64.dll`, a package module the menu already loads in RTX
  starts) runs the companion's verified `lua/nativeloader/menu/*.lua` once in the menu realm, where Workshop add-ons'
  Lua never runs. The notice before the server browser is one of them (`multiplayer_notice.lua`): its text is
  editable there (translations in `companion/i18n`), the user's new wording in all seven languages, "Don't show this
  again" a green button of its own. An earlier "Don't show this again" carries over, and the notice of loaders
  0.15.0-0.16.0 is turned off. `nativeloader_multiplayer_notice` shows it, `nativeloader_multiplayer_notice_reset`
  brings it back. No loader change; the unreleased loader branch `r23-loader-mp-notice` is superseded. Making
  servers believe the game runs at a higher DirectX level was declined (it would hide the client from a server's
  own rule).
- **ARC9 view models: stickers and gun screens draw, the DirectX warning is gone**
  ([ADR 0135](docs/decisions/0135-view-model-materials-and-arc9.md); item 2): under RTX a client-side model's
  sub-materials never reached the image, so ARC9's stickers drew their missing default material (a white plate
  z-fighting with the receiver) and its gun screen charms (kill counter, clock) a black screen. The fixes' new ARC9
  patch draws those parts with their materials, the companion redraws the live screens as 2D after upscaling (like
  the toolgun's), and ARC9's DirectX check answers "fine" in RTX sessions (RTX runs Source at DirectX level 80; the
  warning's advice does not apply).
- **View model and attachment materials go through the material pipeline** (same ADR): a weapon's view model is one
  entity whose model changes with every switch, and weapon bases' attachments are client-side models, so the map-load
  sweep never saw them; they now get the Lua fixers and the auto-categorisation (decal, emissive, particle) twice a
  second as they appear. The decal test also reads `MATERIAL_VAR_DECAL` from `$flags` (model decals such as stickers
  keep it there).
- **What a map load is doing** ([ADR 0134](docs/decisions/0134-what-a-map-load-is-doing.md); item 3): a small window of
  the engine guard module's own, over the game's, shows during a map load the time so far, the stock status, the Lua
  file running and the game file being read (sampled from the main thread four times a second), and keeps updating
  while the game's own loading screen cannot (the Lua start). At the end the console names the Lua files that ran
  longest. The engine guard now loads at menu start (its guard is in place before any map). `nativeloader_load_overlay
  0` turns it off.
- **Load time measured** (R24 report): with the user's 772 subscriptions mounted, the load itself takes about 43 s
  in an RTX start and 29 s without RTX in the PoC, mostly Lua and file lookups across the mounted add-ons on the main
  thread (ARC9 about a tenth, this package about a twentieth).
- **`tools/poc_session.py` no longer waits on Windows' stale "hung" verdict** (R24 report): after the Workshop remount
  of an RTX start, Windows kept calling the unfocused game window hung for about 340 s while it answered messages at
  once, and the driver held its map command that long (the game was not waiting). A "hung" verdict is now confirmed
  with a `WM_NULL` (2 s limit); in the same PoC start the map came at 83.8 s instead of about 416 s.
- **The R24 review's findings fixed** (R24 report): the engine guard and the RTX client module recognize the menu by
  the engine's own menu Lua state, not the `MENU_DLL` global any Lua can set (a server's Lua could otherwise have
  written into the load overlay, or a listen server's add-on ended the RTX client's catalog), and only the `gmsv_`
  engine guard has the overlay's functions; the notice draws Russian, Chinese, Japanese and Korean (its fonts were not
  `extended`) and never swallows a server-browser click; the ARC9 patch draws stickers and screens only where ARC9
  draws its parts (no floating stickers at distant players or in preset icons, no double charms); the screen provider
  works whichever loads first and a failing one leaves the toolgun screen on; the overlay's race, leak, UTF-8 cut and
  per-paint bitmap; the view-model pass's sub-material range. The load overlay keeps a single-player game's heading,
  "Loading <map>", to the end (it turned into "Joining My Garry's Mod Server"). The menu realm cannot see the
  companion's `nativeloader_language` (a client convar), so the companion keeps a copy of it for the menu in
  `data/nativeloader_companion/language.txt`, which the notice and the overlay read, and they load their translations
  through `RunString` (the menu realm has no `CompileString`); `nativeloader_multiplayer_notice_status` prints the
  notice's state and language.
- **Lua's file and material calls measured per script** (R24 report): about 4 s on the server and 6 s on the client
  of a load with 772 add-ons, led by Extended Spawnmenu (3.5 s of `file.Find`) and ARC9's attachments (about 2.5 s);
  this package's largest 0.4 s. The engine loads on one thread, so no module can spread it over cores; no speed-up
  was built.

### R23

- **ARC9 no longer stops RTX starts at "Starting Lua"; an engine guard cuts material fallback cycles**
  ([ADR 0130](docs/decisions/0130-an-engine-guard-for-lua-start-up.md), [R23](docs/handover/R23-report.md); the
  user's items 6 and 7): [ARC9] Gunsmith Reloaded's `particle/warp5_explosion` names itself as its DirectX 8
  fallback; RTX sessions take that block, and `materialsystem.dll` reloaded the material forever. A new package
  module (`gmcl_`/`gmsv_nlengineguard_win64.dll`, this repository's `engine_guard/`, shipped in the fixes part)
  detours the one call in that loop that reads `$fallbackmaterial` and answers "none" for a fallback that is the
  material itself or that would close a cycle. The companion loads it before the add-ons' autoruns in RTX
  starts (`!!!!nativeloader_engine_guard.lua`), and the early view loads it on remote servers. PoC: the published
  package hung at Lua with ARC9 for 300 s; this build loads the map in 95 s. TFA Base (fetched by the game's
  Workshop download) has no material fallbacks and starts with and without the guard. No loader change.
- **A start-up watchdog names a stuck add-on** (same ADR): from the module's load until the realm's
  `Initialize` (at the latest 150 s after the gamemode loaded), it samples the main thread's committed stack;
  after 90 s on the same Lua file it writes `garrysmod/data/native-loader/startup-stall.json` and shows one
  message naming the file, in the player's language from the companion's own catalog (no other Lua can set its
  text); the next start shows a 30-second notice that names the add-on to disable. Reviewed independently; the
  review's findings are fixed and an end-to-end test runs the real detour on a stand-in `materialsystem.dll`.
- **Wuthering Waves characters get their game's roughness and metalness**
  ([ADR 0131](docs/decisions/0131-wuthering-waves-roughness-and-metalness.md); R23 item 1): their `_N` map is the
  game's Normal_Roughness_Metallic map (alpha roughness, blue metalness, now used, metal from 0.55); a family
  without its own `_ID`/`_HM` mask (Chisa's coat, Shorekeeper's `Ahpla`) is recognised by its character and
  pairs by name. Seventh native patch of the fixes (`packages/fixes/licenses/oversized-skinning/wuwa-maps`),
  `gmcl_RTXFixesBinary_win64.dll` rebuilt; cached game maps convert again once.
- **A progress notice while imported characters' PBR converts**
  ([ADR 0132](docs/decisions/0132-progress-while-imported-pbr-converts.md); item 3): a top-right notice with a bar ("3
  of 8") and then that they are ready; only for conversions longer than 1.5 s. The top-right notice is now
  one shared companion module (`nativeloader/notice.lua`).
- **The Advanced Material Editor keeps the material being edited between Material and Source / VMT**
  (item 4): Derma reports the old tab while a tab change is announced, so neither direction carried it over.
- **`package_fixes.py --lua-bin`** packages this repository's other modules (the engine guard).
- **The agent skills are up to date and keep model names plain** (item 5; `skills/`): character PBR, map PBR and
  Workshop content packs rewritten as agent instructions with R11-R23's facts (content packs only from
  subscriptions, imported game PBR first, mod precedence, preloads, memory profiles, eye whites); a recorded
  model name is the character's own name only, refused by the packing scripts when it carries a game, version,
  author or rating tag (`model_names.py`, 20 tests). The user's installed copy of `mmd-remix-pbr` had moved on
  (new presets and tools since 2026-11-03): merged into the repository copy, account paths as `%USERPROFILE%`.

### R22

- **Released as v0.16.0** (2026-11-07): the GitHub release
  ([v0.16.0](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v0.16.0)) carries loader 0.16.0,
  built by the loader workflow (run 42352977098); the package's record of the newest released loader now names
  it, so players on an older loader are reminded to update. The package workflow (run 42353686736) built the
  package for the release commit `aa58b22`; it is on item 3829070317 as 0.0.0-dev.20261107081527+f94badbc
  (`publish_workshop.py --from-ci`).
- **A loading window while the first start unpacks the package (loader 0.16.0)**
  ([ADR 0128](docs/decisions/0128-a-loading-window-while-start-up-unpacks.md), [R22](docs/handover/R22-report.md);
  the user's item 52.1): the bootstrap unpacks the RTX package at the game's entry point, before Garry's
  Mod opens a window, and the first start after installing or updating it took about a minute (7.3 GB in
  the PoC) with nothing on screen, so players closed the game. A window now says what is happening, in the
  game's language: preparing RTX Remix, keep the game running; unpacking files with a progress bar (done of
  total, percent), then putting files in place and starting the game. It stays until the game's own
  window appears. It shows only for an unpack of at least 64 MiB or a start-up longer than 3 s, never for
  an ordinary start; never takes keyboard focus; `NATIVE_LOADER_LOADING_WINDOW=0` turns it off. The
  deployer reports its phase and the bytes it unpacks (`deploy::Options::progress`). The loader's own
  windows now follow Steam's language for the game when `gmod_language` is unset.
- **The upscaling and frame generation hint also shows at the top right**
  ([ADR 0129](docs/decisions/0129-the-upscaling-hint-also-at-the-top-right.md); the user's item 52.2): besides
  the sandbox hint, the same advice shows in a notice like the Model Hotloader's, for 15 seconds, scaled for
  4K and placed below another notice in that corner. The notice is not a sandbox hint: `cl_showhints 0`
  (set in the user's own game, which therefore showed no advice) hides only the sandbox hint; the RTX tab's
  checkbox turns both off.

### R21

- **After R21: the 4K GPU timeout during a map load, investigated and closed** ([R21-C](docs/handover/R21-C-report.md)):
  the user's "stuck" fresh-install map load was a GPU timeout and driver reset (nvlddmkm 153, WER code
  141) followed by Remix's GPU-crash prompt, which held the loading screen. Five counted 3840x2160 PoC
  starts gave one more timeout, before any ray-traced frame of the map; Aftermath wrote no dump. The
  user closed the task as not reproducible; the cause is not established and nothing shipped changed.
  New: `tools/aftermath_decode.py`, which decodes an Aftermath GPU crash dump with the runtime's library.
- **Blood Overhaul's resources ship in the package, by permission** ([ADR 0124](docs/decisions/0124-blood-overhaul-resources-by-permission.md),
  [R21-A](docs/handover/R21-A-report.md); the user reported the author's permission on 2026-11-06 and
  asked for them to be packaged and published): the `blood-overhaul-rtx` part adds Crunchy's textures,
  the stock-name decal files as the user's own add-on ships them (blood1..8, yblood1..6 and subrects,
  stains, flesh, alien flesh, antlion impacts) and all PBR made from them: 179 DDS maps, 186 material
  entries in both hash kinds. The engine's own blood now looks like Blood Overhaul with wet PBR; the
  mixer draws 26 shapes (the eight originals first) in red, yellow, green and worker blood; colour
  schemes reach the engine's blood materials as the original add-on did, and the master switch restores
  what it changed (packaged textures stay until the package is removed). Credits and a shipped notice
  name Crunchy (Workshop 2683396098); those resources stay the author's, outside the MIT licence.
  Crunchy's own subscription is no longer needed. 160 new Git LFS objects (51.36 MiB); the package
  grows by about 226.6 MB.
- **No Model Hotloader warning about the game's build** ([ADR 0125](docs/decisions/0125-hotloader-game-build-findings-are-diagnostics.md),
  [R21-B](docs/handover/R21-B-report.md); the user's decision to assume the Hotloader keeps working
  across GMod updates): the package's install check keeps game-build findings for diagnostics and one
  console line per realm, with no banner, notice or Dismiss, for build 26439081 and later builds. The
  natives, their guards and every other warning are unchanged.
- **Fixed during review**: restoring blood materials by texture object left the engine's own decals
  missing under RTX (now by name), a material reached through two Lua objects was restored from the
  wrong baseline, and enabled scheme changes are back on R20's paint-only path.

### After R20: the part folders' READMEs keep the release on the Workshop item

- **A commit of only `packages/README.md` or a part folder's `README.md` no longer replaces a release
  on the Workshop item** ([ADR 0127](docs/decisions/0127-part-folder-readmes-keep-the-release.md)).
  `tools/publish_workshop.py`'s release hold (review R19, M1) compared all of `packages/` with the
  release commit, so such a commit ended it, and the next commit, merge or push of `main` built the
  package here and uploaded it over the GitHub-built release, a full download for every subscriber.
  The hold and the check for uncommitted inputs now leave those READMEs out
  (`:(exclude)packages/README.md`, `:(exclude,glob)packages/*/README.md`): no packager reads them.
  Every other file under `packages/` still counts, READMEs deeper in a part and `licenses/` included,
  and the fingerprint is unchanged. The script also removes the variables that change how git reads
  pathspecs (`GIT_LITERAL_PATHSPECS` and three more), and a test fails if a part's index, a part in
  `workshop.json` or a packager ever reads one of those READMEs.

### After R20: a record of what this repository's own modules were built from

- **`tools\check_repo.py` catches a stale build of the modules this repository compiles itself**
  ([ADR 0126](docs/decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)), as it
  has the runtime's since R3: each `tools/ci/pins.json` `repository_builds` entry (the RTX client module
  in `fixes/modules`, the glass module in `glass/bin`) declares its `sources` and records in `packaged`
  the SHA-256 of the stored copy and of each source; the check fails while a source differs (naming it)
  or `files.json` lists another copy. R20 open item: the client module stored since R4 had rejected R6's
  `remix.performance_tier` in every local package until R20-Q.
- **`tools/ci/repo_builds.py`** (`status`, `refresh`): builds the Release preset, refuses a build that
  read a file of the repository outside the module's sources (Ninja's inputs and header log; a test
  checks the declarations against this checkout's build too), compares the build with the stored copy
  apart from what every MSVC link changes (time stamps, the PDB's GUID and path, anonymous-namespace
  names), imports it with `inputs.py` only when it is another image, and writes the record.
- **Both stored modules are current and were kept**: builds of `a5a3ff1` in folders as long as the ones
  they were linked in are the same images, so nothing was imported, no Git LFS object was added and the
  Workshop item's content did not change.

### R20

- **The user's report of 2026-11-06, items 44-51; loader 0.15.0** ([plan](docs/handover/R20-plan.md),
  [report](docs/handover/R20-report.md)): particle and decal add-ons such as Physics Blood display
  correctly under RTX; a startup hint when upscaling or frame generation is off, from the runtime's live
  state; a reminder to update an outdated loader (in the main menu from loader 0.15.0, in game before
  it) and a warning before the server browser; Dynamic Toolgun Screen and Blood Overhaul RTX in the
  package with realistic blood impacts and their settings in the RTX tab; time passes by default with a
  20-minute day; no `cam.End underflow` when saving a dupe. The entries below give the details.
- **Released as v0.15.0** (2026-11-06): the GitHub release
  ([v0.15.0](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v0.15.0)) carries loader
  0.15.0, built by the loader workflow (run 42255754495); the package's record of the newest released
  loader (`companion/nativeloader/resource/loader-release.json`) now names it, so players on an older
  loader are reminded to update. The package GitHub's workflow built for the release commit
  `e94aba0` (run 42265333187) is on item 3829070317 as 0.0.0-dev.20261106182636+169e5e26. The field
  check ([R20-F](docs/handover/R20-F-report.md)) passed every item in the user's game at 3840x2160,
  with the in-game reminder on loader 0.14.0, then the field was updated to the release's loader 0.15.0.
- **A lit toolgun display at night (R20-T)**, found by the field check of the published package
  ([R20-F](docs/handover/R20-F-report.md)): the companion's screen material now disables depth, so
  its redraw always enters the raster HUD, including when it draws before other HUD elements. It
  keeps the live screen's original colours and backlight instead of receiving world lighting and
  DLSS smearing. The bug predates R20 (loader 0.14.0 shows it too). No screen add-on or runtime
  binary is changed ([report](docs/handover/R20-T-report.md), with 4K noon/night evidence).

- **Refresh the packaged native client bootstrap (R20-Q).** The old R4 DLL rejected current
  performance-tier settings in the menu realm. The current-source build accepts the loader's
  config and verified payload, preserving the existing source allowlist and catalog policy.

- **Merged QA stopped at a native readback defect (R20-Q).** Unrelated animated sky settings
  repeatedly invalidate patch 0040's upscaling readiness. The refreshed stock PoC passes dupe,
  Physics Blood/combat and sky checks; full effect/hint/menu/screen/4K sign-off awaits the runtime follow-up
  ([report](docs/handover/R20-Q-report.md)). No runtime binary changed in Q.

- **Loader 0.15.0: update reminders and a multiplayer entry warning** (R20-A, items 46 and 50).
  The RTX package records the newest published loader separately from development builds. The menu
  reminds once per start, with download instructions and a per-version ignore; older loaders get
  the companion's scaled in-game reminder. Only the runtime owner's journal-verified record counts.
  The server browser first explains server rules/kick or ban risks, PBR map resources, uncertain
  performance/stability and the player's responsibility; Continue/Back and permanent dismissal work
  in the main and pause menus. Release record remains 0.14.0 until 0.15.0 is published.
- **Steady upscaling readback while the sky advances (R20-E follow-up).** Only upscaling/preset/FG
  dependencies invalidate readiness. Continuous sky/weather/effect edits no longer starve the
  startup hint; genuine pending settings and failed convergence remain unready. Regressions cover
  continuous writes between reads ([ADR 0123 amendment](docs/decisions/0123-live-upscaling-readback.md)).

- **Live upscaling readback for the startup hint (R20-E).** The fixes' native module adds
  `RemixConfig.GetUpscalingState()`, with atomic effective settings and selected-device capability
  flags from runtime patch 0040 after presets/callbacks resolve. Old runtimes return `nil` safely.
  The runtime patch awaits the combined integration import; a hash-pinned pending-patch record keeps
  source changes separate from unchanged shipped DLL provenance ([ADR 0123](docs/decisions/0123-live-upscaling-readback.md)).
- **A running sky day by default** (R20-B, item 49): Time passes starts on, with a whole day in
  20 real minutes. A saved pair still at the old off/30-minute defaults migrates once; changed pairs
  and later player choices stay. Panel help and guide text match, in all six translations.
- **Startup upscaling advice prepared** (R20-B, item 45): a translated opt-out beside Frame
  generation, separate capability-aware sandbox hints, and a once-per-game marker across maps.
  The packaged native API has no live option getter, so the consumer safely remains silent until
  the documented live snapshot is supplied ([ADR 0117](docs/decisions/0117-startup-upscaling-hint-and-sky-defaults.md)).
  The first-run guide and other menus defer its decision until the map is visible; closing a menu
  reads the current settings, so advice cannot be left behind that window or queued before an edit.
- **Readable dupe thumbnails:** suppressed-lighting raster previews use a bounded, restored unlit
  base-map override, with stable cache identities and late-helper handling, so saved props show
  their textures as well as saving without the camera underflow. Complex thumbnails remain a
  flat approximation; world materials and dupe data are unchanged.

- **Native effect rendering:** offscreen alpha canvases keep their native blend/write operations,
  premultiplied transmission filters no longer draw opaque black backgrounds, and changing effect
  alpha avoids static opacity micromaps. Camera tracking distinguishes native 2D, 3D, 3D2D and
  orthographic scopes ([ADR 0122](docs/decisions/0122-raster-canvases-keep-their-native-draws.md));
  the rebuilt runtime also corrects the compiled project fallback link.

- **Automatic Source effect categories:** particles, decals and blended effect meshes receive
  session-only Remix tags from their ordinary Lua APIs and already drawn material metadata,
  preserving effect color/opacity without rewriting saved categories
  ([ADR 0121](docs/decisions/0121-source-effect-categories-for-the-session.md)).

- **Dupe camera tracking:** the RTX guard observes `cam.End` as well as `End2D` and `End3D`,
  so the stock dupe icon's repeated cameras no longer exhaust its tracked stack. Composite 3D2D
  cameras reject incomplete closers ([ADR 0120](docs/decisions/0120-camera-closers-share-the-guards-stack.md)).
- Authored opacity materials keep the new blood droplets and mist coloured under path tracing,
  with a small scene-adaptive fill; physical world stains retain their wet, non-emissive PBR.

- Bundle Dynamic Toolgun Screen (all thirteen languages) and the owned Blood Overhaul RTX patterns,
  colour schemes and wet PBR maps; settings live in the RTX tab and coexist with standalone copies.
  Crunchy's original/derived textures are excluded; the new patterns disclose AI generation.
- Add directional blood impacts with brief mist, ballistic droplets and small collision stains,
  stock blood colours/custom schemes, amount controls and hard particle/stain budgets. Off restores
  the engine's original impact. No new networking, shared particle overrides or native trust changes.

- **The repository is now https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix** (renamed by the user
  from `-Gmod-Workshop-RTX-Remix`, now public): every link in the docs, the startup messages, the main
  menu's project link, the Workshop page and the package indexes' origins points at the new name
  (206 links). Runtime patch 0034 also carries the renamed link of patch 0012's
  compiled-in fallback text. Plan of the round: [R20-plan.md](docs/handover/R20-plan.md).

### R19

- **The pre-release review's findings fixed; release v0.14.0 with loader 0.14.0** (the user's request;
  [review](docs/handover/R19-review.md), [plan](docs/handover/R19-plan.md),
  [report](docs/handover/R19-report.md)). Codex reviewed the release in eleven parts, independent Claude
  verifiers checked each finding against the code, and every real finding was fixed by seven parallel
  parts:
  - **Content packages come only from subscribed Workshop items**
    ([ADR 0111](docs/decisions/0111-content-packages-only-from-subscribed-items.md)). The loader deployed a
    content package from every Workshop item Steam had installed, and any multiplayer server can make the
    game download an item without a subscription (`steamworks.DownloadUGC`). Now only an item an account
    on this computer subscribed to (Steam's `subscribedby`) is deployed, and a content package an older
    loader deployed from such a download is removed at the next start, like an unsubscribe. A missing or
    unreadable Steam record adds nothing and removes nothing. Allowlisted items are unchanged.
  - **A texture file in a Remix mod can no longer corrupt the game's memory** (runtime patch 0033). Both
    of the runtime's DDS readers check a file's mip count (at most 16, and what its size allows), sides,
    layers, faces and data size against the file before reading it; the fallback reads DDS only and
    refuses short files. The material editor's bridge checks a DDS the same way.
  - **A server's Lua can no longer make the RTX fixes write outside the game or contact another computer**
    ([ADR 0112](docs/decisions/0112-fixes-lua-apis-stay-in-the-game-and-follow-the-player.md)). ToPBR's
    output folder stays inside `~gmod_topbr\textures`; texture, VMT and model paths, Remix material and
    light textures, RTX Water's materials and the Remix options that name files must stay in the game's
    folders. A network path (`\\host\share`) made Windows offer the player's login to that host. ToPBR
    and imported game maps work only while the player's `rtx_topbr_enabled` and `rtx_topbr_game_maps` are
    on. The material editor's bridge refuses network, device and drive-relative texture paths before it
    touches the disk, and answers alike for a file outside the game whether it exists or not.
  - **The dance tool works on yourself only** (Character Motion Importer). A player could select another
    player, which hid them and locked their movement until they died. Now only an admin may select, pose,
    build on or dance another player; Force Reset and death unfreeze or show only a player the add-on froze
    or hid; "stop all" stops your own NPC dances; a leaver's dances stop.
  - **A release stays on the Workshop.** After a release uploaded from GitHub (`publish_workshop.py
    --from-ci`), the next commit on `main` no longer uploads a development build over it while the
    packaging inputs are the release's, and `--from-ci` fails when the package workflow has no run for the
    commit.
  - **The RTX guard installs only in an RTX session.** An RTX start holds
    `garrysmod/data/native-loader/rtx-session.txt` until the game exits, so a later start with
    `-nonativeloader` no longer installs the guard from the previous session's report. The player README
    says that `"remix": {"enabled": false}` is the way to play without RTX.
  - Smaller fixes:
    - **Loader:**
      - a file an uninstall left in `backup/originals` no longer blocks every later deployment;
      - uninstall keeps its journal while files remain to delete;
      - a package that fails its checks leaves no staged bytes;
      - a file changed during extraction fails the run instead of being kept under a wrong hash;
      - a rollback refuses while a root file both generations share is missing or changed;
      - declared sizes can no longer wrap the free-space check;
      - a module dependency that failed to load is tried again at the next load;
      - module overrides work with the caller's search flags;
      - the exit observer forwards winmm calls;
      - `nlctl scan` reports folders it cannot list.
    - **Runtime:**
      - option strings the menus read are copied under the update lock;
      - a texture two materials share takes the stronger preload;
      - the middle cloud deck finds its patches along grazing rays, and its moon shadows follow them;
      - float options refuse NaN and infinities;
      - a config saved through a link keeps a backup until the rewrite completes.
    - **Material editor:** the sync snapshot is encoded once per state, and no handshake resets the RTX
      profile limit.
    - **Bodygroup tool:**
      - crafted dupes paste without errors;
      - the client's region cache is bounded;
      - tool actions are paced;
      - another player's model is editable only by that player or an admin.
    - **Bodygroup destruction:**
      - settings that default to on (damage, materials, no-cull, UV seams and others) can be turned off
        again;
      - refused settings log one line per player every 10 s.
    - **Model Hotloader:**
      - only a character's owner or an admin removes or replaces it;
      - prop attachments need the target within reach;
      - collision meshes are paced on the server;
      - a model reads files only inside its folder, the tex and textures folders near it, or its Workshop
        item;
      - loads check free memory first and stop when the map changes;
      - remote collision shapes are evicted;
      - its build fetches its dependencies with git.
    - **Motion importer:**
      - the RPE and skirt add-ons' settings it turns off come back after a map change, a quit or a crash;
      - built animations have a byte budget, and each player's builds are capped.
    - **Glass:**
      - a joining player's pane snapshots are paced;
      - another player's shots move your broken glass only when you can see them or are within 1,024
        units;
      - the glass module checks a map's compressed lumps before inflating them, caps static props across
        entries and bounds the world walk;
      - quitting or changing map cancels a map import in progress.
    - **RTX fixes:**
      - RTX Water skips a malformed polygon;
      - the RTX flashlight no longer leaks a light on a repeated "on", paces toggles, and gives no
        flashlight to the dead or where the gamemode refuses one.
    - **Companion:** the eye-white cache deletes only its own files.
    - **Tools and CI:**
      - the release job passes the tag through the environment;
      - only the package job may delete artifacts;
      - `inputs.py` refuses Windows path aliases;
      - `gmapack.py` caps LZMA output;
      - Pillow is pinned;
      - the vanilla-copy tool reports unhashed files;
      - `pins.json` records the patched fixes' tree ids, and RTX Water has patches of its own.
- **Released as v0.14.0.** The GitHub release has loader 0.14.0's bundle and its symbols. The RTX package
  that GitHub's workflow built for it (run 42130241622, `.gma` SHA-256 `12c404dc...`) is on Workshop item
  3829070317 as 0.0.0-dev.20261106004558+ad5cf8e8.
- **After the release: every Actions artifact expires two days after its run**, the loader's bundle
  included (the user; [ADR 0113](docs/decisions/0113-every-actions-artifact-expires-after-two-days.md)).
  Actions storage is 2 GB, and the per-push bundles, kept 90 days, would have filled it in about two
  weeks. `publish_workshop.py --from-ci` now names an expired or deleted package artifact, says to start
  the workflow again, and keeps the last download.
- **After the release: the loader's workflow runs only for a release or when a person starts it** (the
  user; [ADR 0114](docs/decisions/0114-the-loader-workflow-runs-only-for-a-release-or-by-hand.md)). No
  push of a branch and no pull request starts `build.yml` any more. A `v*` tag still runs every check
  before its release, and pushes of `main` stay gated by `tools\test.ps1` on the developer's machine.

### R18

- **R17's sky limits addressed** (the user's request; [ADR 0110](docs/decisions/0110-thin-decks-a-middle-deck-of-its-own-ice-arcs-a-milky-haze-and-twilight.md),
  runtime patch 0032):
  - **Thin cloud decks close.** Overcast, drizzle and fog are now drawn at real stratus depths (0.9,
    0.6 and 0.45 km instead of 1.2-1.8) and stay closed: the depth of a cloud body's soft edge is now a
    weather setting, shallow for these decks. Thinner decks also cost less to draw.
  - **The middle cloud deck has a pattern of its own.** Altocumulus now comes in patches and bands with
    clear sky between them, with cloudlets a few hundred metres across, instead of copying the low
    clouds at a greater height. Where a sight line meets no patch, the deck costs nothing.
  - **Sun dogs and the other ice halos.** Where the high clouds hold level ice plates, a low sun gets
    sun dogs at its height just outside the 22 degree halo: red on the inside, a white tail outward. A
    sun lower than 32 degrees also gets the circumzenithal arc high above it, an upside-down rainbow,
    and veils show the faint 46 degree halo. The moon gets them too.
  - **Hazy is a pale, milky haze.** Its sky was a flat grey in dim, warm light: the preset flattened
    the air's colour and warmed the sun, and its aerosol absorbed more light than it scattered. Hazy now
    has the clear sky's air and sun, and an aerosol that scatters most of what it meets and spreads it
    more broadly, under the cirrostratus veil: a pale bluish-white sky. Smog keeps its brown.
  - **The twilight lasts.** The sky's own twilight is kept to 8 degrees after sunset and fades out by
    16, instead of going black at 5: the blue hour and the glow over the sunset stay through nautical
    twilight.
  - The Remix menu gains Dust Absorption, Layer 2 Cell Size and Patch Size, Sun Dogs and Arcs, and
    Twilight Depth, translated into the six languages. While a weather is set, Profile Depth, Dust
    Absorption and Mie Anisotropy show the weather's values.

### R17

- **The sky fits the weather, and its clouds shade** (the user's request;
  [ADR 0109](docs/decisions/0109-cloud-genera-per-weather-a-sun-disc-and-a-high-cloud-layer.md), runtime
  patch 0031). Each weather now has its own cloud genera: fair-weather cumulus under cirrus when clear,
  cumulus with altocumulus when partly cloudy, a closed stratocumulus deck under altostratus when
  overcast, a cirrostratus veil with the 22 degree halo when hazy, stratus in fog and drizzle,
  nimbostratus in rain and snow, and cumulonimbus with anvil cirrus in a thunderstorm. The clouds are
  dense enough to shade: dark undersides, bright tops, billowed edges. An overcast or rainy sky closes
  up; it used to keep blue gaps.
- **The sun has a disc.** Numos drew the sun only as the haze around it (a scattered lamp). The disc is
  now true to size, darker at its edge and reddened toward the horizon. Clouds hide it, and thin cirrus
  dims it.
- **High clouds.** Cirrus streaks drawn out by the wind, the cirrostratus veil and cirrocumulus grains
  are drawn on a thin layer at 9 km. It stays lit and red for a while after sunset, rings the sun and
  the moon with a halo when it is a veil, and dims the stars at night.
- **The Milky Way and the nebula of the night-sky image come out in astronomical twilight.** They used
  to be full by 9 degrees after sunset. The stars appear as before.
- The Remix menu's sky settings gain Sun Disc, High Clouds and Edge Billows, translated into the six
  languages. While a weather is set, the middle deck's sliders show the weather's values.
- `tools/weather_presets.py` reads the Remix fork as the runtime is built from it: the fork's base
  commit with `runtime/patches` applied.
- **The RTX package workflow starts only by hand, for a release** (the user;
  [ADR 0108](docs/decisions/0108-releases-built-on-github-by-hand-development-built-here.md)). During
  development, commits, merges and pushes of `main` build the package locally and update the Workshop
  item as before R16. `publish_workshop.py --from-ci` uploads a release run's `.gma`.

### R16

- **Fixed: a chosen time of day and weather did not apply on entering a map whose add-on sets its own
  sky** (the user's item 44, Modern House RTX on `modern_house`;
  [ADR 0105](docs/decisions/0105-the-players-sky-applies-from-a-maps-start.md)). The add-on's
  afternoon stayed until a setting was changed in Sky and weather. Now, with "Follow the map's sun"
  unticked, the player's sky and weather are in charge from the map's start, and the add-on's own sky
  is put back at once whenever it sets it again; following the map still keeps the add-on's sky. Other
  maps were not affected: a new game, a map change and a listen server applied the sky at the start in
  the traces of this round.
- **The RTX package is built on GitHub, its native binaries included, and every run reports its
  hashes** (the user's item 45; [ADR 0106](docs/decisions/0106-the-rtx-package-built-on-github.md)).
  `package.yml` builds the Remix runtime from the fork with `runtime/patches`, the RTX fixes' modules,
  the debug module and the material editor's bridge from pinned sources
  ([`tools/ci`](tools/ci/README.md)), and this repository's modules; ReShade, the fixes'
  `stdshader_dx6.dll` and CoACD are downloaded from their publishers against pinned SHA-256 hashes. The
  run's summary lists the `.gma`'s SHA-256 and every file's, and where each native binary came from
  ([`tools/package_report.py`](tools/package_report.py.md)); `rtx-package-report` keeps it. Only the
  newest `.gma` artifact is kept. The Workshop gets exactly that `.gma`: the pre-push hook waits for the
  run and checks the file against its report (`publish_workshop.py --from-ci`); commits and merges no
  longer publish, and a package built locally is no longer uploaded unless the user asks. The material
  editor's bridge source is vendored in `packages/advanced-material-editor/source` (not shipped).
- **The Model Hotloader's natives are built on GitHub too** (the user's choice;
  [ADR 0107](docs/decisions/0107-the-model-hotloaders-natives-built-from-a-source-copy.md)). Their source,
  version 2.3.1 with the buoyancy and secondary-water changes that were staged but never committed in its
  author's worktree, is kept in `packages/model-hotloader/source` (not shipped); the workflow's
  `hotloader` job builds the four natives with the add-on's own recipe and regenerates its
  `native_policy.lua` and `mmdhl-native-release.json` from them ([`build_hotloader.ps1`](tools/ci/build_hotloader.ps1.md)).
  No native binary of the package comes from `packages/` any more. `tools/inputs.py extract` writes one
  folder of a part (a source tree) for a build.

### R15

- **Painted shadows of imported characters are left out in RTX sessions** (the user's item 43;
  [ADR 0104](docs/decisions/0104-painted-shadows-and-solid-hair.md)). The shadows MMD models paint over
  their eyes (目影), under their fringe (发影) and on their faces (陰影) darkened twice under path tracing: a
  dark band over the eyes. New rules find them by name, including Laevatain's `Moyin` (the pinyin of 目影),
  and by their properties (an untextured dark see-through overlay, such as Laevatain's `Hair+`, or one
  painted from a plain black image); make-up named 眼影 counts only when it is dark or grey, and glasses
  never. They are left out of the draw through a new hook in the Model Hotloader's visibility sync;
  bodygroups, saves and dupes do not change. Rendering > Model outlines: **Hide painted shadows**
  (`nativeloader_hide_painted_shadows`, on by default). In the field library's 6,684 parts it hides 92,
  all of them shadows.
- **Solid hair for imported characters whose hair texture hides a mask in its alpha** (the user's item
  44, Laevatain's hair). A hair part whose texture is mostly opaque, with partial alpha inside the
  strands that the 0.5 alpha test cuts into holes, is drawn without the alpha test and its soft copy
  without blending: the user's own fix, applied in memory and put back when it is turned off. The
  texture is sampled a few rows per frame; card-style hair, binary alpha and see-through hair keep the
  alpha test. Texture hashes, and so PBR, do not change. Rendering > Model outlines: **Solid hair**
  (`nativeloader_solid_hair`, on by default). `nativeloader_imported_parts_status` lists both per character.
- The guide's Characters page explains both, and Troubleshooting points to them.
- **The loader's release candidate, `v0.13.0-rc.1`** (the user, after R15): loader 0.13.0, the first
  release since 0.12.1, with memory profiles; the RTX package comes through the Workshop item.
- A client joining a server now receives the companion's eye-white rule modules too (they were only
  `include`d, never sent with `AddCSLuaFile`).

### R13-F

- **Material preloads load at their first draw** (runtime patch 0030, accepted by the user;
  [ADR 0103](docs/decisions/0103-material-preloads-load-at-their-first-draw.md),
  [report](docs/handover/R13-F-report.md)). A USD material's `preload_textures` no longer loads every
  mip when its mod loads. The frame that first draws the material loads them, synchronously, before it
  renders, so a character still appears with its whole maps. In the PoC's A/B the start-up held 2.4 GB
  less of replacement textures and about 1.7 GB less VRAM and commit. The frame that first draws a
  character lasted 0.11-0.58 s (with the machine's state as well as the character) instead of
  0.04-0.11 s, once per character and session. `rtx.texturemanager.preloadOnFirstDraw` turns it off.

### R13-D

- **Fixed an intermittent crash of the Remix runtime** (runtime patch 0029,
  [report](docs/handover/R13-D-report.md)): an access violation in its option system on the render
  thread, seen once in R13's PoC sessions. Lua's `RemixConfig.SetConfigVariable` (the companion's sky
  sends its values every 20 ms) changed options without the runtime's option lock while the render
  thread resolved them. It, the option layers that mods' graphs add and remove, and the Remix menu's
  layer actions now take that lock.
- **A setting sent from Lua is no longer lost now and then** (patch 0029): the end-of-frame resolve
  could drop a value another thread had just sent, which then took effect only when it changed again.

### R13-P

- **Character PBR maps stay preloaded** ([ADR 0102](docs/decisions/0102-character-pbr-maps-stay-preloaded.md),
  [report](docs/handover/R13-P-report.md)). In the PoC's A/B, streaming the four test characters' maps
  saved 2.2 GB of replacement textures and 1.7 GB of VRAM and commit at idle, with the same settled
  image. But each character first appeared with blurry maps for 0.15-0.9 s, and again after removal and
  respawn. rpai, ToPBR and existing mods keep `preload_textures`.

### R14

- Glass: a player in noclip no longer fractures glass it passes through (touch, contact and the
  pre-movement sweep ignore `MOVETYPE_NOCLIP` players).
- Glass (R14 continued): spectating players (`MOVETYPE_OBSERVER`) are ignored the same way, and broken
  glass no longer moves for a player in noclip or spectating. In a PoC game a player flew through a
  pane at 1,500 units/s in noclip and while spectating and left it whole; running into the same kind of
  pane still broke it.
- The in-game RTX Remix guide (R14's first pass, replaced by the redesign below): a "Where to find
  things" orientation, a Glass section, and annotated screenshots (numbered arrows) of the RTX Remix
  tab, Common Remix settings, Glass settings and Remix's Alt+X menu, drawn from real captures
  (`tools\guide_annotate.py`, `tools\qa\guide_shots.lua`); the new text is translated into the six
  languages.
- **The RTX Remix guide, redesigned** (R14-H): a window with a contents list (every page and its
  sections) instead of six tabs, and six task-ordered pages: Welcome, The RTX Remix tab (one section per
  group), The Remix menu (Alt+X), Characters, Performance and memory (was Memory and stability) and
  Troubleshooting. Short task-first steps, the words it uses explained, symptoms with what to do, and
  sharp labeled pictures of every place a player goes (the tab and its panels, both forms of the Alt+X
  menu and its Save buttons, External Models, Imported game PBR and the eye-white chooser with a
  character): real 1920x1080 captures, cropped, never scaled, with numbered badges and arrows that never
  cover what they point at, and a translated legend under each. `nativeloader_guide <page> [section]`
  opens a part directly. The help lines of the RTX Remix tab's own panels, the Sky and weather panel and
  the eye-white chooser were reworded in the same terms (the Start here button is now Performance and
  memory guide). `tools\guide_annotate.py` reads a per-picture spec (`tools\guide_pictures.json`);
  `tools\qa\guide_shots.lua` opens each panel through `spawnmenu.ActivateTool`.
- **The guide's text checked and translated** (R14-T, Codex, as the user asked): a check of the English
  against the code corrected the guide before translation. The memory profiles load up to five or ten
  recently used characters in advance when a map starts, not a fixed number kept ready. DLSS has its own
  preset beside Graphics Preset. The VRAM CSVs are kept across starts. Single game maps need Game layout.
  The flashlight's and the steady eye whites' controls are now named exactly as shown. The 292 new and
  reworded messages are translated into the six languages, with every on-screen name taken from the
  translation the player sees: the RTX Remix tab, the RTX add-ons, the glass panel, the Model Hotloader
  and Remix's own Alt+X menu. `tools\companion_i18n.py` lets DLSS, PBR, VRAM and Remix API equal the
  English. The player READMEs name the guide's page Performance and memory.
- **The guide grows with the screen** (found in R14's field check). On the user's 3840x2160 screen a GUI
  scaler add-on draws the spawn menu twice as large, but only the spawn menu, so the guide stayed at
  its 1080p size, less than half as large. At every opening the guide now scales its fonts, margins and
  window by the screen's height over 1080: 2 at 2160 lines, 1.33 at 1440. It also follows a larger
  `DermaDefault` when an add-on enlarges it everywhere, and 1080p games keep the plain sizes. Its
  pictures grow by whole steps, point-sampled, so they stay sharp. `nativeloader_guide_scale` (0
  measures, 1 to 4 sets it) overrides the measurement.

### R13

- **Imported game maps take about a sixth of the memory** (R13-M,
  [ADR 0098](docs/decisions/0098-compact-imported-game-maps-and-recipe-keys.md)): normals are stored
  as BC5, roughness and metallic as BC4, and the unused AO map is no longer written. A 2048x2048
  family needs 11.2 MB of replacement-texture VRAM instead of 67.1 MB (11.2 MB on disk instead of
  89.5 MB); emission maps are unchanged. Maps converted before are re-encoded on first use, without
  converting them again, also for characters whose source folder is gone.
- **Updates no longer convert every character again** (R13-M): converted maps are keyed by what
  changes their bytes, so a release that changes no conversion reuses them all.
- **Imported game PBR refusals say why** (R13-M): when free disk space or an image's size stops a
  conversion, the log and the Imported game PBR panel show the limit and its numbers instead of
  "DDS publication failed", and a character interrupted halfway completes on its next pass.
  Imported game maps have no per-session budget; the opt-in world conversion keeps its 1 GiB.
- **Memory profiles (loader 0.13.0):** the loader reads the largest graphics card's VRAM and the
  computer's RAM and picks a memory profile: below minimum, minimum (8 GB / 16 GB), recommended
  (16 GB / 32 GB) or high (24 GB / 64 GB). The smaller of the two decides, and the budgets scale with
  what the computer has:
  - Characters kept ready: none, five or ten.
  - A quarter of the VRAM for game textures before idle ones leave the GPU.
  - One copy of a game texture on the minimum, two above it.
  - `remix.memory_profile` overrides the choice. `status.json` reports it as `activation.memory`,
    the runtime gets its budgets in `native-loader\remix\memory.conf`, and the RTX tab shows it
    ([ADR 0101](docs/decisions/0101-memory-profiles.md)).
- **Memory report:** `tools/qa/memory_report.py` summarizes a session's RAM and VRAM from the
  loader's and the companion's telemetry, by phase, with an optional address-space census of the
  running game.
- **A lower-end guide** in the player README: the minimum and recommended computers, the profiles,
  and what takes memory.
- **Saved characters load when they are first used (R13-A).** A map no longer loads every saved
  NPC and player-model character: the NPC tab and the player-model selector list them from their
  metadata, and a character is mounted and precached right before its first real use (the NPC tab,
  the hotloader's own spawns, the player's model, saves, dupes and tools). The most recently used
  characters stay ready at map start, as many as the memory profile in
  `native-loader/status.json` keeps (`activation.memory.warm_characters`, `warm_mib`; none
  without it); `mmdhl_warm_characters` and `mmdhl_warm_mib` override them for tests. Menu icons of
  characters show their name or a real cached image instead of loading the model
  ([ADR 0099](docs/decisions/0099-saved-characters-load-on-first-use.md)).
- **The lag after a Combine soldier no longer grows with the character library (R13-A).** The first
  Combine soldier of a session (the NPC tab's, or a character spawned in that role; the AR2 alt-fire
  ammo it precaches) makes every texture the game has loaded GPU-resident at once. With every saved
  character precached that was
  17 GB on a copy of the field library; now it is the ready set and the characters already used
  (5.0 GB with a high computer's 10). The engine-side step itself remains
  ([R13-A report](docs/handover/R13-A-report.md)).
- QA: GMod keeps `cfg/config.cfg` in Steam Cloud, so a PoC session's last settings reached the
  field game's next start. R13-A's PoC driver ends each session with the field game's own settings,
  and so does every `tools/poc_session.py` run (`exec` of a copy of the field's `config.cfg`, then
  `host_writeconfig`, before the quit).
- QA: `tools/qa/mmd_lazy_session.py --sequence integrated` checks one memory profile with the built
  package (idle, four characters, the Combine trigger and the runtime's release after it); the
  [R13 report](docs/handover/R13-report.md) has the three profiles' numbers.
- **One copy of each game texture, and idle textures leave the GPU** (runtime patch 0024,
  [ADR 0100](docs/decisions/0100-one-copy-and-idle-release-of-game-textures.md)): on computers below
  28 GiB of RAM or 15 GiB of VRAM a game texture's CPU copy is freed once the GPU holds its data
  (`d3d9.releaseManagedHostCopies`); on every computer, while game textures hold more than a quarter of
  the VRAM, those not drawn for a minute give their GPU memory back (`d3d9.managedTextureBudgetMiB`).
  The data stays and returns on the next use with the same Remix hash; nothing visible changes. Both
  are automatic in GMod, so a player with an older loader gets them with the new runtime; explicit values
  from the loader's memory profile win. The lag report's 14 GB of suddenly resident character textures
  now return within about 75 seconds instead of staying until the game restarts: with R13-A's trigger
  (a plain Combine soldier) on the copied field library, game textures went 17.08 -> 8.58 GB and
  private bytes 43.69 -> 35.22 GB with this computer's defaults (the original runtime kept 17.08 GB).
  The `[RTX Managed Textures]` line also counts what created each image (runtime patch 0027): the
  burst's images all come from draws.
- **Replacement textures give way under real VRAM pressure** (runtime patches 0025 and 0026): near or
  over the driver's live budget, replacement textures stop growing or give back the overflow, whatever
  the configured texture budget (percentage or fixed), and preloaded textures (`preload_textures`, which
  rpai, ToPBR and the material editor set) that nothing draws drop to their smallest mip until drawn
  again. Preloads were the lag report's 10.3 GB that never gave way: the field's mods preload 11.05 GB
  of files at every start, every character's maps whether spawned or not. With free memory nothing
  changes. `DXVK_TEXTURE_PRESSURE_TEST_BUDGET_MIB` lets tests make that pressure on a large card.
- **Fixes from the review of the memory patches** (runtime patch 0028): the texture hash API no longer
  races the release of a game texture's image (a caller on another thread, such as ToPBR, could get an
  empty hash or read a freed image); the terrain baker's preloaded source textures count as in use, so
  they no longer drop to their smallest mip under pressure; a texture locked with
  `D3DLOCK_NO_DIRTY_UPDATE` keeps its CPU copy, so such a write is not lost before its `AddDirtyRect`;
  and other games no longer run the managed texture pass.
- **A host memory census** (runtime patch 0023): the opt-in `rtx.profiler.memory.requestSnapshot` also
  accounts the process's host memory by Vulkan memory type, mapping and purpose, and its committed
  address space; [host_memory_census.py](tools/qa/host_memory_census.py.md) turns it into an account.
  It found that the driver maps the game's VRAM into its address space as write-combined memory that
  counts in its commit, so VRAM the game holds also holds system commit.
- QA: the [GPU probe](tools/qa/build_managed_texture_probe.ps1.md)'s `r13` sequence and a
  [VRAM pressure tool](tools/qa/build_vram_pressure.ps1.md), which showed that a background process
  holding VRAM does not lower a foreground game's budget here (WDDM pages the tool instead).

### R12

- **NPCs after removing and importing a character again:** prepared carriers restore missing
  metadata before ragdoll/NPC/player spawning; deletion forgets reusable rig/conversion lookups
  in both realms while existing entities keep their bound carrier
  ([R12-A](docs/decisions/0094-reimported-carrier-metadata-and-state.md)).
- **Choose an imported character's eye-white materials by hand**: the button beside eye-white
  brightness lists spawned characters' materials with thumbnails, automatic/manual status and live
  toggles. Manual marks and exclusions survive map changes, restarts and same-asset re-imports;
  returning to automatic detection clears a choice. Unspawned library characters load no textures
  for this feature. All seven interface languages are supported
  ([ADR 0097](docs/decisions/0097-manual-eye-white-materials.md)).
- Imported game PBR can match renamed character textures by their UV features, with name support
  and conservative abstention. Its RTX menu panel lets players select map families/files, disable
  game maps for a texture, or return to automatic; choices follow that texture across characters
  and survive a missing source. Library enumeration checks drawn hashes before loading a material
  ([R12-B](docs/decisions/0095-texture-features-and-imported-pbr-overrides.md)).
- Imported game maps retain their packed colour channels when transparent images are resized.
  Name-confirmed data masks recover 阿芙2.0 hair, and corrected decoding recovers its accessories;
  a broken or ambiguous map family no longer suppresses the whole folder. Existing conservative
  thresholds remain, with explicit exported-family and self-vote guards (R12-B2, ADR 0095).
- **Imported-model catalogs no longer need GPU backing for every unused managed texture.** The
  runtime keeps static managed texture data ready in CPU memory and creates its original GPU image
  on first sampling, upload or `PreLoad`. Dimensions, mips and captured hashes stay the same;
  `d3d9.deferManagedTextures` provides a compatibility override. Local GPU tests compare exact
  pixels and texture hashes against the original runtime
  ([ADR 0096](docs/decisions/0096-demand-loaded-character-classification-and-memory-census.md)).
- **Unused imported-character materials stay unloaded by the MMD alpha classifier.** It now waits
  for a real draw record before looking up a material or texture. Local memory census tools report
  loaded Source texture names/groups and opt-in runtime allocation size/format/pool, so VRAM costs
  can be attributed without changing texture hashes or visual quality
  ([ADR 0096](docs/decisions/0096-demand-loaded-character-classification-and-memory-census.md)).
- QA tools no longer wait for the field game to go idle: the field game is a test session (the
  user, 2026-11-02). `tools/qa/mmd_reimport_session.py` ends a running field game before its PoC
  launch and records which; R12-C's `tools/game_activity.py` gate is not kept.
- **Imported game PBR no longer stops partway through a session** (the user's urgent fix,
  2026-11-03). ToPBR stopped writing game maps once a session had generated 1 GiB of them, so later
  characters (such as 洛茜) got none until a restart. Only the opt-in world conversion counts toward
  that budget now, and a budget or disk-space refusal logs a clear warning. Published without the
  usual tests at the user's request; compact maps and reuse across versions follow.

### R11

- **Imported game PBR survives a missing source folder** (the user: keep game maps working after a
  character's source folder is gone). After one successful conversion, ToPBR records the character's
  live texture and material; when the folder is later moved or deleted, it restores them as long as
  every cached map still validates. The setting still turns them off, real replacements still win,
  clearing ToPBR's cache keeps the records, and a damaged record file is backed up and rebuilt. A
  texture shared by several materials now converts once per session, and ToPBR no longer leaves a
  `materials.usda.before-r11-*.bak` copy of its own output at every game start (R11 did)
  ([R11-B](docs/decisions/0093-cached-imported-game-materials.md)).
- **Imported game characters use their own PBR maps automatically** (the user: Wuthering Waves,
  Arknights: Endfield and Silver Palace models ship packed PBR maps that should be detected and applied
  in RTX with the aggressive look, with an on/off setting). For a character imported with the Model
  Hotloader, the maps beside its model file are found by the games' naming (`_N`, `_MRA`, `_P`, `_E`...)
  and unpacked into normal, roughness, metallic, AO and emission maps; what a game does not ship comes
  from the aggressive preset. Skin, faces and eyes keep their look, and the R10 eye whites keep working.
  It needs the folder the character was imported from to still exist. "Imported game PBR" in the RTX
  menu's character options (on by default, all seven languages)
  ([ADR 0091](docs/decisions/0091-automatic-pbr-fallbacks.md)).
- **Real PBR replacements always win over automatic PBR** (the user: "actual PBR replacements, if
  exists, should always overwrite the autoPBR result"). A character pack, a map's PBR mod or any other
  mod with a material for a texture is what renders, whatever the mod's folder is named, also when it is
  added or reloaded while the game runs; before, a pack whose folder name sorted after `~` (a Chinese
  name, for example) lost to the automatic material. Runtime patch 0020
  ([ADR 0092](docs/decisions/0092-generated-fallback-mods-rank-last.md)).
- **The automatic PBR for map and prop materials (ToPBR) is safer and looks closer to RTX:** its work
  moved off the frame (0.8 ms at most per frame instead of 23.5 ms on gm_construct), converted textures
  are reused safely, turning it off removes its materials, glossiness follows the material's Phong
  settings more naturally and dark plastic is no longer turned into metal. It stays off by default
  ("Enable ToPBR" in the RTX settings), as the user's map and add-on content has not all been checked.

### R10

- **Imported characters get steady eye whites** (the user: apply the eye-white correction to Model
  Hotloader characters, found by names such as 眼白, with a brightness option). Characters without a
  PBR pack used to show grey eye whites, shaded by the lids in every light. An eye white named 白目,
  眼白, 目白, Eye White or the like now gets the same light-following glow the character packs have,
  and only the eye white glows, even where it shares its texture with the face; characters with a
  pack keep the pack's look. The RTX menu has a "Steady eye whites for imported characters" checkbox
  and an "Eye-white brightness" slider (0-200 %, for every character, packs included), in all seven
  languages. Runtime patch 0019 ([ADR 0088](docs/decisions/0088-imported-character-eye-whites.md)).
- **VMD expressions drive the model's own morphs** (the user: 笑い drove a wink on Guinaifen, and
  many other expressions landed on the wrong morph, Robin too). A motion's 笑い now closes both eyes
  with the model's own 笑い, and はぅ no longer plays as なごみ: an expression the model has by name
  always drives that morph, the way MMD and nanoem match them, including morphs beyond the hotloader's
  first 96. Only an expression the model lacks is matched by meaning, checked against 1,225 of the
  user's models, with each eye's side measured on the model itself (the names' left and right are
  not reliable). A both-eyes expression never drives one eye. The mapping window shows the real
  PMX morph names, saved manual choices stay, and animations built with the old mapping are rebuilt
  ([ADR 0089](docs/decisions/0089-pmx-identities-and-geometry-checked-vmd-expressions.md)).
- **Imported characters spawn as NPCs after a map change** (the user: model not found). The spawn
  menu offers an imported NPC or player model only once its files are mounted and the new map has
  loaded the model, and the hotloader's own NPC spawn checks the same; a mount from the previous map
  is no longer taken on trust ([ADR 0090](docs/decisions/0090-ready-carriers-before-actor-publication.md)).
- `tools/poc_session.py` writes a relative `--allow-local` or `--allow-dev` path that exists from the
  current folder as an absolute path: the loader reads relative entries against the game root, so a
  package given as `out\...` deployed nothing ("file not found").

### R9 (the user's glass report of 2026-11-02)

- **Glass breaks realistically, down to tiny pieces** (the user: always square and uniform, never very
  small). Annealed panes break into long radial shards around a crushed core at the impact. Tempered
  panes dice into compact, irregular granules instead of a grid. A hit on a fallen piece cracks it
  into two to six irregular fragments around the hit, down to one square unit, instead of halving it
  ([ADR 0087](docs/decisions/0087-glass-shards-and-environment.md), [report](docs/handover/R9-G-report.md)).
- **No visible delay between the hit and the break.** The hole and every piece appear in the frame
  the hit arrives, nearest the impact first. Pieces whose physics bodies are still being built fly in
  shared previews meanwhile. Holes used to appear two frames late, and pieces came 12 a frame.
- **Glass sounds.** Pieces sound when they hit the map, props or each other, land, split and enter
  water. They use the game's own glass sounds, positional and limited to 4 a frame and 24 a second.
  A switch in the glass settings turns them off.
- **Water and explosions.** Pieces sink slowly in water, with drag, using the map's water brushes and
  Jolt's buoyancy. Every explosion near pieces pushes them, wakes sleeping ones and breaks weak ones,
  even when it damages nothing else: `util.BlastDamage`, `env_explosion`, grenades, barrels, rockets.
- **No more glass flying backwards.** Pieces created inside a moving player or prop, or moved into
  one by a teleport correction, were pushed out of it backwards. Such overlaps now wait until they
  separate, and fast pushes follow the body's actual travel.
- **"Clear broken glass" buttons** in the glass settings. One clears your own fallen glass; an admin
  of a single-player or listen server can also clear everyone's. All seven languages.

- **Glass no longer breaks other add-ons' traces.** A bullet penetration add-on traces with a function
  as its filter, which GMod allows; the melee observer passed it to `IsValid`, which indexes its
  argument, and the error ("attempt to index local 'object' (a function value)") surfaced through that
  add-on's `util.TraceLine` call. Only entities are now checked for a player, and each observation runs
  protected, so a failure is counted (`errors`, `lastError`) and the caller always gets its own result.
  The test harness's `IsValid` now throws as GMod's does.

### R8 (unreleased; [plan](docs/handover/R8-plan.md), [report](docs/handover/R8-report.md))

- **No more noise on Model Hotloader characters** (the user: frame-to-frame noise since the alpha fix,
  worst with DLSS). R7's runtime patch marked a tagged character's material as changed every frame (it
  compared a state that a later draw of the same frame, or a new instance, had replaced), so the
  denoisers and DLSS Ray Reconstruction discarded its history on every pixel. Patch 0018 compares the
  first draws of consecutive frames only. Remix's disocclusion debug view: 37 % of the frame before, 0 %
  after.
- **Vanilla characters in bind pose again** (the user: broken bones and meshes on non-Model-Hotloader
  characters). The Backrooms map add-on (`gm_br_rtx`, installed in the field the same day) forced
  `r_forcehwlight 1` on its maps, R3-016's cause: GPU-skinned meshes reach Remix without bones. The add-on
  no longer sets it (fixes clone, branch `claude/rtx-remix-map-enhancement-bda9ac`, `98d7682`; the field
  copy updated, the old one backed up), and the RTX guard pins `r_forcehwlight` at 0 against every Lua
  caller. RTX map remasters may still scope `r_novis 0` to their maps (the Backrooms remaster ran at
  9 FPS with the session's `r_novis 1` in the field).
- **Graphics add-ons under RTX without guard-made Lua errors** (the user: GShader Library still crashes or
  errors on a tester's machine). Blocked calls get safe fallbacks; GShader-style screen-space effects stay
  inert under RTX and keep working with RTX off; material loads stay native and the package's own Lua is
  exempt by exact paths; GShader's light-metatable edits stay private; Real CSM's and Quick Bloom's raster
  settings are pinned ([ADR 0086](docs/decisions/0086-inert-shader-effects-and-safe-guard-fallbacks.md)).
- **Falling glass costs far less.** Piece creation is spread over frames and crowded distant fragments fall
  as grouped bodies: the 50-pane scene falls at 10.9-11.9 ms instead of 26.3-28.6 ms (p99 35-36 instead of
  134 ms), settled unchanged ([ADR 0085](docs/decisions/0085-glass-load-collision-and-hits.md)).
- **Glass collision levels**, like the MMD physics: objects, ragdolls, players and NPCs each have a checkbox;
  living entities are off by default (one-time migration of archived settings, seven languages).
- **Bullets and melee break fractured glass at any time.** Clients' interest updates were always refused
  (the server required 128 bits per region; `net.WriteVector` sends 3-66), so bullets reached pieces only
  for 2 s after a break; a bullet now carries 60,000 energy per damage point (pistol rounds split whole
  slabs); crowbar, stunstick, fists and trace-based melee SWEPs are forwarded.
- **Glass mirrors keep up with Source when a step runs long** (CI red on `main` since R7). When the
  glass world's 4 ms catch-up budget dropped a substep, the mirror of a Source body stopped halfway
  through its motion and fed the backlog into the next snapshot as extra speed: a 30 FPS client that
  dropped every catch-up step pushed glass at twice the real speed and left every second snapshot of a
  very fast body unswept. The 2-vCPU CI runner failed `nl_glass_tests` on it. Dropped time now moves
  mirrors as a pose correction, and the native tests pin the budget (`World::set_catch_up_budget`, C++
  only) instead of racing the clock. The Lua scene harness had the same race against the 0.5 ms
  shape-cook budget and now runs on its simulated clock.
- **The Backrooms work's native fixes in the RTX fixes DLL**: a cache of models without a SW VTX, lazy model
  transforms and default-off PAS visibility for the room next door, ported onto the packaged fixes source
  (corresponding source in `packages/fixes/licenses/oversized-skinning/backrooms/`).
- **The game window no longer turns "Not Responding" during long loads** (the user: the game still drew
  and the menu updated while Windows called the window unresponsive). GMod's main thread stops reading
  window messages while it remounts Workshop add-ons or loads a big map, minutes for gm_br_complex with
  765 add-ons, so after 5 s Windows replaced the window with a greyed copy offering to close it. Loader
  0.12.1 turns that window ghosting off for the game process (user32 loaded at run time; the bootstrap
  still imports only KERNEL32); `NATIVE_LOADER_WINDOW_GHOSTING=1` keeps it. `tools\poc_session.py` takes
  `--hang-grace <seconds>` for such loads.
- **The exit observer no longer refuses a fast start** (the other CI failure on `main` since R7, and the
  `v0.12.1` tag build). The observer refused a session start earlier than the game's creation time. The
  start comes from `GetSystemTimeAsFileTime`, which moves once per clock tick (15.625 ms at Windows'
  default, on the CI runner), while the creation time is finer. A loader that recorded its session within
  a tick of the process starting therefore lost its crash observer, and start-up waited the full 3 s.
  Two ticks of slack now cover that. A refusing observer exits with `0x4E4C0000` plus its reason, and
  start-up stops waiting at once and logs it (`exit observer refused: pid=..., <reason>`).

### R7 (unreleased; loader 0.12.0, [plan](docs/handover/R7-plan.md), [report](docs/handover/R7-report.md))

- **Transparent MMD materials show under RTX** (the user: Columbina's blindfold rendered black, only
  its shadow showed). Model Hotloader draws partly transparent texels blended; Remix skipped a blended
  opacity below 0.79 in primary rays while still shadowing by it, and Source's fixed-function path
  alpha-tests lit models at about 0.7. A runtime texture category gives Model Hotloader textures MMD's
  rule: an alpha test at 0.5, and blended opacity at or above 0.5 solid in every ray type, below it the
  existing blend. The companion fills it at runtime from the hotloader's public materials and its soft
  copies (a part drawn only through its soft copy, like the mask, has no hash under its public name).
  Map glass and other blended surfaces are unchanged
  ([ADR 0081](docs/decisions/0081-mmd-alpha-texture-category.md), runtime patch 0017).
- **A message after a crash.** An external observer from the same `winmm.dll` reports an abnormal
  exit once the game has closed, with the reason (out of memory, GPU device lost, allocation failure,
  rendering-thread exception, crash), advice, the exit code and the evidence folder, in seven
  languages; the next start reuses its conclusion. `NATIVE_LOADER_EXIT_REPORT=quiet` keeps automated
  sessions window-free ([ADR 0083](docs/decisions/0083-external-exit-observer-from-the-proxy.md)).
- **Diagnostics.** The memory warning needs less than 18 GiB of free commit or a commit limit under
  24 GiB (64.0 / 90.6 GiB no longer warns); the panel lists `gmod-rtx-remix` in full and counts the
  other enabled add-ons ([ADR 0082](docs/decisions/0082-map-commit-headroom-and-addon-summary.md)).
- **Broken glass reacts to the world, one way.** Players, NPCs, props and ragdolls push and break
  pieces; bullets, blasts and hard landings break them; nothing pushes back. Fast props are found by
  swept bounds and swept against the pieces. A per-player switch turns it off
  ([ADR 0084](docs/decisions/0084-glass-one-way-interaction.md)). Found in game at integration: the
  search for nearby bodies tests regions on plain numbers (a Source vector component costs 35 ns per
  read; 512 bodies against 32 regions went from 3.13 to 0.30 ms), and a client physics body's coarse
  box takes the body's pose (`PhysObj:GetAABB` is in the object's own frame, so client ragdolls and
  props were placed near the map origin and dropped).
- Decision records numbered in parallel were renumbered at integration: R7-A's MMD alpha record is
  0081 (it had used G1's 0080), R7-C's interaction record 0084 (R7-B kept 0082 and 0083).

### G1 (unreleased)

- Glass breaks are no longer always the same shape (the user: "always an octagon"): each hit takes
  6–16 rays at uneven seeded angles, every ray has its own ring radii, and a break also drops a few
  small cells at the hole's edge. Still seeded, so every player sees the same pieces.
- Walking into glass no longer breaks it, for two reasons found in game. The player's physics
  shadow reported a collision that took the prop energy rule (85 kg at 200 units/s is far above
  the breaking energy); bodies now always use the 250-unit/s contact speed. And Glass-Rewrite-Remix
  archived `rtx_glass_player_break_speed` (default 100) and `rtx_glass_velocity_transfer` (2) under
  the names this system reuses; the first start resets those two once and keeps later choices.
- The RTX package gains its eleventh part, `glass`: the MIT add-on (`nlglass`) with the Jolt
  licence and the `gmcl_nlglass_win64.dll` module, replacing Glass-Rewrite-Remix
  ([report](docs/handover/G1-report.md)).
- G1-B's decision records 0074–0077 are now 0073 and 0078–0080: the parallel tasks had used the
  same numbers.

- G1-A break handlers defer/coalesce remaining-pane meshes and prediction collision to later
  client frames, bounded to two builds/frame with a soft 1 ms budget. Shared extrusion/vertices
  cut duplicate geometry work. Whole breaks and cleanup cancel stale work; pieces still spawn
  immediately. The mocked client's total break CPU mean drops from 13.59 to 2.88 ms locally.

- G1-A crack strips use a lit shader and white texture so Remix can shade them in dark scenes.
  Body contact defaults to 250 units/s, above walking and below running; menu guidance is
  translated and Reset to Defaults restores the new threshold. Archived choices remain intact.

- G1-A second pass bounds breaks at 200 annealed / 300 tempered pieces, including large and
  repeatedly hit map windows. Small impact rings and large far pieces remain; tempered grids
  evenly cover the pane without exceeding their budget or dropping glass area.

- G1-B debris draws bind material once per group, reuse matrices after pose/scale changes, and
  cull outside the current view, beyond 8192 units or below a distant subpixel threshold.
  `NLGlassDebris.Stats()` reports averaged Think/draw milliseconds, peaks, draw calls per frame,
  culled pieces and pile upload timings for game QA.

- G1-B second pass consolidates settled glass into larger material-based areas and 24,000-vertex
  meshes. Bounded reusable upload scratch replaces temporary transformed vertices; timed rebuilds
  and staged GPU-resource retirement reduce allocation/rebuild bursts
  ([ADR 0079](docs/decisions/0079-glass-pile-consolidation.md)).

- G1-A clients build a break once, reuse unchanged pane meshes, cache stationary transforms and
  cull distant/rear panes. Revision repair targets one pane; joining clients request one initial
  state. Player sweeps include scripted base velocity, and blast impulses follow deferred native
  breaks. All fix-pass items have before-failing regressions; the full Release gate passes.

- G1-A fracture now refines locally and coarsens complete distant groups under its 512-cell cap,
  preserving hit locations and existing holes. Weak hits accumulate under a capped crack floor;
  tempered glass shows local spiderwebs before full shatter. Cached topology/snapshots remove full
  history replay; clipped vertices merge below 1/256 and cracks omit the window perimeter.

- G1-A fix pass: require actual approaching body contact; use incoming player movement to catch
  a stopped-by-collision runner; create replicated settings in both realms; dispatch captured map
  OnBreak outputs without engine shatter; record weak native hits, push blasts after their new
  debris and match the settings budget slider to 8,192. Offline regressions cover each path.

- G1-B performance fix pass: prepare maps and step Jolt on a polled worker; consume changed poses,
  avoid full settled-piece scans, retain old pile chunks through staged rebuilds, allocate scratch
  from demand and continue safely when Jolt's contact tables fill ([ADR 0078](docs/decisions/0078-glass-background-work-and-staged-piles.md)).

- G1-B fix pass: skip/count refused brush and prop convexes without losing Jolt for the whole map;
  clip brush hulls in double precision, correct displacement indexing and retain ordinary terrain
  triangles whose SURFACE bit is absent.

- The fixes packager omits Glass-Rewrite-Remix and its exclusive interface catalog entries/source
  references. Other add-ons/translations and the existing glass VMT/Remix replacement remain;
  the new MIT glass part is assembled separately by G1 integration.

- A new MIT glass add-on implements server-owned convex panes, one damage pipeline for bullets,
  melee, blasts, props/ragdolls and bodies, synchronized growing cracks, deterministic radial/ring
  annealed holes and full tempered shatter. Remaining cells supply frozen server/client collision;
  debris uses G1-B's client API. Map glass, late join, cleanup, property-only saves/duplicates, the
  glass tool, spawn presets and seven-language settings are covered by offline LuaJIT tests.
  Actual game/material/output and performance acceptance remains with G1 integration
  ([implementation and defaults](glass/README.md), [damage decision](docs/decisions/0071-glass-impact-model.md)).

- Vendor Jolt Physics 5.3.0 (MIT) for the dedicated client-side broken-glass world (G1-B).
- Add `gmcl_nlglass_win64.dll`: bounded BSP brush/displacement/static-prop collision import,
  worker-thread glass physics, fixed stepping, sleeping and reusable Lua pose output. Bad maps or
  missing modules select a capped client physics fallback ([ADR 0072](docs/decisions/0072-glass-debris-world-and-batching.md)).
- Add the client debris manager: per-player budget/lifetime/collision settings, oldest-first
  eviction, last-second shrink, explosion impulses and settled area mesh batching. A client QA
  [probe](tools/qa/glass_debris_jolt_probe.lua.md) compares empty/falling/settled frame times.

### C-16 (unreleased)

- Anime characters' eye whites no longer glow at night or turn grey by day: with Robin's pack, the eye
  white's luminance over the cheek's went from 0.52-0.88 by day and 46 at night to 0.77-1.38 by day,
  0.70 at night and 1.04 in a lamp-lit room ([ADR 0069](docs/decisions/0069-tuned-adaptive-eye-emission.md)).
- Guinaifen's pack (Workshop item 3829348717) has the steady eye whites too (2026-11-02): her two face
  materials carry the adaptive input 15 beside the fixed 0.6. Her display name `Guinaifen (桂乃芬)`
  stays as published, as the user chose; `check_pack.py --keep-name` reports such a kept name as a
  warning instead of refusing the update ([report](docs/handover/C16-report.md)).
- Opaque materials can opt into scene-adaptive emission with `emissive_adaptive_intensity`: it
  follows auto exposure's scene luminance to steady eye-white brightness, with a fixed-intensity
  fallback, configurable scale/clamps and luminance/exposure logs for tuning
  ([ADR 0067](docs/decisions/0067-scene-adaptive-emission.md)).
- The MMD PBR tool writes optional scene-adaptive eye emission alongside its fixed older-runtime
  fallback. The publish-time ratio is tunable without regenerating textures; its default 25 was
  tuned in game on Robin ([ADR 0069](docs/decisions/0069-tuned-adaptive-eye-emission.md)). A
  byte-preserving script updates staged copies of existing packs, and character packaging verifies
  that the published shader inputs survive unchanged
  ([content decision](docs/decisions/0068-adaptive-eye-emission-publishing.md)).
- QA: [`eye_white_probe.lua`](tools/qa/eye_white_probe.lua.md) photographs a Model Hotloader
  character's face at noon, golden hour, dusk and night from one placed spawn point, and
  [`eye_white_patches.py`](tools/qa/eye_white_patches.py.md) measures its eye whites against the cheek.

### Fixed (after R6)

- The git hooks' background Workshop publish no longer opens a window for every step it runs; with
  Windows Terminal as the default terminal each step had left a finished tab open (about 60 per push).

### Added (R6: performance and stability; loader 0.11.0, [plan](docs/handover/R6-plan.md))

- **Remix settings that fit your graphics card.** At each RTX start the loader picks a performance
  tier for the NVIDIA card with the most video memory. `high` keeps the package's settings, tuned on
  an RTX 5090. `medium` (10 to 12 GB, or an x70 model) and `low` (8 GB, or an x50/x60 model; a laptop
  GPU counts one step lower) use fewer light bounces (8 instead of 12), a lighter neural
  radiance cache and smaller memory budgets: micromaps, sky probe, volumetric fog grid and terrain
  atlas; `low` also uses Remix's low-memory mode and 4096-pixel night-sky images. Settings saved in
  Remix's menu still win. `"remix": { "performance_tier": ... }` in `config.json` picks a tier
  yourself; the RTX Remix tab's Start here page shows the tier and why. Measured at 4K on an RTX
  5090: medium and low are 5-9 percent faster than high and use 170-750 MiB less video memory
  ([ADR 0062](docs/decisions/0062-loader-layers-performance-tiers-and-gpu-dumps.md),
  [ADR 0064](docs/decisions/0064-performance-tier-defaults.md)).
- **On AMD and Intel, Remix's own preset for your GPU takes effect.** The loader's Remix settings
  now come before the package's copies, which used to override it.
- **GPU crash dumps when asked for.** `"diagnostics": { "gpu_crash_dumps": "next_start" }` turns on
  NVIDIA's GPU crash diagnostics for one RTX start (`always` for every start; `off` by default). The
  dumps go to `native-loader\logs\gpu`; the config file is never edited to consume the request.
- **What a crash leaves behind is kept.** At the next start the loader copies the previous
  session's Remix log, the crash dumps already on disk and the memory history into
  `native-loader\logs\sessions` (five sessions, at most 200 MiB), before the runtime overwrites its
  log. Nothing is uploaded or deleted at its source. The home menu, `status.json` and
  `nlctl status` say what probably went wrong and where the copies are
  ([ADR 0063](docs/decisions/0063-local-session-evidence-and-memory-telemetry.md)).
- **Memory history.** The loader records process, system and GPU memory every ten seconds in
  `native-loader\logs\memory.csv` (the last one to two hours; `"diagnostics": {
  "memory_telemetry": "off" }` stops it). The companion records Remix's own VRAM categories every
  30 seconds in `garrysmod\data\native-loader\vram*.csv` (`nativeloader_vram_telemetry 0` stops it).
- **A warning before Windows runs out of memory.** Once per start, before the first map, the home
  menu warns when the system commit charge is over 70 percent of its limit, or the limit is under
  32 GiB, and explains page files and closing other programs.
- **The runtime says what memory looked like when the GPU was lost.** Its log reports driver
  budgets and use for every heap at camera cuts, every five minutes and at a device loss, and
  `rtx-remix\logs\last_gpu_crash.json` keeps the last device loss's numbers and how it was
  detected for the next start. Repeated micromap budget warnings appear at most once a minute,
  with a count, and a dropped micromap budget says how much VRAM was free and what the limits
  were ([ADR 0065](docs/decisions/0065-runtime-memory-diagnostics.md)).
- **A Memory and stability page in the guide** (all seven languages; the new translations are
  agent-written and marked for review) and a [player checklist](docs/STABILITY.md): settings for
  8 GB cards and 16 GB of RAM, reading memory during a session, and what to send after a crash.
- **No more rejected memory limits at each map load.** The RTX fixes stopped asking Remix for cache
  and VRAM limits it does not have; `RemixResource.SetMemoryLimits` stays a no-op that returns `true`
  and logs once ([ADR 0066](docs/decisions/0066-fixes-memory-limits-compatibility.md)).
- **Smaller ToPBR textures.** The fixes' 83 `~gmod_topbr` normal and roughness maps are linear BC7:
  34.07 MiB instead of 136.25 MiB on disk, with the same names, sizes and materials
  ([measurements](packages/fixes/licenses/topbr-bc7/README.md)).
- An older loader (0.10.1 and before) rejects the new `config.json` keys and starts without RTX;
  the README, the guide and the checklist say to update `bin\win64\winmm.dll` first.

### Changed (R6, for developers)

- `poc_session.py` watches crash prompts throughout each run, detects GPU loss and persistent window
  hangs, bounds captures and shutdown, keeps the evidence, and names known crash exits;
  `release_qa.py` reports device loss and hangs explicitly in its output and JSON summary.
- Activation lists the tier layer and the non-NVIDIA layer first in `DXVK_CONFIG_FILE` (the first
  file wins for `rtx.*`) and the GPU diagnostics layer last (its `dxvk.enableAftermath*` keys: the
  last file wins for `dxvk.*`); an older package without tier files gets a built-in `low` fallback.
  `status.json` reports `activation.performance_tier` and `previous_session`; a wrong diagnostics
  value costs only that diagnostic (a note), never the loader.
- `runtime\build_runtime.ps1` refuses a missing or non-Release Meson configuration before building
  or importing, and a fresh setup calls Python's Meson directly in the repository's MSVC
  environment; patch 0015 records the six unit-test sources the fork snapshot had left out. The
  crash marker is written through a per-process temporary file, with two short retries.
- `tools\tests\test_runtime_tiers.py` checks every tier key's name, type and range against the
  patched runtime; `tools\sky\drop_top_mip.py` removes a DDS top mip losslessly. The classic layer
  still holds 15 keys this runtime no longer has (old exposure, local tonemap and bloom options,
  `occluderTextures`, `finalizeWithACES`).
- The MMD PBR skill requires a 2048-pixel variant for 8 GB players.
- The task-by-task record of R6 is in [docs/handover/](docs/handover/README.md) (R6-T1 to R6-T6).

### Fixed (R5: the user's QoL report of 2026-10-31, [handover](docs/handover/R5-qol.md))

- **No more line across the night sky on modern_house.** Modern House RTX puts its settings back 23,
  43 and 63 s after the map starts, its afternoon sun among them. Once you had set your own sky, the
  companion took it back only on its 10-second timer: up to 10 s of afternoon in the middle of the
  night, and the daylight then lingered in the image's history where the camera had looked, a haze
  over the stars with a straight edge, stars on one side only. The companion now takes the sky back
  in the same tick, and a map's add-on can run the hook `NativeLoaderSkySet` after setting its sky.
- **Broken glass is interactive.** Map window debris and the glass add-on's pieces are real physics:
  players walk through them, props push them, bullets and explosions knock them about, and the
  physgun, gravity gun and +use pick them up
  ([ADR 0061](docs/decisions/0061-loose-glass-breaks-again-and-expires.md)).
- **Broken glass breaks again.** Shooting a piece, an explosion or a hard impact cracks it into
  fragments, again and again, until they turn into dust. All broken glass shares one 256-piece
  budget, oldest first.
- **Broken glass goes away after a while.** New setting `rtx_glass_debris_lifetime` (seconds, default
  120; 0 keeps pieces until map cleanup), with a slider in the glass settings. Expired pieces shrink
  away. Its translations are agent-written and not yet reviewed.
- **A subscribed Workshop model pack always provides its models**, even a model you had imported
  yourself (the user, 2026-10-31). Model Hotloader installs it again from the package (only files
  that differ are written) and shows it as the package's; your settings for it are kept aside and
  come back, with the model, if you unsubscribe. Before, such a model counted as your own import and
  the package never showed as installed.
- **"Recalculate normals for RTX" sits under the import button** on External Models, one switch for
  characters and props, and its note says to turn it on only if a model looks wrong in RTX Remix
  (translations agent-written, unreviewed).
- **The content pack skill refuses what the Evernight and March 7th pack got wrong:** a display name
  that is not the character's plain ASCII name, and a model without a terms-of-use record; its upload
  step now starts with a check in the game.

### Fixed (after the 0.10.1 release)

- **No more "RTX package ... was updated: restart Garry's Mod" at every start.** GMod's
  `steamworks.FileInfo` returns Workshop update times rounded to a 32-bit float (128 s steps today),
  and the companion compared that with Steam's exact time, so the version already deployed looked
  newer for about half the items, and an item such as Evernight and March 7th looked never installed.
  Only a time more than one such step later counts as a newer version now.

### Fixed (review R4 of the QoL batch and field QA; loader 0.10.1, [review](docs/handover/R4-review.md))

- **Breaking glass no longer ends the game.** Shooting a window on modern_house, or spawning any
  procedural glass, crashed RTX sessions on the material system's render thread (`studiorender.dll`
  +0x6603b) with the user's `mat_queue_mode 2`: shards were drawn through DrawModel and
  GetRenderMesh. They now draw their own mesh, and meshes a queued frame may still use are destroyed
  eight frames later. Reproduced and bisected in the field install, fixed there.
- **The toolgun screen's scrolling text is sharp.** The QoL redraw rendered the screen through a 3D
  camera into a render target, which Remix takes into its path-traced scene, so it never reached the
  screen. The screen is now drawn as projected 2D triangles after upscaling
  ([ADR 0057](docs/decisions/0057-toolgun-screen-as-2d-overlay.md)).
- **"Recalculate normals for RTX"** shows its label on the External Models tab: two Model Hotloader
  keys lacked the `mmdhl.` prefix in all seven catalogs. `check_addon_i18n.py` now checks every phrase
  Model Hotloader looks up.
- **The Motion importer tab is the motion importer.** It used to hold one button opening the Motion
  Manager. It now fills the tab like External Models: section buttons for the importer and the Motion
  Manager, Open in window, and each section built in place by the add-on itself. The importer shows
  the desktop importer's inputs in its order (body motion VMD, music, camera VMD, audio offset, the
  motion metadata, face/flex VMDs) beside the bake, its options, the progress and the log; the Motion
  Manager shows the library beside the selected motion's music, playback and build controls. Without
  Model Hotloader's file access the importer says why, with Resolve. The floating windows,
  `mmdvmd_import` and `mmdvmd_menu` use the same builders
  ([ADR 0060](docs/decisions/0060-motion-tab-hosts-the-importer.md)). Its text and controls follow the
  screen as External Models does (twice the size at 4K, where they were half the spawn menu's), times
  the player's `mmd_vmd_npc_menu_scale`, and opt out of the GUI Scaler add-on's second scaling as Model
  Hotloader's panels do.
- **The RTX package carries the motion importer's current version (fcd56f4)**: in-game VMD import
  (`mmdvmd_import`, the tool's Import Animation button), dances blending in from the T-pose, scene-cut
  holds and the stage placement and movement options. The part had been imported from a clone stuck
  at 318b054; this repository's translations are kept, with Traditional Chinese for the 98 new phrases
  (machine-written, not yet reviewed by the user).
- The legacy Remix migration never blocks the package: links in a former installation (Mount HL2
  RTX's) stay and are never followed; a junctioned game folder, a library under a mount point and a
  linked `d3d9.dll` no longer stop the apply; on another GMod build or beside an unknown edit Steam's
  files stay as they are, with a note, while the rest is archived; files an RTX-off deployment adopted
  are archived too; a migration that cannot be planned is a note
  ([ADR 0055](docs/decisions/0055-legacy-migration-never-blocks.md)).
- RTX activates when its early render-guard view cannot be prepared (a game update changed
  `includes/init.lua`); the companion guard then installs from its autorun, and a changed owned cache
  is kept aside and rewritten. The view installs only on the machine whose loader wrote it, so a listen
  host no longer gives it to vanilla clients. The guard reports original Lua errors with their stack,
  quarantines only after three consecutive failures and never a gamemode method (hands keep drawing),
  and resynchronizes scopes left open by other add-ons. With `patch_sets.allow_rtx_render_patches:
  false` and no `-insecure` the start stays vanilla instead of running the renderer without its fixes.
  The multiplayer bootstrap has its own menu trigger, no longer runs the RTX scripts twice on listen
  hosts and `sv_allowcslua 1` servers, and reaches the client realm only protected; the helper is
  rebuilt ([ADR 0056](docs/decisions/0056-guard-and-startup-fallbacks.md)).
- RTXDebug 0.2.1 decides "single-player" from the engine (loopback net channel, one slot), not from
  the client realm's Lua, which a server's scripts could replace while replicating `sv_cheats`: a
  malicious insecure server could otherwise reach memory writes for a player launched with
  `-insecure`. Outside local single-player it no longer returns module addresses, file probes, the
  console list or non-rendering convars to server-sent Lua.
- Outline suppression does bounded work per frame and hides only the outline materials of loaded
  models: entities are looked at in turn (256 material slots per frame), texture hashes are looked up
  for at most 16 names per frame and only for new names, names still without hashes (backing off) or
  after Remix's hash revision changed; a missing revision or a refused write no longer causes
  per-frame rescans or warnings, and a removed model's names are dropped. Map textures named
  `*_outline` (stock `white_outline`, `black_outline`) are no longer hidden map-wide. The runtime's
  front-cull shell rule is a separate, console-only opt-in, `nativeloader_ignore_outline_shells`
  (default 0), so flipped view models, their hands and mirrored geometry render by default;
  `nativeloader_ignore_outlines` keeps the name rule
  ([ADR 0059](docs/decisions/0059-outline-shell-rule-opt-in.md)).
- The RTX tab no longer turns the first-person player shadow (`rtx.playerModel.enablePrimaryShadows`)
  back on at every map start: it is requested when the body proxy is turned on, and at start only
  with `nativeloader_remix_reapply`, so a shadow turned off and saved in Alt+X stays off
  ([ADR 0044](docs/decisions/0044-remix-settings-persistence.md)). The menu no longer defines
  `rtx_pseudoplayer`; the RTX fixes own it (default 1).
- Glass Rewrite paces shard data per player: a joiner's full resync goes out at about 16 KB per tick
  instead of all at once (about 920 KB after 256 broken windows could overflow its reliable buffer),
  is granted once per 30 s per player, and single-shard answers are deduplicated and capped per tick.
- The first-person body proxy leaves out only a slot whose material cannot be copied (reported once)
  instead of not drawing at all, reuses its pose snapshot and material list between draws and
  registers each slot once; shared player materials whose legacy tags were removed are no longer
  looked up every second.
- `tools/remix_defaults.py` pins the 1-12 path bounces (ADR 0051) and the shipped layer is regenerated
  from itself (`GarrysMod_RTX_c` is no longer a classic install); `tools/classic_defaults.py` has no
  default reference. `tools/publish_workshop.py` counts `tools/companion_i18n.py`, `LICENSE`,
  `third_party/gmod/LICENSE` and `.gitattributes` as package inputs (a change to one of them alone was
  never published), and a fallback upload whose temporary folder cannot be removed yet is no longer
  reported as failed (the next hook run uploaded it again).
- Runtime patch 0014: Discard Changes and Revert All work without a `user.conf`; a settings file or
  the diagnostic preferences that exist but cannot be read at launch are never saved over; saves retry
  briefly held files, rewrite a linked target in place and show a failure; the outline-shell rule skips
  view models and mirrored geometry (`d3d9.dll` `40a50fd5`).
- **RTX starts no longer crash a few seconds into the map** (found on the PoC, 4 of 8 starts): the RTX
  fixes discard the models' hardware meshes one second after the map's entities spawn, while the
  material system's own thread may still draw them. That one flush now runs with queued rendering
  switched off for a moment, and the player's `mat_queue_mode` is put back.
- **The main menu's text is readable in every language.** GMod reads the loader's generated menu
  script as Windows-1252, which turned the diagnostics panel's separator and every translated label
  into mojibake; the script is now written as ASCII with `\u` escapes.
- `poc_session.py`: `--menu-shot` captures the main menu; the runtime's crash-report prompts are
  declined (No, never Yes) instead of holding the next run until it times out, and the crash's
  minidumps are kept in the evidence first (Remix deletes them once declined). `install-loader.ps1`
  names the way out when a bundle was extracted over an installed loader. Loader version 0.10.1.
- [`tools/qa/release_qa.py`](tools/qa/release_qa.py.md) runs the release QA protocol in one command,
  on the user's install or on the PoC before a publish, and judges each session by its rules.

### Added (agent skills)

- [`skills/`](skills/README.md): `mmd-remix-pbr` (AI PBR materials for MMD characters with `rpai`),
  `remix-map-pbr` (map remasters for RTX Remix) and `workshop-content-pack` (characters and maps with
  their dependencies as hidden Workshop items), written so another agent can repeat the work.

- Loader 0.10.0 hardens RTX graphics-add-on startup (C13): verified early rendering guards,
  scoped later multiplayer installation, process-only stock D3D9 selection and vanilla fallback
  if required V2 preparation fails. Validate rendering resources, preserve session settings,
  quarantine recoverable callback errors and restore only known owned state. Preserve Steam
  files, user settings, native trust and server permissions. Release, actual-package and secure
  dedicated checks pass; original crash reproduction and unavailable add-on sources remain
  limits ([ADR 0054](docs/decisions/0054-rtx-rendering-startup-boundaries.md)).

- Fix Airi's oversized software-skinning rejection by drawing eligible compiled hardware groups
  with their bone weights and strip palettes intact, including the 40,509-vertex clothing fur
  and 62,049-vertex hair. Protect both dynamic and direct hardware entries from unsafe software
  fallback, and keep smaller weighted body meshes visible under existing user-forced hardware
  skinning. Validate oversized strip assignments and restore borrowed draw state; normal default
  draws, flex/eye behavior, the software limit and global skinning cvars stay unchanged
  ([ADR 0053](docs/decisions/0053-oversized-hardware-skinning.md)).

- Loader 0.9.0 adds the user-requested multiplayer bootstrap for verified scripts owned by the
  allowlisted RTX package, including servers with `sv_allowcslua 0`. Community add-ons retain the
  engine's normal permissions. The shipment no longer requests `-insecure`; seven exact rendering
  recipes have a separate opt-out while general patches keep their insecure gate. RTXDebug permits
  rendering configuration in multiplayer and retains its single-player, cheats and insecure gate
  for unsafe commands. A secure dedicated-server join, reconnect and map round trip pass. Scope
  absent-server-channel handling to owned scripts, and avoid late hardware-model cache flushes
  after the world is active; normal early loading keeps its reloads
  ([ADR 0052](docs/decisions/0052-scoped-rtx-multiplayer-bootstrap.md)).

- Default path bounces to minimum 1 and maximum 12 across runtime defaults, graphics presets,
  the packaged layer and the companion's opt-in override. Keep explicit saved settings authoritative.

- Loader 0.8.1 adds a local main-menu diagnostics panel: system hardware, game version/branch,
  loader version/file hash and deployed add-on versions/manifest hashes, with an explicit copy button.
- Point the top-left startup message to this project's GitHub repository and load its text from
  editable UTF-8 templates, in English and six translations. User-edited installed templates persist.

- Add optional geometry-based normals beside imported character/prop spawn controls for RTX,
  preserving imported files and saved texture tags.
- Show original imported material names in AME, retain raw paths in tooltips, and carry the
  current material selection between RTX and Source/VMT workspaces.
- Add a dedicated, translated Motion importer spawn-menu tab opening the existing VMD manager.

- Diagnostics default to declined, including legacy implicit grants. The welcome window closes
  after twelve seconds unless interacted with, and permanent dismissal is saved independently.
- Keep animated toolgun text readable by drawing its live screen after upscaling; the RTX tab
  provides a translated toggle, and custom screen animation remains active.
- Resolve layered alpha cutouts inside the original ray traversal so transparent layers cannot
  skip the valid face behind them, including before or without opacity micromaps.
- Hide incompatible outline meshes by default, including the supplied alternate-skin outline;
  the translated Model outlines panel provides an opt-out.

- Update the in-game Common Remix guide and its six translations to explain explicit startup
  overrides and saving through Alt+X.

- Fix Common Remix sliders turning unset settings into archived zeros. Remix's saved settings now
  win at launch unless startup overrides are explicitly enabled; numeric overrides require a
  selection. Runtime saves replace files atomically, retain unsaved state on failure, and failed
  reloads keep live edits ([ADR 0044](docs/decisions/0044-remix-settings-persistence.md)).

- Keep first-person arms visible independently of primary-space player bodies. Isolate local-body
  texture categories so shared-texture players and ragdolls stay visible, and add translated RTX-tab
  controls for local-player shadows and body height ([ADR 0043](docs/decisions/0043-player-body-viewmodel-and-shadows.md)).

- Loader 0.8.0 automatically archives a recognized prior RTXLauncher/Remix installation before
  deploying the shipment. Restore ten known legacy-modified Steam files from verified vanilla
  copies, archive obsolete runtime/addon files and factory configs, and preserve user.conf,
  personal mods and data. Backup and replacement share the crash-recoverable deployment
  transaction; uninstall retains the legacy archive ([ADR 0042](docs/decisions/0042-legacy-remix-migration.md)).

- Keep Lua sidecar documentation in source inputs and out of deployed addon scripts, fixing GMod trying to include `procedural_shard.lua.md` as an entity script.
- Fix Hotloader's unknown `DepthWrite` shader errors on RTX Remix: initialize backend detection before material registration, avoid unsupported depth clones/passes on the fixed-function path, and retain normal Source depth rendering ([ADR 0041](docs/decisions/0041-hotloader-remix-depth-materials.md)).
- Native map glass (`func_breakable`, including Modern House) now leaves scattered, persistent, networked physics shards when it breaks. Preserve native health and outputs, support horizontal/rotated panes, bound the debris pile, and batch late-join mesh updates ([ADR 0040](docs/decisions/0040-native-map-glass-debris.md)).
- Loader 0.7.0 presents deployed native Workshop packages through inert display archives: suppress their mount/whitelist warnings, show blue addon cards and the normal Workshop description. Steam/depot files and GMod's whitelist stay unchanged ([ADR 0039](docs/decisions/0039-native-package-addon-presentation.md)). The Workshop publisher can retry one reviewed build whose stale Steam process check fails, after real Steam API initialization succeeds.
- Complete the six-language companion and bundled RTX interfaces; add Korean to Destruction and
  separate Traditional Chinese to the remaining add-ons. Fix ambiguous material labels, untranslated
  motion-wheel states, weather status and migration buttons, and unclear terminology. Package/runtime builds now reject
  incomplete catalogs; new checks exercise language selection, placeholders and metadata updates.

### Fixed (emergency: frame generation off by default)

- **The RTX package no longer turns DLSS frame generation on at 3x**
  ([ADR 0037](docs/decisions/0037-frame-generation-off-by-default.md)). The classic install's settings,
  made on an RTX 5090, set DLSS-G with two generated frames, which crashed RTX 30, RTX 40 and AMD GPUs at
  start; Remix's menu hides the multiplier where multi-frame generation is unsupported, so RTX 40 players
  could not lower it. The package's Remix layer now has frame generation off and one generated frame (2x)
  for whoever turns DLSS-G on; RTX 50 players raise it in Remix's menu. `tools/remix_defaults.py` forces
  these three options whatever the classic install has.

### Fixed (R3-017: the package's Remix settings on every GPU; loader 0.6.0)

- **The runtime reads the package's Remix layers from short copies**
  ([ADR 0036](docs/decisions/0036-remix-layers-as-short-copies.md)). The runtime ignores a
  `DXVK_CONFIG_FILE` of 260 characters or more and then loads `dxvk.conf` alone; the published
  package's list was 237-241 characters on an NVIDIA GPU and 273-277 without one, so on AMD and Intel
  GPUs an RTX session ran without the package's settings. Each RTX start now writes the package's
  layers, byte for byte, to `native-loader\remix\dxvk-<n>.conf` (and `rtx-<n>.conf`) and lists those:
  73 characters, 109 without an NVIDIA GPU, whatever the version. `status.json` `activation.layer_copies`
  and `nlctl activation` give each copy's source; a copy that cannot be written falls back to its
  source with a note. `install-loader.ps1 -RemoveState` removes the copies.
- **`install-loader.ps1` keeps its rollback copies as byte arrays.** `$x = if (...) { ReadAllBytes }`
  enumerated the old DLL and PDB into arrays of boxed bytes: over a gigabyte for a Debug build's 35 MB
  PDB, 3.1 GB at the peak of the installer's tests, which failed with `OutOfMemoryException` while a
  game held most of the machine's memory. Now 236 MB at the peak.

### Changed (restore automatically; loader 0.6.0, R3-001)

- **The package's files are put back** ([ADR 0035](docs/decisions/0035-restore-automatically.md), the
  user's decision on R3-001). A `replace-owned` file the loader placed that changed since is replaced
  by the package's copy at the next start, also when the package has a new version; the changed copy
  is kept in `native-loader\backup\edits\<transaction>\`. Until now it stayed in place for good.
- **A file in a package's way is taken over** instead of stopping the package: it is kept in
  `native-loader\backup\originals\` (journal `originals`) and put back once no generation names its
  path, at once when its Workshop item is unsubscribed, and at `nlctl uninstall`. An identical file is
  still adopted, until it changes or a new version differs. Reports show `put-back`, `take-over` and
  `restore-original`. AGENTS.md rule 3 reads accordingly.
- **A module's `load_first` files load only as the loader deployed them** (journal record, size and
  time), with RTX and without; otherwise a session note says why one was left out (R3-001).
- **`install-loader.ps1` keeps a foreign `winmm.dll`** (another mod's loader) with its PDB in
  `native-loader\original\` and puts it back at `-Uninstall`, instead of refusing to install. The
  player README says to keep a copy before extracting the zip over one.

### Fixed (R3-016: limbs in bind pose on Modern House)

- **Modern House RTX** (test item 3829275998) no longer sets `r_forcehwlight 1`. With it, the RTX
  fixes light every model on the GPU, and with `r_forcehwskin 0` Source then skins a model without a
  `.sw.vtx` through a fixed-function path that never sets the vertex-blend state Remix reads, so the
  model was drawn rigid on its first bone: limbs, clothes and hair around the pelvis (new HSR models,
  ragdolls, the player). Found in the live game with a runtime probe; the item was updated.

### Fixed (review R3: robustness, stability, bugs; [triage](docs/handover/R3-triage.md))

- **Unpacking `packages/`** checks every file it keeps by SHA-256, not by size and time (R3-003), and
  refuses links and junctions anywhere in `out\inputs` before the first write, so its clean-up can no
  longer delete files elsewhere (R3-006). **Importing** hashes every source, so a change that keeps
  a file's size and time is stored, and refuses a source changed since the packager's inventory
  (R3-007); the index is written atomically.
- **The combiner** checks every part's file paths before writing anything: an absolute path in a
  part's manifest had emptied that file outside the package (R3-008).
- **Publishing** builds from the checkout that has the pushed commit checked out (`--commit`, which
  every hook passes): a push of `main` from a worktree on another branch had built that worktree's
  package (R3-004). The publish lock is a Windows file lock held for the whole run, so two runs can no
  longer both take it (R3-005).
- **The runtime build** (`runtime/build_runtime.ps1`) compares the worktree exactly with what it
  should hold, and `tools/check_repo.py` fails while `runtime/` differs from what the stored
  `d3d9.dll` was built from (R3-014, [ADR 0034](docs/decisions/0034-the-runtimes-build-inputs-recorded.md)).
  That check found the shipped runtime built with NVAPI R615, three uncommitted RTXDI shader changes
  and the DLSS and SHARC SDK clones, none of which `runtime/patches` held; `runtime/base.json` and
  `runtime/submodules/rtxdi.patch` now record them. `-Verify` checks a worktree without building.
- **Clearing the weather** ("leave to Remix") puts every option the weather set back to rtx.conf's
  value, or what Remix has without it, instead of leaving the last preset in place (R3-009).
- **The sky moves smoothly:** it updates 50 times a second instead of 4 (`nativeloader_sky_interval`,
  default 0.02 s, 0 for every frame; a slider under "Sky and weather", in all six languages), and the
  rain's fade under a roof follows the time passed (R3-015, the user's).
- **Licences travel with the package:** Model Hotloader's licence and its 27 libraries' licence texts,
  Character Motion Importer's licence, and the RTX fixes' GPL-2.0 text, beside their add-ons
  (`--add-to-addon` in `package_content.py` and `package_fixes.py`; R3-011).
- `install-loader.ps1 -DefaultConfig` checks the default settings before installing and writes them
  inside the same rollback (R3-012). `poc_session.py --workshop` waits up to 20 s for a remount after
  a partial first Workshop mount (R3-013).

### Changed (one repository builds everything: the package's inputs in Git LFS)

- **This repository alone builds the RTX package**
  ([ADR 0033](docs/decisions/0033-one-repository-package-inputs-in-git-lfs.md)). Every input of its ten
  parts now lives in [`packages/`](packages/README.md): text as it is, binaries xz-compressed in Git LFS
  (1.8 GB stored in 0.6 GB), each part indexed with sizes, SHA-256s, times and where it came from.
  `tools/workshop.json` names only paths in this repository. The first build from `packages/` gave the
  published package byte for byte, so the item did not change.
  - **New tools:** [`tools/inputs.py`](tools/inputs.py.md) (import from a packager's inventory,
    unpack into `out\inputs`, verify, also against LFS pointers) and
    [`tools/build_package.py`](tools/build_package.py.md) (the package into `out\dist`, optionally
    compared with the item's upload). `tools\workflow.ps1 -Package` runs it after the Release checks.
  - **CI:** [`.github/workflows/package.yml`](.github/workflows/package.yml) builds the package from
    `packages/` on changes to its inputs and by hand, with the LFS objects cached between runs.
  - **The runtime fork's changes are [`runtime/patches`](runtime/README.md)**, four `format-patch` files
    against the fork commit in `runtime/base.json` (the snapshot, the translated menus, the glossaries,
    the sky). [`runtime/build_runtime.ps1`](runtime/build_runtime.ps1.md) applies them in a fork
    worktree, builds twice and imports `d3d9.dll`; nothing is pushed to the fork any more.
  - **The sky texture tools** moved from scratch into [`tools/sky`](tools/sky/make_moon_textures.py.md).
  - **No more hooks in other repositories:** the ones ADR 0024 put in the five add-ons' repositories
    were removed and `--install-source-hooks` is gone. An add-on's new version reaches the item by an
    import here.
  - **The hooks run Git LFS's steps** (`pre-push` uploads the LFS files first and refuses a push
    without git-lfs). Reinstall them in every clone: `python tools\publish_workshop.py --install-hooks`.
  - AGENTS.md rules 6 and 7 changed with it: binaries only in `packages/`, through the import; the RTX
    fixes vendored unmodified with their GPL-2.0 licence.

### Added (the real Moon and night sky, eclipses, fog presets; runtime-b6)

- **The real Moon, the real night sky, and lunar and solar eclipses**
  ([ADR 0032](docs/decisions/0032-real-moon-stars-eclipses-and-fog-presets.md)). The RTX package's
  runtime part is now `out\packages\sky\runtime-b6.gma`: runtime-b5 with a `d3d9.dll` from the runtime
  fork's branch `claude/sky-night` and an `atmosphere` folder beside it, with the credits in
  `CREDITS.txt`:
  - the Moon's albedo and relief maps, from NASA's Scientific Visualization Studio;
  - the night sky's star, galaxy and nebula layers, from the Skyrim mod Night Sky HD LE by
    PraedythXVI (its permissions allow reuse with credit), its nebulae edited from Era-7's free
    nebula images (used with permission).
  - **The Moon** has the real Moon's face, lit as a sphere from the sun's side of the sky, its relief
    showing along the terminator and earthshine on the night side. "Moon" has eight phases now,
    waxing and waning.
  - **The night sky** is a sharp image of small stars, a galaxy band, nebulae and constellations,
    drawn the way the Skyrim mod draws it, turning with the hour, the season and the map's north.
    "Night sky" switches back to the procedural stars. Under the image the weather's airglow drops
    to 5 %, so space between the nebulae is dark as in Skyrim. The image adds about 220 MB of GPU
    memory while it is on.
  - **The Moon's shadow edge stays smooth** close up: it follows the sphere, softened over about two
    pixels, the companion sets the relief to 0.6, and the sky's textures pick their mips the way the
    materials do under DLSS. Zoomed in to a few degrees the Moon still shows small blocks.
  - **Eclipses.** "Eclipse" (none, lunar, solar) and "Eclipse progress" (0 first contact to 100 the
    middle) in "Sky and weather".
    - A lunar eclipse darkens the full moon through the penumbra and turns it copper red in the
      umbra (total from 70), and the moonlight dims and reddens with it.
    - A solar eclipse covers a drawn sun disc and dims the daylight. At totality (from 90) it shows
      the corona and the stars.
    - Choosing one moves the clock to midnight or noon if the sun is on the wrong side of the horizon.
  - **Fog presets under Remix settings.** "Fog" offers Remix's own volumetric presets (Remix default,
    heavy fog, light fog, mist, haze, dust, smoke), applied as Remix's menu applies them. While one is
    chosen the weather leaves the fog alone.
  - The guide's settings page describes them, in the six languages too.
  - **Shaders compile on every hardware thread but two.** The classic install's `dxvk.conf` held
    `dxvk.numCompilerThreads = 1`, so a first start (or one after a runtime update) showed "Compiling
    shaders" for minutes. runtime-b6 adds a second dxvk layer, `02_compiler_threads.conf`, with `-2`.
    The fork now reads a negative count as "all threads but that many": 30 workers on a 32-thread CPU.
  - Facts and measurements: [RESEARCH.md](docs/RESEARCH.md) section 29.

### Added (sky and weather)

- **A physical sky with a time of day and weather** ([ADR 0031](docs/decisions/0031-physical-sky-time-and-weather.md)).
  RTX sessions now use the runtime's physical sky instead of a frozen afternoon. The companion's new
  module ([`nativeloader_sky.lua`](companion/nativeloader/lua/autorun/nativeloader_sky.lua.md)) adds
  "Sky and weather" to the RTX Remix tab:
  - **Sun, moon and stars from one clock.** The sun, the moon of a chosen phase and the stars are
    placed for a time of day and a season at latitude 40 ([`sky_model.lua`](companion/nativeloader/lua/nativeloader/sky_model.lua.md)).
    By default the sky follows the map's own sun (its `light_environment`): the time at which the sun
    stands that high, turned to stand where the map's does. Maps whose sky is named for the night start
    at night.
  - **Choosing.** A time of day, the sun's direction, the season, the moon, and buttons for sunrise,
    morning, noon, sunset and night. The clock can run (`nativeloader_sky_time_passes`,
    `nativeloader_sky_day_minutes`). Console: `nativeloader_sky_time sunset|noon|18:30|...`,
    `nativeloader_sky_status`, `nativeloader_sky_reset`.
  - **Weather.** The runtime's twelve presets, from clear to thunderstorm, snow, blizzard, sandstorm
    and smog, blended over a chosen time with their slow variation of cloud cover and wind. They are
    generated from the fork by [`tools/weather_presets.py`](tools/weather_presets.py.md).
  - **Scaled for GMod's maps.** Fog is set from a visibility in real metres, rain and snow fall
    around the player, and they fade out under a roof.
  - **Other changes to the look.** Cumulus-shaped cloud shadows move over the ground again. The moon
    is about three times its real size instead of seven, with its moonlight kept. That light fades
    in with the twilight, so a rising moon no longer lights the map orange at dusk.
  - **Modern House RTX** keeps its own sky on `modern_house` unless the player changes a sky setting.
  - "Remix settings" loses sun height, sun direction, clouds, fog distance and fog scattering: the new
    panel and the weather own them now. Saved values of those settings are no longer applied.
  - Translated into the six languages.
- **`poc_session.py --lua FILE` and `--lua-shots`**: a client Lua file sent through the console, which
  paces its own screenshots (`NL_SHOT <label>`, answered with `nl_shot_taken`), so one session can
  tour many views or settings.

### Added (round 8; loader 0.5.0)

- **ReShade in RTX sessions** ([ADR 0028](docs/decisions/0028-reshade-in-rtx-sessions.md)). RTX Remix
  draws through Vulkan, so a ReShade installed for Direct3D 9 has nothing to work on with RTX.
  - The Direct3D 9 ReShade (`bin\win64\d3d9.dll`) never loads into an RTX session: the game binds the
    runtime's `d3d9.dll`, preloaded at the entry point. Its files are never written, so without RTX
    it works exactly as before.
  - The RTX package carries ReShade 6.8.0 (by crosire, BSD 3-clause), unchanged from the official
    setup, as the Vulkan layer `VK_LAYER_nativeloader_reshade` ([`package_reshade.py`](tools/package_reshade.py.md),
    manifest section `reshade`, kind `reshade`).
  - In RTX sessions the bootstrap enables it (`remix.reshade`: `"auto"`, the default, when the game
    has a ReShade or RTX sessions have settings of their own; `"on"`; `"off"`), with its own settings
    folder `native-loader\reshade`. The first RTX session copies the game's `ReShade.ini` there, paths
    made absolute and presets copied; later sessions keep it. `status.json` `activation.reshade` and
    `nlctl activation` say what happened.
  - The RTX package now needs loader 0.5.0.
- **The companion in six languages** ([ADR 0029](docs/decisions/0029-companion-translations.md)): the
  RTX Remix tab, the guide and the update notice in Simplified and Traditional Chinese, Japanese,
  Korean, French and Russian. The language follows Garry's Mod's; "Start here" can choose another
  (`nativeloader_language`). The text is in gettext files in [`companion/i18n`](companion/i18n/README.md)
  for review; [`companion_i18n.py`](tools/companion_i18n.py.md) makes and checks them, and the RTX
  package's build puts them into the add-on.
- **`poc_session.py run --fps SECONDS`** times every frame in the game (a client `PostRender` hook)
  and records frames, the frame rate, the median, 99th-percentile and longest frame.
- **Computers without an NVIDIA GPU start from Remix's own preset** ([ADR 0030](docs/decisions/0030-non-nvidia-gpus-and-late-runtime-dlls.md)).
  The package's classic settings pin the Custom preset, tuned for an RTX 5090. With no NVIDIA adapter
  (DXGI), the bootstrap adds `native-loader\remix\non-nvidia.conf` (`rtx.graphicsPreset = 5`) above the
  package's layers and below the user's own files. NVIDIA systems see no change. The player README
  says what was tried on AMD: a Ryzen's integrated Radeon loses its GPU about a minute into an RTX
  session (RESEARCH.md section 27); no Radeon card was available.

### Fixed (round 8)

- **FSR and the Neural Radiance Cache never loaded under the loader** (since M5, ADR 0030). The
  runtime loads `amd_fidelityfx_vk.dll` and CUDA's `cudart64_13.dll`, `nvrtc64_*.dll` and
  `nvrtc-builtins64_*.dll` late, by bare name. By then no search finds the runtime folder: the process's
  `PATH`, where the loader had put it, has been rewritten without it (the Steam folder in front), and
  the game's standard search never reads `AddDllDirectory` folders. The Remix log said "FSR ... could
  not be loaded" and "Failed to initialize NRC" in every loader session. The bootstrap now loads these
  four right after the runtime, by absolute path, and the late loads bind to them (`status.json`
  `activation.preloaded`). AMD players get FSR; NVIDIA players get NRC back, as in the classic install.
- **Labels of the RTX Remix tab no longer cut off**: "Post effects", the fog sliders, the guard and the
  language choice have short labels, with the rest on a help line.
- **The Workshop publish checks packages with the main checkout's built `nlctl.exe`**, so the merge of
  round 8 failed to publish until that build knew the `reshade` manifest key. AGENTS.md rule 5 and
  `publish_workshop.py.md` now say to build Release in the main checkout after a manifest change.

### Added (the RTX Remix menus in six more languages)

- **The Remix menus (Alt+X) in Simplified Chinese, Traditional Chinese, Japanese, Korean, French and
  Russian.** The RTX package's runtime part is now `out\packages\i18n\runtime-b5.gma`: runtime-b4 with
  a `d3d9.dll` built from the runtime fork's branch `claude/remix-i18n`.
  - A language combo at the top of the graphics settings window's General tab and of the developer
    menu (`rtx.gui.language`, English by default; **Save Settings** keeps it in `user.conf`). The menus
    switch at the next frame.
  - Translated: labels, buttons, headers, combo entries, messages, tooltips, and the descriptions of
    the options the menus show (3,293 messages). The text is one UTF-8 `.po` file per language in the
    fork's `i18n` folder, which the build embeds: an edited file is in the next build.
  - Chinese, Japanese and Korean glyphs come from subsets of Noto Sans SC, TC, JP and KR (SIL Open
    Font License 1.1); the font atlas holds only the selected language's glyphs.
  - Facts and measurements: [RESEARCH.md](docs/RESEARCH.md) section 25.

### Changed (the seventh field round; loader 0.4.0)

- **Content packages from any subscribed Workshop item load without the allowlist**
  ([ADR 0027](docs/decisions/0027-content-packages-from-any-subscription.md)). Players cannot change
  the allowlist after installing, so a PBR package someone else publishes (such as 3829348717) never
  loaded.
  - Start-up now opens every subscribed item whose `.gma` lists `native/manifest.json`.
  - Such a package may hold only Remix mods (USD, textures, MDL) and Lua add-ons (GMod's Workshop
    whitelist). One with native code is skipped with a reason telling how to allowlist it; native code
    still comes only from `allow.workshop` (the RTX item).
  - `"allow": {"subscribed_content": false}` turns it off. Deployed content keeps keep-last-good, and
    unsubscribing or disabling the item removes it.
  - The subscriptions are read from the library the game sits in. Steam's library list is used only
    for an allowlisted Workshop item, so a game copied elsewhere scans none.
  - `nlctl plan` marks such candidates as "(subscribed, content only)".

### Fixed (the seventh field round)

- **"Disabling motion blur will break addons' effects..." every second.** Draconic Base (1847505933)
  checks motion blur once a second and asks for it again; the RTX session guard keeps it off for
  Remix, so the line came back every second. In RTX sessions, Lua that reads `mat_motion_blur_enabled`
  (through `GetConVar`, which `GetConVarNumber` also uses) now sees it on, while the engine keeps it off.
  Measured on the PoC with Workshop add-ons: no such line in a whole session, and no Lua errors.
- **`poc_session.py run --workshop` no longer loads a map before the Workshop is mounted.** A map
  requested while GMod still fetched the ~755 subscriptions waited on the fetch, and the game stopped
  answering (or exited -1). The run now starts at the menu, waits for the second "Mounted N of M
  workshop addons!" and a quiet log, then sends `map`.

### Fixed (the sixth field round)

- **Model Hotloader no longer warns about its runtime in RTX sessions**
  ([ADR 0026](docs/decisions/0026-addon-file-from-its-repository.md)). It printed "Missing
  bin/win64/mmdhl_runtime_win64.dll" and "The loaded runtime DLL is not the file that was checked" on
  both realms in every session, because its check looked only in `bin\win64` while the loader loads the
  runtime from `garrysmod\lua\bin`.
  - The check now accepts the copy in `lua\bin` when the game loaded that copy. That fix is commit
    `bed4582` on Model Hotloader's `main`, pushed at the user's request.
  - The RTX package takes that one file from there until the classic install has it.
  - Measured on the PoC: no runtime warning, the native module live on both realms
    ([RESEARCH.md](docs/RESEARCH.md) section 23).
- **`package_content.py --addon-file PATH FILE`:** one file of a bundled add-on from elsewhere. Only a
  file the add-on has can be replaced, and FILE counts as a publish input.
- **Commits in the add-ons' and the fork's repositories now update the Workshop item.** The source
  hooks of round 4 ran `publish_workshop.py` with git's hook environment (`GIT_DIR`, `GIT_INDEX_FILE`),
  which pointed its git calls at the source repository.
  - Every such run therefore refused ("uncommitted changes in the packaging inputs") and left its log
    in that repository's `out\workshop\logs`. Found when the Model Hotloader fix was committed.
  - The script now drops git's repository-local variables first.

### Changed (the fifth field round; loader 0.3.1)

- **Unsubscribing from a Workshop item uninstalls its package**
  ([ADR 0025](docs/decisions/0025-unsubscribe-removes-the-package.md)). Before, RTX Remix kept running
  after an unsubscribe, without updates: keep-last-good took the missing item for a download in
  progress.
  - Discovery now marks an item unsubscribed when `appworkshop_4000.acf` lists it in neither
    `WorkshopItemsInstalled` nor `WorkshopItemDetails` and its folder is gone. That is what Steam leaves
    once it cleans up, at the next launch from Steam, before the game starts
    ([RESEARCH.md](docs/RESEARCH.md) section 22).
  - Start-up treats that as the user's removal, like an item disabled in GMod's addon list.
  - The deployer keeps no rollback copy of such a package. Its payload folders and the root files it
    moves aside are deleted in the same run, so nothing of the package is left.
  - Files the user changed after the loader placed them stay, as on every removal.
  - Tested with unit cases, the synthetic activation test, and a kill or a failure at every change
    (`nl_tests_faults_unsubscribe`).

### Added (the fourth field round; loader 0.3.0)

- **The RTX package bundles the user's five add-ons**
  ([ADR 0024](docs/decisions/0024-bundled-addons-and-module-dependencies.md)):
  - Model Hotloader 2.3.1 with its binary modules, runtime, worker and CoACD;
  - Advanced Material Editor with its RTX bridge module;
  - Advanced Bodygroup Tool, Procedural Bodygroup Destruction and the Character Motion Importer.

  Each is a part of `workshop.json` rebuilt from its source at every publish. Commits in their
  repositories, and on any branch of the fixes fork and of Model Hotloader's repository, start a
  publish (`publish_workshop.py --install-source-hooks`). The fixes module another session rebuilt
  with a tuned visibility rule ships the same way.
- **Module dependencies (loader 0.3.0):** a manifest's `module_dependencies` names files a binary
  module needs loaded first. Model Hotloader's modules import `mmdhl_runtime_win64.dll`, which Windows
  looks for next to `gmod.exe`. The bootstrap loads it from `garrysmod\lua\bin` by absolute path just
  before the game loads the module, in every session, so nothing goes into `bin\win64`. Reported in
  `status.json` and `session.json`; tested in the synthetic M5 session test.
- **`package_content.py`:**
  - add-ons as gmad publishes them (GMod's whitelist and the add-on's `addon.json` ignore list);
  - `--addon-as` for another folder name, and `--ignore`;
  - `--lua-bin` for binary modules, and `--load-first` for their runtimes;
  - hard links only with `--link`.
- **`package_workshop.py`** merges `module_dependencies`.

### Fixed (the third field round)

- **The player's own model was drawn in first person again** (the pseudo player). The classic
  install's `server.vdf` keeps stale `1`s for `rtx_pseudoplayer`, `rtx_pseudoweapon` and
  `rtx_disablevertexlighting`, against `0` in its `client.vdf`. In single-player both realms share
  these variables, so applying the server table switched the pseudo player back on.
  - The generated table now keeps a name saved for both realms in its client table only.
  - Version 3 applies the corrected values once more, where they are still at their defaults.
  - [RESEARCH.md](docs/RESEARCH.md) section 20.

### Added (the third field round)

- **The Emissives Remix mod ships in the RTX package**
  ([ADR 0023](docs/decisions/0023-content-packages-and-modern-house-item.md)). HL2's fluorescent tube
  lights (gm_construct's basement and elsewhere) now light their rooms: measured twice as bright as
  without it. The classic install's Water mod does not ship: its textures are on the ignore list, so it
  never draws.
- **The user's `Remove_halo` add-on ships in the RTX package**: in RTX sessions `halo.Add` does
  nothing, so no add-on creates halos. It is rebuilt from the user's folder at every publish
  (`publish_workshop.py` gains the `package_content` builder).
- **`tools/package_content.py`:** content packages, Lua add-on folders and Remix mod folders with no
  native code. For an archive alone it hard-links its work folder, so gigabytes of textures are not
  copied twice.
- **Modern House RTX as its own package**, `modern-house-rtx` (the remaster's Remix mod and Lua,
  3.3 GB). It is uploaded as the hidden Workshop test item 3829275998, subscribed, and played in the
  field install from there.

### Fixed (the second field round: rendering parity with the classic install)

- **Remix settings saved in the menu came back at the next start.** In the runtime fork the first
  entry of a layer list is the strongest, so the package's layer beat the player's saved `rtx.conf`
  ([ADR 0021](docs/decisions/0021-remix-defaults-in-one-low-layer.md)).
  - The package now ships its Remix defaults as one low `DXVK_CONFIG_FILE` layer and leaves
    `DXVK_RTX_CONFIG_FILE` unset.
  - The player's `rtx.conf` and `user.conf` now win.
- **The classic RTX install's settings are now the defaults**
  ([ADR 0020](docs/decisions/0020-classic-rtx-settings-as-defaults.md)).
  - Its `dxvk.conf`, `rtx.conf` and `user.conf` are merged into that layer
    (`tools\remix_defaults.py`). Texture-hash lists combine as Remix layers do.
  - The RTX add-ons' settings get the classic values once, where still at their defaults (companion,
    `tools\classic_defaults.py`). Examples: no pseudo player or pseudo weapon, the light updater
    instead of hundreds of API map lights, and the classic flashlight and water.
  - This fixes the MMD player model drawn in first person through the pseudo player, the fog-filled
    pool rooms, and the colour cast.
- **The runtime is forced windowed** (`DXVK_FORCE_WINDOWED=1` in the package), so even an in-game
  switch to fullscreen cannot reach the crash of ADR 0018.

### Added (the second field round)

- **A guard for RTX sessions in the companion**
  ([ADR 0022](docs/decisions/0022-companion-rtx-session-guard.md)). Lua from other add-ons can no
  longer undo the session's settings or switch motion blur on (FPS Boost, Draconic Base). Stock
  post-processing no longer paints over the path-traced image. `nativeloader_guard 0` turns it off.
- **One "RTX Remix" spawn-menu tab.** The RTX add-ons' panels are gathered there, with "Start here"
  and "Remix settings" (preset, upscaler, DLSS, frame generation, indirect lighting, bounces, fog,
  sky, sun, clouds, post effects). Those settings are kept across sessions.
- **An in-game guide** (`nativeloader_guide`, opens once). It covers the Remix menu and how settings
  persist, the classic defaults, lights, and troubleshooting with the log files.
- **The companion reports whether the RTX fixes reached the Remix API** ("Remix API: ready").
- **The RTX debug module ships with its add-on** (`rtx_debug`; `package_fixes.py --with-debug-module`).
- **Loader:** a layer list of 260 characters or more, which the runtime would ignore, is reported in
  the session notes.
- **`poc_session.py`:**
  - `--change-map` loads a mounted Workshop map without a save;
  - `--mount-workshop` takes several items;
  - `--no-window` uses the game's own window settings;
  - console commands wait for the console to go quiet.

### Fixed (the first field test of the release bundle; loader 0.2.1)

- **RTX sessions crashed to the desktop about 9 s after start** when the game ran in exclusive
  fullscreen. The Remix runtime crashes in its window procedure when the engine switches the
  fullscreen device; reproduced on the PoC with the field's launch options.
  - The loader now starts RTX sessions in a borderless window the size of the primary display:
    `-windowed -noborder -w <width> -h <height>`, as RTXLauncher does.
  - A window mode in the player's launch options is used as it is
    ([ADR 0018](docs/decisions/0018-rtx-sessions-in-a-borderless-window.md)).
  - The loader version is 0.2.1.

### Added (local build workflow)

- **`tools\workflow.ps1`** runs CI's build job on this machine: the Release checks (or `-SkipTests`),
  then the end-user bundle in `out\dist`. `-Install <game root>` puts the build into a game.
- **`install-loader.ps1 -ReplaceUntracked`** replaces a loader no receipt records, such as a bundle
  extracted by hand. It keeps a copy in `native-loader\replaced` first.

### Changed (rules)

- **Agents push `main` and update the project's Workshop items without asking** (the user,
  2026-10-28; [ADR 0019](docs/decisions/0019-agents-push-main-and-update-workshop.md)). Other branches,
  tags, force pushes and item visibility still need the user.

### Fixed (CI's first run)

- **`nl_activation_integration` failed on GitHub's runner** (run 40779899329).
  - The test read `nlctl`'s UTF-8 output in the runner's code page, cp1252. A non-ASCII config-file
    name came back garbled, so the CLI's plan seemed to differ from start-up's. The loader was right.
  - Tests now read `nlctl` and the C++ test hosts as UTF-8, and open journals as UTF-8.
  - With text decoded as cp1252, the test passes all 17 cases.
- **The workflow uses the Node 24 versions of its actions** (checkout v5, setup-python v6,
  upload-artifact v6, download-artifact v7). This ends GitHub's Node 20 deprecation warning.

### Added (CI and the release bundle, ADR 0017)

- **GitHub Actions** (`.github/workflows/build.yml`) builds `winmm.dll` on every push of `main`, every
  pull request, and on demand.
  - It runs `tools\test.ps1 -Config Release` on `windows-2022` and keeps the end-user bundle as an
    artifact.
  - A `v*` tag makes a GitHub release with it.
- **The end-user bundle** (`tools/package_loader.py`): a zip to extract into the Garry's Mod folder,
  holding `bin\win64\winmm.dll`, a default `native-loader\config.json` that allows Workshop item
  3829070317, and a README. The PDB ships in a symbols zip. Tested as a player would use it on the
  PoC: the loader found the item by itself, deployed it and activated RTX.
- **`install-loader.ps1 -DefaultConfig`** writes the same default config for a developer install,
  never over an existing one.

### Added (the Workshop distribution item, ADR 0016)

- **Workshop item 3829070317 now carries the RTX package subscribers use.** It is one combined
  package, `gmod-rtx-remix`: the RTX Remix runtime (runtime B, as tested in M5, M7 and R1) and the
  RTX fixes with the Lua companion. A subscriber needs only the loader's `winmm.dll`, a
  `config.json` that allowlists the item, and the subscription.
  - **First upload,** 2026-10-28: version `0.0.0-dev.20261028213205+1e486ed0`, 1,426,861,733 bytes.
  - **Checked as a subscriber** would get it, on the PoC: Steam's download was byte-identical. The
    loader deployed it from the Workshop folder. RTX on path-traced (7 of 7 patch sets, the shader
    override, 33 session variables). RTX off was vanilla, with the 9 add-on folders hidden. All
    depot files were OK afterwards.
- `tools/package_workshop.py` merges native packages into one, from folders or `.gma` archives.
- `tools/publish_workshop.py` builds the package from `tools/workshop.json` and uploads it with
  `gmpublish` only when its content changed. Its git hooks run it in the background after commits
  and merges on `main` and before pushes of `main`.

### Added (M6 follow-up: the Workshop route, tested)

- A private Workshop upload test, run with the user's approval.
  - **Upload:** GMod's `gmpublish` accepted a native package packed with `tools/gmapack`.
  - **Download:** Steam served it back byte for byte.
  - **Deploy:** the loader deployed it from Steam's Workshop folder.
  - **Update:** an update deployed at the next start.

  GMod itself does not mount an archive holding native files, so such a package's Lua comes through
  the loader's add-on folders ([ADR 0015](docs/decisions/0015-workshop-route-for-native-packages.md),
  superseding part of ADR 0012; ADR 0011 confirmed by the user).
- `tools/gmapack` is recorded as the user's own code under this repo's MIT licence (R1-025).
- **Corrected:** GMod's Steam Workshop rules do not forbid DLLs or other runtime files; they have no
  rule about file types. The wiki's `.dll`/`.exe` list describes what `gmad.exe` packs. ADR 0012
  (in a correction note), ADR 0015, the M6 report, the R1 triage and the roadmap had said otherwise.
- **New rule (AGENTS.md rule 5, the user's instruction):** agents may upload and update hidden test
  items for this project on the Workshop without asking. Nothing on the Workshop is removed or deleted
  until the user says the project is done, so test item 3829070317 stays. The earlier advice to delete
  it is withdrawn.

### Changed (R1: whole-repo review)

Codex reviewed the whole repository and reported 29 findings. All of them are triaged and fixed, or
answered ([R1 report](docs/handover/R1-report.md), [triage](docs/handover/R1-triage.md),
[ADR 0014](docs/decisions/0014-r1-hardening.md)).

- **Package areas are narrower.**
  - `garrysmod/cfg` is no longer a package area: it holds 18 of Steam's files, and a package could
    recreate one that was missing.
  - In `rtx-remix/mods`, `garrysmod/addons` and `garrysmod/data`, every file must be inside a named
    folder.
- **Activation checks deployed files.** It checks the journaled size and time of every runtime,
  config-layer and override file. A file changed since deployment is not loaded.
- **The session-variable restore keeps the user's changes.** It runs only with a readable journal, and
  puts a value back only while `config.cfg` still holds what the RTX session set.
  `session_cvars.json` is schema 2; schema 1 is still read.
- **`uninstall-loader.ps1 -RemoveConfig` keeps changed files.** It deletes the loader's own files
  only. A payload file the user changed stays, and a warning lists it.
- **`tools\test.ps1` builds first**, so the Python tests' native cross-checks run.
  **`tools\build.ps1`** puts the caller's environment back when it ends.
- **`field_snapshot.py`** (snapshot schema 3):
  - rollback never deletes; an entry it cannot move stays and is listed;
  - nothing is written through a link;
  - every saved copy is checked before anything changes;
  - the registry is pruned only after a verified import;
  - a Steam-managed install needs its depot manifests (or `--no-depot-check`), and Steam's files are
    never written back;
  - `native-loader/config.json` is kept;
  - older snapshots are refused.
- **`poc_session.py`:**
  - it sends client Lua through the console, hex-encoded, and writes nothing into an install;
  - it ends only the game it started, and that game's children;
  - `install` refuses to replace a different `config.json` without `--replace-config`, which backs
    it up first.
- **The packagers** refuse files that look private (`user.conf`, logs, `.env`, dumps) unless
  `--allow-private` names them, and write an inventory beside each output. Map compile logs are left
  out of the fixes package as junk.
- **`verify_install.py`** fails a depot path that passes through a link, and a depot file it can
  check only by size. **`poc_parity.py`** keeps every path inside the PoC.

### Fixed (R1: whole-repo review)

- `loader.log` appends and `session.json` are never written through a junction or link.
- Module hooks:
  - they stay safe while they are being removed, and after a failed install;
  - slots are recorded before they change;
  - import tables without a name table are hooked by address;
  - every PE offset is bounds-checked.
- `session.json` now has `utc` and `notes`, and each override entry has `module`, which the companion
  was already reading.
- PowerShell started by the Python tools no longer inherits PowerShell 7's `PSModulePath`, which made
  `install-loader.ps1` fail under Windows PowerShell 5.1.
- Three Python test files keep their scratch under `out\tmp` when run directly.

### Added (M7: field install)

- Field test on the user's install ([M7 report](docs/handover/M7-report.md)): RTX on next to the
  user's DXVK `d3d9.dll` and `bin\win64\vulkan-1.dll` (the package's and System32's were loaded), RTX
  off identical to the no-loader baseline, MMD Hot Loader unaffected, and a clean one-command rollback.
- `tools/field_snapshot.py`: a snapshot of what the loader and a test session can change in a real
  install (every non-depot file in the folders packages and sessions write to, by copy: the user's
  DXVK `d3d9.dll`, `vulkan-1.dll`, MMD Hot Loader and Jolt files, configs, logs, databases; folder
  listings; size and time of everything below `garrysmod/data` and `garrysmod/settings`; GMod's
  shared registry key), and a one-command rollback: uninstall, move whatever is new into the
  snapshot's debris folder (links moved, never followed), write changed files back in place (hard
  links hold), make the registry key equal to the export again, then check listings, hashes, registry
  and depot files. Tests in `tools/tests/test_field_snapshot.py` on a synthetic install.

### Added (M6: Workshop route)

- Distribution route ([ADR 0012](docs/decisions/0012-distribution-route.md)): native packages are
  released as downloads and allowlisted as local sources; the Workshop stays a supported source. GMod's
  `gmad.exe` refuses the package format ("Not allowed by whitelist" for `native/manifest.json` and a
  DLL); nothing was published.
- `status.json` lists each deployed package with its source and, for a Workshop item, the update time
  installed at start-up; the Lua companion compares it with `steamworks.FileInfo` (at start and every
  ten minutes) and asks for a restart once when Steam has a newer version. Tested under LuaJIT
  (`tools/tests/test_companion.py`).

### Added (M5: RTX fixes)

- RTX-session extras ([ADR 0010](docs/decisions/0010-rtx-session-extras.md)), applied only when a
  runtime activates: **patch sets** (byte patches written when an engine DLL is mapped, before its code
  runs, only where the pattern occurs exactly once; `-insecure` sessions by default), **module
  overrides** (a game load of `bin\win64\stdshader_dx6.dll` loads the package's copy, through import
  hooks installed at map time) and **session console variables** (a generated
  `cfg/nativeloader_session.cfg` run with `+exec`; the user's archived values recorded first and put
  back once at the next start without RTX). `nl::patch`, `nl::session`, the bootstrap's DLL-load
  watcher (`loader/proxy/modules.cpp`), `session.json`, and the manifest and journal fields.
- Add-ons of RTX-only packages are hidden from sessions without RTX
  ([ADR 0013](docs/decisions/0013-rtx-only-addons-hidden-without-rtx.md)): manifest flag
  `requires_remix` (kept in the journal); when no runtime is active, import hooks on
  `filesystem_stdio.dll`'s `FindFirstFile*`/`FindNextFile*` leave those packages' folders out of
  GMod's searches of `garrysmod\addons`, in memory, reported as `session.hidden_addons`. Found by
  the PoC: with RTX off the fixes' Lua still ran. Tested in `nl_session_integration` with a fake
  `filesystem_stdio.dll`.
- Package areas `garrysmod/addons/<addon>/` (kind `lua-addon`, [ADR 0011](docs/decisions/0011-lua-addon-folders.md):
  GMod x64 mounts add-on folders but not a loose `.gma`) and `garrysmod/data/<folder>/` (create-only
  seed data). `remix.launch_args` accepts `-insecure`; `package_runtime.py --insecure` adds it.
- Loader version 0.2.0. Tests: `test_m5.cpp` (129 core cases) and the synthetic
  `nl_session_integration` (a fake engine DLL patched before its DllMain, the override, the session
  cfg and its restore).
- `tools/poc_session.py` talks to the game through `WM_COPYDATA` console text to Source's `Valve001`
  window: a normal `quit` in single-player, a pinned camera and a hidden HUD through client Lua hooks,
  save loading (`--mount-workshop` mounts the save's Workshop map from Lua in a `-noworkshop`
  session); console text waits out a busy window, and Lua sent after a map change is checked and sent
  again; `--reference` (and `--allow-steam-managed`) leaves the install's `console.log` in place.
- `tools/poc_parity.py`: copies the reference install's user content (user.conf, saved Lua settings,
  mounts, Remix mods, a save and its Workshop map; on request its add-on folders, including the ones
  linked to working copies, and named native files such as the MMD Hot Loader's) into the PoC for a
  like-for-like comparison, in layers, and restores the PoC exactly afterwards.

- `tools/package_fixes.py`: builds the RTX fixes package (folder and/or `.gma`) from the fixes repo,
  read only: every add-on folder as kind `lua-addon` (submodule `.git` files, `*.bak` and other junk
  left out; `--exclude-addon`), the Remix mods, the built `gmcl_` modules, `stdshader_dx6.dll` as a
  `module-override`, the seven `patches64` patch sets and the RTX section of `autoexec.cfg` as
  `session_cvars` (every skipped line reported); marks the package `requires_remix`, and deploys the
  ToPBR converter's mod `~gmod_topbr`, which the fixes rewrite at run time, create-only (a reinstall
  was refused otherwise). The Steam files the fixes overwrite and the root
  `rtx.conf`/`dxvk.conf` (runtime-package layers) stay out. Reproducible; tests in
  `tools/tests/test_package_fixes.py`.
- `tools/compare_frames.py`: the user's block-difference measure for two screenshots (mean absolute
  difference of 32x32 block means) with masks and a threshold exit code, plus mean RGB and Rec. 709
  luminance percentiles per image; needs Pillow. Tests in `tools/tests/test_compare_frames.py`.
- Lua companion `companion/nativeloader`, shipped in the fixes package as the add-on
  `garrysmod/addons/nativeloader`: prints the loader's `status.json` and `session.json` to the console
  at client start and on `nativeloader_status`, and marks a report older than the session as stale.

### Added (M4: activation)

- `tools/poc_session.py`: drives PoC sessions without anyone at the keyboard (install, config, launch,
  wait for the map, `PrintWindow` screenshots, module list, a normal quit through a local remote
  console, logs, uninstall and depot verification). Used for M4's remaining real checks and M5.
- Review fixes (Claude): a successful activation is committed before the report is written, so a
  status or log write failure no longer unloads an initialised runtime; a deployment that fails and is
  undone in process activates the committed generation (`startup::after_deployment`, ADR 0009);
  `package_runtime.py` no longer adds `+mat_disable_d3d9ex 1`, which the game archives into
  `config.cfg` and so would carry into RTX-off sessions (`-nod3d9ex` remains).

- Bootstrap startup now deploys and activates the committed generation, validates runtime/layer
  files, applies reversible environment/arguments/Vulkan/DLL-search changes, and preloads the runtime
  by absolute path. Atomic status schema 1 and matching log fields report active and vanilla outcomes;
  uninstall removes generated status. CTest checks KERNEL32-only imports and a packaged fake runtime
  with static/delay dependencies, rollback and startup policy scenarios.
- `tools/poc_activation_check.ps1`: individual approved PoC launches, package A/B preparation,
  module/log/status evidence, vanilla/dxlevel comparisons, visual confirmations and cleanup. The
  user-approved `-Multirun` mode permits the other install to remain running, never another PoC.
- Loader version `0.1.0` identifies M4 activation support and satisfies the runtime packager's
  `requires_loader >=0.1.0` contract (root project version bump approved by the user).
- Startup deployment policy ([ADR 0009](docs/decisions/0009-startup-deployment-last-good.md)) keeps
  the last good generation when an allowlisted source fails, including during staging, distinguishes
  explicit addon disable, and excludes only the current process from the running-game check.
  Explicit CLI apply retains its M3 behavior. Steam registry lookup loads its system library on demand.
- Corrections before integration: command-line swaps validate and update the complete cached
  string descriptors, roll back partial failures and expose explicit/scoped restoration. A separate
  process tests the real kernelbase/PEB round trip. Package config layers now precede existing user
  lists, retaining the user's final editable layer; ordinary environment values remain untouched.
- `nl_core`: `nl::activate::plan` ([ADR 0008](docs/decisions/0008-activation-at-startup.md)), a pure
  function turning the deployed generation, config, environment and command line into the start-up
  steps: the `d3d9.dll` to preload and the folder to add to the DLL search, the config-file layer
  lists (package layers below the user's root `rtx.conf`, relative to the game root), the package
  environment (the user's own values winning) and the launch arguments to add (those the user did
  not pass).
- `nl_core`: `nl::cmdline` — command-line tokenising, and `append_arguments`, which adds the
  runtime's launch arguments in memory by pointing kernelbase's `GetCommandLineW`/`GetCommandLineA`
  caches and the PEB at longer strings, after checking each getter is the expected
  `mov rax,[rip+disp]; ret` shape and points at this process's command line.
- `nlctl activation <game root>`: read-only, prints what start-up would load, set and add.
- Tests: 12 new `nl_tests` cases (106 in all) for `activate::plan` and `nl::cmdline`, the latter
  including the command-line swap against this process's real kernelbase.
- `tools/package_runtime.py`: builds an RTX Remix runtime package (a package folder and/or a `.gma`)
  from the fork's runtime build folder (`_output`), hashing every file as it is copied. Excludes
  `.exp/.lib/.ilk/.bak` and (unless `--with-pdbs`) `.pdb`; `--d3d9-from` overrides `d3d9.dll` from
  another build folder; `--rtx-conf` / `--dxvk-conf` add config layers; `--env`, `--id`, `--version`
  and more set the manifest. The default version derives from `d3d9.dll`, so the output is
  reproducible. Tests in `tools/tests/test_package_runtime.py`.

### Added (M3: deployer)

- `nl_core`: the transactional deployer `nl::deploy` (`apply`, `rollback`, `uninstall`, `recover`,
  `status`; [ADR 0007](docs/decisions/0007-transactional-deployment.md)):
  - each run is one journaled transaction;
  - staging checks every file's size, CRC-32 and SHA-256 before anything in place changes;
  - the intent is written first, renames stay on one volume, and recovery rolls an unfinished
    transaction back;
  - two generations are kept, and rollback holds the previous one;
  - one deployer at a time, refused while the game runs;
  - runs with nothing to do write nothing.
- `nl_core`: SHA-256 through Windows CNG (`bcrypt.dll` loaded from System32 on first use; the
  bootstrap still imports only KERNEL32). Also:
  - `nl::fs`: every change goes through one countable layer, with write-through renames, retries
    while a scanner holds a file, long paths and refused links;
  - the journal `native-loader\state.json` schema 1;
  - one-pass, bounded-memory extraction (`gma::extract`, `Contents::extract`).
- `nlctl apply | status | rollback | uninstall`, with `--dry-run` and `status --verify`.
- `tools/uninstall-loader.ps1`: `nlctl uninstall`, then `install-loader.ps1 -Uninstall`; keeps
  `config.json` unless `-RemoveConfig`.
- `tools/poc_deploy_check.ps1`: the M3 acceptance run on the PoC without starting the game. It
  passed on 2026-10-27: 3,113 entries identical afterwards, 2,877 depot files OK.
- Tests:
  - 32 new `nl_tests` cases (94 in all);
  - fault injection at every file-system change of a first deployment, an upgrade, a rollback and
    an uninstall: interrupted and failed in process, and killed for real (`nl_fault_host`,
    `deploy_faults.py`; 174 kill points);
  - `nlctl_e2e_deploy`;
  - `nlctl_uninstall_loader`: `uninstall-loader.ps1` in synthetic game folders.
- Docs: ADR 0007; the `state.json` schema in `ON_DISK_LAYOUT.md`; the deployment section of
  `ARCHITECTURE.md`; M3 checks in `TESTING.md`; measurements in `RESEARCH.md` section 9.

### Fixed (M3, after an independent review, before the merge)

Each fix comes with a test; ADR 0007 records the resulting rules.

- Recovery could move a whole new payload folder back into staging, which is then deleted, taking a
  file someone had put into that folder with it. Payload files are now moved one by one, each with
  its hash.
- A file the loader had adopted, then put back itself after the user deleted it, stayed "adopted"
  across a rollback. A later clean-up could then delete a file the journal still listed. It now
  belongs to the loader.
- Paths the deployer builds can be longer than the 1,024 bytes a package path may have, which made
  `state.json` unreadable. The journal now accepts up to 4,096 bytes.
- A retired file that could not be deleted (read-only, open elsewhere) made every command fail. It
  now stays listed with a note, and uninstall keeps its journal until it is gone.
- The loader folds case only for ASCII, but NTFS ignores case for every letter, so a renamed
  non-ASCII path broke ownership. Deployed package paths must now be ASCII.
- An undo skipped because a file had changed left its backup copy behind, untracked for good. Such
  copies are now retired, and folders that cannot be removed stay listed.
- A run that changed nothing did not end a rollback's hold, and a package that was broken at check
  time could lift it. The hold is now compared with the plan before re-planning, and ends, recorded
  in the journal, once the plan differs.
- Putting back a deployed file that had gone missing left the previous generation claiming a copy
  that did not exist, so rollback always refused.
- Links were refused only for new targets. Removals, rollback moves, clean-up and undo now refuse
  them too.
- Test-found: the running-game check took a `gmod.exe` that exited during the scan for a running
  one. It now ignores processes that are gone.

### Changed (M3)

- `nl::package::Package` gains `manifest_sha256` (the package version's identity), and `Contents`
  gains `extract()`.
- Payload folders are `native-loader\packages\<id>\<version>_<generation>\`, refining ADR 0004's
  `<id>\<version>\`. The plan had a manifest-hash suffix; the generation number lets a damaged
  folder be replaced without a name clash.
- CTest runs six tests at a time (`CMakePresets.json`). `nl_tests` accepts `--skip=<text>`, and the
  three exhaustive fault cases are CTests of their own.

### Changed (M1 and M2 merged into `main`)

- `main` now holds the inert bootstrap (M1, Codex, reviewed) and the core library and CLI (M2),
  merged without conflicts; Debug and Release CTest pass 6/6 on the result. AGENTS.md, the roadmap,
  the component map, TESTING.md and the handover index describe the merged state; M3 (deployer) is next.

### Added (M1: inert bootstrap)

- Synthetic executable fixtures stay inside the build directory, respecting the user's chosen
  build location instead of copying binaries to the system temporary directory.
- Test discovery checks paths relative to the repository, so a worktree under an ancestor `out`
  directory still runs all Python suites.
- Chromium helpers using `gmod.exe --type=...` remain pure pass-through; only the main game writes
  the startup log. Smoke tests verify that log's PID, preventing helper logs from masking timing
  evidence or bypassing the command-line off switch.
- `loader/proxy`: x64 `winmm.dll` with generated MASM forwarding for all 181 system ordinals
  (180 names and one ordinal-only export), version identity, host gating, all three off switches,
  PE entry-point hook, guarded UTF-8 startup logging and five-log rotation.
- CTest export/forwarding tests, synthetic-host startup/off-switch/failure/rotation tests, and
  installer ownership/hash/Steam-managed protection tests.
- `tools/install-loader.ps1`: PoC-default DLL/PDB installation, SHA-256 receipt, foreign/user-edit
  refusal, opt-in Steam-managed protection and state-preserving uninstall.
- `tools/smoke_test.ps1`: five PoC map loads, strict console comparison, two inert console tools,
  evidence capture and restoration of prior loader state.

### Added (handover)

- `docs/handover/`: the M1 brief for Codex (scope, boundaries, definition of done, report format),
  the Codex set-up notes and paste-ready prompt, and the conventions for briefs and reports.
- AGENTS.md rule 8: parallel milestones run on their own branch and worktree and keep to their paths.

### Changed (repo rules)

- AGENTS.md rule 9 (user instruction): temporary and build files stay inside the repo under the
  git-ignored `out\` (builds, worktrees, test scratch, evidence). `tools/test.ps1` and
  `tools/build.ps1` point `TEMP`/`TMP` at `out\tmp` while they run.

### Added (M2 part 2: config, discovery, planner)

- `nl_core`: `config.json` schema 1 (the allowlist; strict, unknown keys and numeric Workshop ids
  rejected), a KeyValues reader, discovery of allowlisted sources without the Steam API
  (`libraryfolders.vdf`, `appworkshop_4000.acf`, `addonnomount.txt`, `*_legacy.bin`), and the
  planner (ADR 0006: dev folder > local > Workshop, one runtime, no overlapping root files).
- `nlctl plan <game root>`: what the loader would activate and why, read-only.
- CTest `nlctl_e2e_plan`: the whole chain on gmapack-built packages in a fake Steam library.
- `docs/ON_DISK_LAYOUT.md` specifies the implemented `config.json`.

### Added (M2 part 2: manifests and packages)

- `nl_core`: manifest schema 1 (`nl::manifest::parse`, strict, unknown keys rejected; SemVer; launch
  argument and environment allowlists; root areas and policies) and `check_contents`, which refuses
  unlisted native files. `docs/PACKAGE_FORMAT.md` now specifies what the code enforces.
- `nl_core`: packages from a `.gma` or a development folder (links and reparse points refused);
  `gma::read_entry` reads one file, seeking in plain archives and CRC-checking it.
- `nlctl manifest <file.gma|folder>`.

### Added (M2 part 2: LZMA, JSON, path rules)

- `third_party/lzma`: the LZMA SDK decoder (public domain, 7-Zip tag 26.05, unchanged, hashes in
  its README), built as `nl_lzma`.
- `nl_core`: streaming `lzma::Source` for LZMA-wrapped archives (Workshop `*_legacy.bin`),
  including GMod's 8-byte footer (size, then `0xBEEFCACE`); `open_archive` now reads them.
- `nl_core`: strict JSON parser for manifests and `config.json`; shared UTF-8 validation; path rules
  for anything a package names and the root areas packages may write to.
- `nlctl` reports container, stream size, completeness, CRC trailer and LZMA footer.

### Changed (M2 part 2)

- The 4-byte archive CRC trailer is optional: 19 legacy Workshop items have none and GMod mounts
  them. Only streams cut inside the contents or the trailer are truncated.
- Real data: all 753 installed Workshop archives parse; all 81 legacy items verify (4.4 GB, every
  CRC and footer). `tools/gmapack/gmapack.py` rejects GMod's LZMA footer, so it cannot read them.

### Added (M2 part 1: GMA reader and nlctl)

- `nl_core`: GMA reader for GMAD v1-v3 (header and index with gmapack-compatible limits and
  rejections, single-pass `verify` of every CRC and trailing data, container detection,
  share-all file reading), CRC-32, and JSON string quoting that replaces invalid UTF-8.
- `loader/cli`: `nlctl inspect | verify | scan` (read-only), with a CTest that checks it against
  `tools/gmapack/gmapack.py` on synthetic archives, including damaged ones.
- Test harness: `CHECK_THROWS_AS` and `scratch_dir()` (scratch beside the test executable).
- First real-data run: all 672 installed Workshop `.gma` indexes (98,656 entries) parse without
  errors; the 81 older `*_legacy.bin` items are LZMA-wrapped and wait for the decoder.

### Added (M0: repo scaffold)

- Repo initialised on top of `origin/main` (SheepyLord/-Gmod-Workshop-RTX-Remix).
- Agent-facing docs: `AGENTS.md` (rules, commands, documentation duties), `CLAUDE.md` importing it,
  `docs/` with architecture, components, package format draft, on-disk layout, testing, roadmap,
  environment, research notes and decision records 0001-0005.
- C++ build skeleton: CMake presets `win64-debug` / `win64-release` (MSVC x64, Ninja, static CRT,
  `/W4 /WX`), `nl_core` library and `nl_tests` with an in-repo test harness.
- `tools/build.ps1` (configure, build, CTest) and `tools/lib/VsDevEnv.psm1` (MSVC environment,
  works even when `vswhere` cannot see Build Tools).
- `tools/test.ps1` runs every check; `tools/check_repo.py` enforces the documentation conventions
  (a `.md` beside every script, module READMEs, working links, this changelog, the component map).
- `tools/steam/`: depot manifest parser, `verify_install.py` (is an install vanilla?) and
  `make_vanilla_copy.py` (byte-exact vanilla copy from an existing install, no download), with tests.
  `GarrysMod_PoC` was built with the prototype of this tool on 2026-10-27.
- `tools/diag/pe_imports.py`: lists PE imports/exports (hook-point research).
- `tools/gmapack/`: the GMA File Packer, vendored unchanged except for added script docs.

### Decided

- Bootstrap is a `winmm.dll` proxy that runs its set-up at the EXE entry point (ADR 0001).
- Payloads are source-agnostic; Workshop route decided after a private upload test (ADR 0002).
- Only allowlisted packages may deploy native code until signatures exist (ADR 0003).
- The Remix runtime is preloaded from a versioned folder instead of being copied into `bin\win64` (ADR 0004).
- Repo conventions: script docs, changelog, decision records, MIT licence (ADR 0005).
