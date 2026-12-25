# 0595. Read Workshop enhancement data from the subscribed archive

Accepted for the 1.1.1 candidate, 25 December 2026.
[Issue 53](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/53)
concerns the extra game-side copy of separately subscribed enhancements. The main RTX
package must still install its runtime, native modules and ordinary game files.

## Decision

A combined `gmod-rtx-remix` runtime can declare `RTX_NL_GMA_MOUNTS=1` in its manifest's
`remix.env`. [The packager](../../tools/package_runtime.py.md) checks for a local, executable
`NativeLoaderMountEnhancementsV1` export. The loader checks the selected runtime and manifest
itself. An environment variable inherited by the game cannot grant the capability. Old loaders
and unmarked runtimes keep the loose layout, in either update order.

After ordinary selection, collision and ownership checks, use direct reads only for active,
content-only Workshop packages with affirmative subscription evidence. Require plain GMAD,
an indexed nonempty member and a `replace-owned` destination. Keep explicitly allowlisted
packages, local archives, development folders and compressed archives on the normal path.
Never mount a binary module, the primary package, a script or a user-owned file.

| Reader | Members served in place | How the consumer finds them |
|---|---|---|
| Remix | Supported 2D DDS textures and numbered `textures-*.usdz` files at a mod's top level | The normal loose USD stage, with mod-relative lookup and a checked archive extent |
| Model Hotloader | Packed `data_static/mmdhl/files/<digest>.dat` members of a deployed add-on | The normal add-on manifest, then the content digest and packed length |
| Material Editor | Direct DDS members | The existing game-relative texture key, with size and SHA-256 for a preview or an explicit copy |

Everything else, including discovery metadata, stays available at its normal physical path.
Complex DDS surfaces such as arrays, cubemaps and volumes keep the existing file reader.
An imported character's decoded working files and authored material edits have their own lifetime.

## Lifetime and validation

- Reopen and index each authorized source at startup. Keep the same read handle, closed to
  in-place writes but shareable for rename and delete. All reads stay within the checked member.
  A replacement at the Workshop pathname can be picked up on a later launch.
- On first use, check file sizes, member CRCs and manifest SHA-256 values without writing a
  payload copy. Reuse a verification result only for the same archive identity, times, size,
  manifest and selected ranges. Unknown identity requires a full check. A receipt never supplies
  an offset, a path or subscription evidence. Keep a checksum over the receipt and its
  manifest key for cleanup. When neither generation needs them, retire only known,
  unchanged records. An edited metadata file is left in place.
- The runtime receives a Win64 array of paths, borrowed handles, 64-bit offsets, lengths and
  modification times. It owns read-only file sections for those ranges. Stored ZIP members use
  bounds relative to the enclosing USDZ. Texture streaming uses the mapped source instead of
  reopening the game-relative filename with RTX IO. Loose file overrides retain precedence.
- Only a committed session publishes packet and editor readers. Each call can read at most
  48 KiB. The Hotloader still verifies each decoded asset. The editor retains its path, format
  and output checks. A refused runtime handoff rolls back activation. The startup report
  distinguishes selected bytes from an active session.
- A held or deferred generation has to match the original Workshop item, package ID and
  manifest hash under this start's subscription policy. A later allowlist change cannot grant
  archive access. No path from the journal or a cache is reopened as a source.

## Conversion and rollback

The schema-1 journal continues to list physical files. Check each duplicate's digest while
holding its handle closed to writers. Move it through the ordinary transaction and keep
it recoverable until commit. Cleanup may reuse that check only while the original handle is
still held and a newly opened name has the same volume and full file ID. On recovery, hash the
file again. Preserve existing originals, adopted files, user edits and any different version
still required by the preceding generation.

Keep a digest-checked manifest in `native-loader/enhancements` for comparable Workshop
packages, including physically deployed ones. If the old archive is unavailable, this record
can prove that the target has every required loose file. A missing record cannot prove it.
An interrupted metadata write cannot take over somebody else's temporary file.

Before rollback, recheck the subscription and original manifest whenever missing files depend
on the archive. A legacy runtime needs space to restore those loose files. Without the matching
archive, valid data or sufficient disk space, keep the current installation. Rolling forward can
retire the temporarily restored copies again. There is no new journal field for an old reader to
reject.

## Alternatives

A hard link cannot name one member of a multi-file GMA. Linking or deleting a Steam file would
also couple the game to Steam's updates. The versioned readers avoid a filesystem driver,
process-wide file interception and changes to Steam's files. Small loose discovery files retain
compatibility with the existing mod scanner and add-on code.
