# Material pipeline model texture lookup

The RTX fixes read material names from a model's `.mdl` texture table during
the map scan. The reader bounds the header tables and C strings by the file's
actual size, then skips entries whose offsets cannot be read. A server map
with an incomplete static-prop model no longer makes the client Lua fixer
raise an arithmetic error; valid material names keep their previous lookup.

The materials of an entity that appears go through the Lua fixers a tenth of a
second later, at the end of a frame: asking the game for a material waits for its
render thread, which costs 15 ms and more in the middle of a frame and nothing at its
end. A frame bears a millisecond of them and at least one material, so that a
character of a hundred does not hold it up; a prop's few are done at once.

This script remains in the separately licensed RTX fixes payload.
