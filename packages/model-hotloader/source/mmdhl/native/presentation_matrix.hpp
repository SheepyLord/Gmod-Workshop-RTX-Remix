#pragma once
#include <LinearMath/btTransform.h>
#include <cmath>
#include <cstring>
#include <stdexcept>

namespace mmd {
struct SourceBoneMatrix { float m[3][4]; };
struct LuaBoneMatrix { float m[4][4]; };

inline void copyBoneMatrix(const SourceBoneMatrix& source, LuaBoneMatrix& lua) {
    std::memcpy(lua.m, source.m, sizeof(source.m));
    lua.m[3][0] = lua.m[3][1] = lua.m[3][2] = 0;
    lua.m[3][3] = 1;
}

// Both Source's bone-to-world matrix and GLua's VMatrix store these three rows
// in the same order. Presentation drops the column scales. Lua keeps them.
inline btTransform presentationTransform(const float m[][4]) {
    btVector3 axes[3];
    for (int c = 0; c < 3; ++c) {
        axes[c] = btVector3(m[0][c], m[1][c], m[2][c]);
        float length = axes[c].length();
        if (!std::isfinite(length) || length < 1e-6f)
            throw std::runtime_error("Invalid presentation matrix");
        axes[c] /= length;
    }
    btVector3 origin(m[0][3], m[1][3], m[2][3]);
    if (!std::isfinite(origin.x()) || !std::isfinite(origin.y()) || !std::isfinite(origin.z()))
        throw std::runtime_error("Invalid presentation position");
    btMatrix3x3 basis(axes[0].x(), axes[1].x(), axes[2].x(),
                      axes[0].y(), axes[1].y(), axes[2].y(),
                      axes[0].z(), axes[1].z(), axes[2].z());
    btQuaternion rotation;
    basis.getRotation(rotation);
    return btTransform(rotation.normalized(), origin);
}
}
