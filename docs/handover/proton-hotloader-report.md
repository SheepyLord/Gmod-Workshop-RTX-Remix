# Proton: the Model Hotloader reads its packed models without Windows (2026-12-21)

GitHub issues [33](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/33) and
[48](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/48). A piece of the round of 2026-12-21, in which the
user asked to "review and merge all items". It follows [proton-report.md](proton-report.md) (2026-12-10) and carries out
decision 4 of [ADR 0379](../decisions/0379-garrys-mod-under-proton.md). Branch `proton-hotloader`, from the round's
integration branch at `eff77fe0`, and merged with it again at `8d146304`.

## In short

- **The fault.** Under Proton the published package ends the game while the first map loads: `unimplemented function
  Cabinet.dll.40`. The Model Hotloader unpacks its characters with Windows' Compression API, and Wine has none.
- **The fix.** Under Wine only, the Hotloader reads packed files with its own decoder and stores new ones uncompressed.
  The code was written on 2026-12-10 and waited on the branch `proton-compat`. It is now reviewed again, corrected in two
  places, and built from today's sources, with the physical fingers in it.
- **Windows is unchanged,** and a test shows it: every compressed block still goes through Windows.
- **Not run under Proton today.** The Linux test machine did not answer: no reply to ping and no SSH within a minute, in
  three tries over an hour and a half. The same change ran there on 2026-12-10. Today's files were tested on Windows in
  conditions that copy Wine's; what that does and does not show is [below](#under-proton).
- **For players:** the [README](../../README.md#linux-proton) and the release's player guide now give the steps, the
  launch options and the limits. A [reply to issue 48](#proposed-reply-to-issue-48) is ready for the user to post.

## The review

The decoder reads files that come from Workshop packs and from other players, so it was read line by line and then
compared with Windows' own.

| Check | Amount | Result |
|---|---|---|
| Real model and texture files from the local library, compressed by Windows in the Hotloader's blocks, decoded by ours | 40.84 GiB, 42,265 blocks | all equal |
| Packed files the Hotloader had made on Windows (5 exports, and the 21 the package ships) | 109 files, 309 compressed blocks | all equal, every SHA-256 right |
| Generated data of 12 kinds, 1 byte to 1 MiB, around the 64 KiB blocks' ends too | 22,695 streams | all equal |
| Damaged streams, final decoder | 252,848 under AddressSanitizer, 709,776 without it | no memory error; where both accept, the same bytes |
| Coverage-guided fuzzing (libFuzzer) of the final decoder under AddressSanitizer | 557,372 runs (and 698,480 before the corrections) | no memory error |
| Whole files through the DLL that ships, Windows' path beside Wine's in one process | 14,106 whole, 169,776 damaged | whole: each side opens the other's; damaged: never wrong bytes |

**What it found.** No memory fault, and no file of the Hotloader's read wrongly. Two rules differed from Windows on other
input, and both now follow Windows:

1. A stream that ends early was padded with up to 8 zero bytes. Now it is refused where it ends. None of 60,069 streams
   that Windows made needed a byte past its end.
2. A chunk that Windows stored because it would not shrink was read as compressed, and failed. Now it is copied. The
   Hotloader's own files never hold such a chunk: it keeps a compressed block only when that is smaller than the data.

The points the review was asked to look at:

- **Sizes that lie:** a block's sizes, the buffer's recorded size, the chunk's length and a match's length are each checked
  against what is there, before anything is read or written.
- **A match before the output's start** is refused.
- **The 64 KiB rule:** a block of codes ends at the first symbol at or past 64 KiB, and a match may cross that end. Real
  streams do cross it, and a decoder that ends blocks at multiples of 64 KiB fails the test.
- **What a file may cost:** a block gives at most 1 MiB, as before. The slowest block that passes every check takes 40 ms
  on a background thread, an ordinary one about 6.

**What still differs, and why it stays.** On damaged input the two do not always agree. Windows accepts tables with more
codes than fit, which the format's specification calls invalid; what it decodes from them follows no rule we could find.
It also accepts bytes after the last chunk. Ours accepts a few files with a damaged header field or a missing end mark. In
every such case the file's SHA-256 decides, so nobody gets wrong data.

## Windows is unchanged

- The Hotloader asks for ntdll's `wine_get_version`. Windows has no such function, so the new path cannot start there. If
  it is missing, the code that runs is the old code.
- The test counts: each of the 72 compressed blocks the package ships goes through Windows' `Decompress`, and each block
  packed goes through `Compress`.
- The four natives import exactly the same Windows functions as the ones they replace.

## The test

`windows_packed_models` (`packages/model-hotloader/source/mmdhl/tests/xpress_tests.cpp`) now runs on Windows too:

- the shipped files, block by block, whole and damaged;
- hand-written streams for every form of a match's length, block ends, stored chunks and everything that must be refused,
  each cut at every byte;
- streams Windows makes, whole and damaged;
- a second process in which the Hotloader's runtime finds what Wine shows it: `wine_get_version` is there, and calling a
  Compression API function ends the process with Wine's own code. Both processes open what the other packed.

It fails when it should: five deliberate faults were each caught (no question about Wine, Windows' files read by our
decoder on Windows, the decoder as it was, a match before the start accepted, blocks ending at multiples of 64 KiB).

## The natives

Built with `tools/ci/build_hotloader.ps1` from the part's source in commit `df3489fc`: release 2.3.1, build
`df3489fc7171-20261222T042916Z`. Imported with their release record and hash policy; `inputs.py verify --deep` finds no
problem. `source/proton-compression.patch` applies after `physical-fingers.patch`.

**Native tests.** All 45 tests of the part's suite pass, though not in one run, because the machine was at 100 % all
evening:

- First run, 42 of 45. One failure was a mistake in the new test, now fixed. Two (`static_props`,
  `animated_carriers_and_sharing`) came from a scratch folder with paths over 260 characters, and pass with a short one.
- Second run, on the exact files that ship, 43 of 45. Two frame-time checks failed. `physics_profiles` passed when
  repeated. `secondary_async` failed ten times out of ten, five of them with the published runtime, and passes with both
  runtimes at high priority.
- `character_import_worker` passes here with the script from a neighbouring lane's scratch folder; this repository's copy
  of the source still lacks it.

`inputs.py verify --deep` is clean, and Windows Defender finds nothing in the four files. `tools/check_repo.py` was clean
before the merge at `8d146304`. Since then it names one open point of that branch, not of this change: the stored
`d3d9.dll` is older than the runtime's patches. On the merged tree the 279 Python tests of the
23 modules this change touches pass, and so do the 174 of `gmapack`, `gmod_mcp` and `steam`. The full gate was not
finished here: the machine ran several others at the time, and it belongs to the integration branch.

## In the game, on Windows

Two sessions in a test copy of the public build, path traced on `gm_construct`, each with an empty Hotloader library. The
first ran the whole RTX package built from this branch. The second ran the same package with a runtime made for this test
only: it always takes Wine's path, and calling any Compression API function ends the game as Wine does.

| | The package as it ships | Always on Wine's path |
|---|---|---|
| The two model packs in the package (21 files) | unpacked | unpacked |
| The character in them | placed and drawn, all 30 materials textured | the same, and the same picture |
| Exporting that character as a pack | 52,566,750 bytes, 66 of 69 blocks compressed | 57,293,328 bytes, no block compressed |
| That pack, opened with Windows' API | all 20 files right | all 20 files right |
| End of the session | normal quit | normal quit |

## Under Proton

Not run today, because the machine was off. What stands instead:

- On 2026-12-10, natives with this change loaded `gm_construct` under Proton 11.0 on an RTX 4090 Laptop GPU, path traced,
  and unpacked all 21 shipped files there.
- Since then the decoder became stricter in one place and learned stored chunks. The 40 GiB of real files show that the
  stricter rule refuses nothing Windows makes.
- The rest of the package has changed too since that day. Nobody has loaded a map with today's package under Proton.

**To do when the machine answers:** start it with the package that ships, load `gm_construct`, spawn the shipped character
and subscribe to one character pack. Ten minutes.

## Found on the way

- **GitHub's package workflow was broken since 2026-12-02.** `tools/inputs.py` imports a helper from its own folder, and
  the workflow starts it with `python -I`, which leaves that folder out: its check of `packages/` and the Hotloader's
  build there would both have stopped. Nobody noticed, because the workflow last ran on 2026-11-10. Fixed in a commit of
  its own, with a test.
- **FSR 3 frame generation under Proton stays.** The first version of runtime patch 0149 turned it off there. The test of
  2026-12-10 had measured it working (35.7 frames drawn, 70 shown), and the patch as merged leaves it on. So the player
  documents still recommend it for more frames.

## For the merge

- **Already merged** into the integration branch at `3ee9446c` (as `d8245df6`). What came after it on this branch is only
  text: this report's last lines, and the README's sentence that the newest package has not run on Linux yet.
- **Native rebuild:** any other branch that changes the Model Hotloader's natives (issue 41's damage code, the cloth
  code) needs the four natives built once more from the merged source, and `files.json`, the release record and the hash
  policy taken from that build, never merged by hand.
- **The date in the player documents:** both say that a package older than 2026-12-22 closes the game under Proton. That
  is right if the package goes out on that day (versions carry UTC time). Change it if it goes out later.
- **Workshop page:** it still says that the package only works on Windows. Only the user edits it.

## Proposed reply to issue 48

For the user to post, after the package with this fix is on the Workshop:

> Hi, thank you for the log. It shows why RTX does not start: your launch options only name `winmm`. The game starts our
> loader through `wsock32.dll`, but Proton used its own `wsock32.dll`, so the loader never ran. That is also why there are
> no logs.
>
> Please set the launch options to exactly this:
>
> ```
> WINEDLLOVERRIDES="winmm,wsock32=n,b" DXVK_LOG_LEVEL=info %command%
> ```
>
> Please also check these four things:
>
> 1. `winmm.dll` and `wsock32.dll` (loader 1.1.0) are in `bin\win64` only. Delete the copies in the main game folder.
> 2. Garry's Mod uses Proton 11.0 or newer.
> 3. `RADV_DEBUG=nortc` is gone from the launch options. Mesa has no such setting.
> 4. You are subscribed to the [RTX package](https://steamcommunity.com/sharedfiles/filedetails/?id=3829070317), so that
>    Steam downloads it. Please undo your change in the `.acf` file first.
>
> There was also a bug on our side: under Proton, the game closed while the first map loaded. The new version of the RTX
> package fixes that. Steam downloads it by itself.
>
> We have only tested Proton with an NVIDIA card, so I don't know yet if RTX works on your AMD card. If it doesn't, please
> send us `native-loader\logs\loader.log` and `rtx-remix\logs\remix-dxvk.log`. That would help us a lot.
