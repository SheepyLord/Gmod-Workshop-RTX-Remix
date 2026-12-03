# Release notes

This folder holds one file per loader release, named after its tag (`v1.0.4.md` for the tag `v1.0.4`): the body of
the GitHub release that `.github/workflows/build.yml` publishes when the tag is pushed. A tag needs its file. The
build job checks that the tag has the shape `vMAJOR.MINOR.PATCH`, with an optional prerelease part, and that its file
exists, is not empty and does not say DRAFT, before anything is built or published. The release takes its title
("Remix loader <tag>") from the tag and its body from the file, followed by the run's own link. The files are written
for players and shown on GitHub's release page, where relative links do not work, so they use absolute links only.

## Before players are sent to a release: Windows Defender ([ADR 0324](../decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md))

Loader 1.0.4's `wsock32.dll` passed every test and was released; minutes later Windows Defender's cloud reported it as a
trojan and removed it from players' games. Since then a release passes a local antivirus check (the user, 2026-12-03:
"In the future, we should make the loader pass local AV test"), with the user's agreement to test files against
Defender on this computer (it may upload them to Microsoft, and a detection raises its alert):

1. **Before the tag**: `python tools\av_check.py --copy --web-url <a release download address> --wait 300 <the
   bundle zip> <winmm.dll> <wsock32.dll>` on the candidate from `tools\workflow.ps1` (or a `-ReleaseTrust` rehearsal).
   A detection stops the release.
2. **The tag's release** is published by the workflow without being marked latest: players' "latest" links and the
   loader's own **Check for a loader update** still lead to the release before it.
3. **The published files**: download them with `gh release download <tag>` into a new folder under `out\`, check them
   with `av_check.py --copy --web-url <their release address> --wait 600`, and start a game with them on a test copy of
   each branch (the default branch's copy is the one `wsock32.dll` matters for); then check Defender's detections
   again.
4. Only then: `gh release edit <tag> --latest`, and the usual update of the RTX package with the release's files and
   record ([ADR 0323](../decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)).