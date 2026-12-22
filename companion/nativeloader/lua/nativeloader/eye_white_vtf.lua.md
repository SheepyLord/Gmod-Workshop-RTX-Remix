# eye_white_vtf.lua

Pure Lua validator and texture-identity encoder. `proxy(bytes)` accepts the hotloader's one-frame,
one-depth, non-cubemap RGBA8888 VTF 7.2 layout (80-byte header, no thumbnail), up to 128 MiB. It validates
dimensions, mip byte counts and truncation before returning a copy with **one RGB low bit** toggled
in the top mip, preferring a transparent pixel among its first 1,024 pixels. Header, alpha, remaining
pixels and all lower mips remain identical. Unsupported formats fail closed, returning nil and a
reason. Exports `maxBytes` for preflight size checks.

The same in pieces, for a caller that never holds the whole file: `layout(header, size)` validates the first `header`
bytes and says how many bytes lie in front of the top mip, `tag(top)` takes the first `span` bytes of that mip and says
where the changed byte lies in it and what it becomes, and `put(piece, from, at, byte)` returns a piece of the file with
that byte in it.

This creates a distinct Remix image identity for an eye-only material; it does not generate an
emissive mask. Inputs/outputs are byte strings, without file or rendering side effects. No exit codes.
