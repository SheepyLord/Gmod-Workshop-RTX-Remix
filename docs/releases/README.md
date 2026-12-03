# Release notes

This folder holds one file per loader release, named after its tag (`v1.0.4.md` for the tag `v1.0.4`): the body of
the GitHub release that `.github/workflows/build.yml` publishes when the tag is pushed. A tag needs its file. The
build job checks that the tag has the shape `vMAJOR.MINOR.PATCH`, with an optional prerelease part, and that its file
exists, is not empty and does not say DRAFT, before anything is built or published. The release takes its title
("Remix loader <tag>") from the tag and its body from the file, followed by the run's own link. The files are written
for players and shown on GitHub's release page, where relative links do not work, so they use absolute links only.
