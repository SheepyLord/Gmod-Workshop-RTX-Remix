# Stock Lua digest lookup

Looks up exact, sorted relative paths in `stock_lua_data.h`, then hashes the
server-delivered source before allowing the stock-file exception. It never
reads the local game during a join. The native module's exact `lua_shared.dll`
hash must be known, while the server may send either pinned stock Lua version
for the same path. Unknown binary builds have no stock exception.
The generator validates the field column against the cached depot manifest.
