// The Source SDK's LZMA decoder's interface, for tests/map_reader_lua_test.cpp only: its map has no compressed lump.
#pragma once

class CLZMA {
public:
    bool IsCompressed(unsigned char*) { return false; }
    unsigned int GetActualSize(unsigned char*) { return 0; }
    unsigned int Uncompress(unsigned char*, unsigned char*) { return 0; }
};
