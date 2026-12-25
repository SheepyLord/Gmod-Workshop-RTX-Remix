# 0582. Faces that answer a blow, and finer holes

- **Status** Accepted 2026-12-24: the user's "hitting them could still make expression change" and "Set the default
  bullet hole resolution to 1024, allow down to 512 and up to 2048".
- **Scope** The Model Hotloader's natives (`life.cpp`, `damage.cpp`). Package only. Extends
  [0566](0566-a-breath-one-can-see-and-a-body-that-is-no-doll.md); the thumbs that were repaired in the same build are
  [0585](0585-which-way-a-finger-bends-is-said-once.md)'s.

## Context

- A hit on the dead changed the face by a tenth of an iris and crept there; from two metres nobody saw it, and eyes
  that were shut never answered.
- Masks for holes were 1,024 texels wide at most.

## Decision

1. **Nine springs a character**: the jaw, a lid, a cheek and a brow on each side, the eyes' two angles. A blow, a fall
   or a foot gives them speed, never a place, by where it lands (the head 1, the chest 0.8, a thigh 0.36, a hand
   0.15), how hard and from which side, and shifts their rests a little: no two answers and no two rests are alike. It
   is over in 0.3 to 1.5 s and stays within the model's own expressions: no brow of pain, no smile.
2. **The air a blow presses out opens the mouth and lowers the chest** for as long as one hears it
   ([0577](0577-what-strikes-the-dead-shows.md)).
3. **A body can be out** (`LifeBody(i, 'out', ...)`): alive, with lids half shut over eyes that follow nothing.
4. **Masks may be 2,048 wide** (runtime patch 0197). Where there is no room, or a renderer does not know the size, a
   part gets the next smaller one instead of no hole.

## Consequences

- A blow changes 22,000 to 31,000 pixels of a face from 60 cm, where it had changed 4,500 to 5,100, and 9,900 to
  20,000 from two metres instead of 380 to 450 (offline, four blows, the size of a 3840x2160 picture, the chest in it
  from two metres).
- A torn part takes 1.3, 5.3 or 21 MB of video memory at 512, 1,024 or 2,048 texels a side, and its first hole some
  2.5, 5 or 8 ms (offline, without the renderer's part). At most 160 MB of the natives' memory a character.

## Alternatives considered

- **Larger numbers for the old creeping shift**: it reads as a face that wakes. **A set of recorded grimaces**: they
  feel something.
