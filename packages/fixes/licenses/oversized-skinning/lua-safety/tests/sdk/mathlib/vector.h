// What source/map_reader_lua.cpp uses of the Source SDK's vectors, for tests/map_reader_lua_test.cpp only.
#pragma once

struct Vector {
    float x = 0, y = 0, z = 0;
    Vector() = default;
    Vector(float X, float Y, float Z) : x(X), y(Y), z(Z) {}
};
struct QAngle {
    float x = 0, y = 0, z = 0;
    QAngle() = default;
    QAngle(float X, float Y, float Z) : x(X), y(Y), z(Z) {}
};
