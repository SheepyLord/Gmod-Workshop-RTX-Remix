# Material pipeline model texture lookup

The RTX fixes read material names from a model's `.mdl` texture table during
the map scan. The reader bounds the header tables and C strings by the file's
actual size, then skips entries whose offsets cannot be read. A server map
with an incomplete static-prop model no longer makes the client Lua fixer
raise an arithmetic error; valid material names keep their previous lookup.

This script remains in the separately licensed RTX fixes payload.
