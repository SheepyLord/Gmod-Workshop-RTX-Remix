# adpcm.lua

Encodes the package's clips as MS ADPCM (wave format 2): a quarter of the size of 16-bit samples, played by the game's own mixer (no
BASS stream, exact onset, loops from the first sample). Run by [build_sounds.py](build_sounds.py.md).

```
luajit tools/sound/adpcm.lua < jobs
```

Each line of the input is `<16-bit mono wave at 44100>|<wave to write>|<loop or nothing>`. For each it prints
`OK|<wave>|<samples>|<bytes>|<signal to noise, dB>|<step over a loop's seam against its own steps>`.

- Blocks of 1024 bytes (2036 samples); the last one is as long as the clip (the engine counts a short last block right, so no silence
  is added). Up to three samples of the end may go: codes come in pairs.
- All seven predictors and four starting steps are tried for each block, then a beam of eight paths walks it. Errors are weighed by
  1 + 0.5 z^-1, which moves the hiss to where the clip hides it; the file stays an ordinary one.
- A loop gets a cue point and a sampler chunk from its first to its last sample; the engine loops ADPCM only from the start.
- Every wave is decoded again by the engine's rule and compared before it is written.

Measured on 3,100 clips: median signal to noise 28 to 30 dB; in the game the engine's own recording of a clip matched its master to
0.999. Side effects: writes the waves named in the input. A wave of another format, or one that does not come back whole, ends it
with an error (exit code 1). Needs LuaJIT alone.
