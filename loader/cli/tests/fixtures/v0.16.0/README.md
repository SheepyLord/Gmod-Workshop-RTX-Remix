# Released deployment fixture

The Release CLI built from tag `v0.16.0`, commit `a4e7ba78`, wrote this journal after applying synthetic packages
`1.0.1` and `1.0.2`, then rolling back once. The inputs declared `runtime/d3d9.dll` and `Runtime/keep.dll`
on a case-insensitive NTFS volume. The generations use independent physical version directories.

`state.json` contains the released writer's output. Only the two machine-local archive locations were
replaced with `@ARCHIVE@`. `private-files.json` records each actual relative pathname and its small ASCII
fixture contents. The test restores these as independent files, sets their real FILETIMEs from the journal
and substitutes the scratch archive's JSON-escaped absolute path. The journal includes generation numbers,
package and file ownership, private paths, hashes, timestamps, directory ownership and a nonempty rollback hold.

The standard test verifies the released layout, compares the candidate's journal serialization with the
frozen input, and rolls the fixture back. Release QA can additionally use the actual released executable.
[CLI fixture instructions](../../shared_payload.py.md)
