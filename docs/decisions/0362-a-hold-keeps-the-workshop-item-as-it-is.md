# 0362. A hold keeps the Workshop item as it is

- Status: Accepted 2026-12-06, the user's instruction for the server-view merge: "commit / merge codex/rtx-server-si
  to main, push to Github. But for this, don't upload to workshop, deploy into my field game for me to test first."
- Amends the publish rule of [ADR 0019](0019-agents-push-main-and-update-workshop.md) and
  [ADR 0108](0108-releases-built-on-github-by-hand-development-built-here.md): a hold stops the hooks' uploads.

## Context

Every commit, merge and push of `main` runs `tools/publish_workshop.py` in the background, which builds the RTX
package from what `main` holds and uploads it when its content changed. Several checkouts and sessions commit to
`main` every day. A change that reaches `main` before the user has tried it in their own game would therefore go
up with the next commit of anyone, whatever the session that merged it intended. The script had no way to wait.

## Decision

1. `python tools/publish_workshop.py --hold "<reason>"` writes `hold.json` (the reason and the time) in
   `out/workshop` of the main checkout, the state folder every worktree of this clone shares.
2. While that file exists, every run of the script stops before it builds or uploads and returns `held` with the
   reason: development builds from the hooks or by hand, `--force` runs and `--from-ci` releases alike. A hold
   file that cannot be read still holds. A `--dry-run` still builds and compares, and uploads nothing as always.
3. `--unhold` deletes the file. The next commit, merge or push of `main` then publishes as before, or a person
   runs the script once.
4. An agent sets a hold only when the user asks for a change to stay off the Workshop, and releases a hold only on
   the user's word. AGENTS.md rule 5 says so.

## Consequences

- Merging and pushing a change before the user's test no longer publishes it, from this checkout or another.
- While held, nothing else goes up either: a fix merged meanwhile waits for the same release of the hold.
- The hold lives on this machine only (`out/` is not tracked). Uploads happen only from this machine, where Steam
  is signed in, so that is where it has to be.

## Alternatives

- **Push with hooks skipped (`--no-verify`):** the push itself would not publish, but the next commit of any other
  checkout would; and the pre-push hook also uploads Git LFS objects.
- **Keep the change off `main` until the test:** what the user asked against; they wanted it merged and pushed.
- **A tracked hold file in the repository:** a commit that adds or removes it would itself be a publishing event,
  and every branch would carry it.
