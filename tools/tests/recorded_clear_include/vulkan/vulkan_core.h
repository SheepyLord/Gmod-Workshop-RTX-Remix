#pragma once

#include <cstdint>

// Vulkan value types used by the recorded-clear CPU test.
using VkImageAspectFlags = std::uint32_t;
enum VkImageAspectFlagBits {
    VK_IMAGE_ASPECT_COLOR_BIT = 0x1,
    VK_IMAGE_ASPECT_DEPTH_BIT = 0x2,
    VK_IMAGE_ASPECT_STENCIL_BIT = 0x4,
};

struct VkOffset3D {
    std::int32_t x, y, z;
};

struct VkExtent3D {
    std::uint32_t width, height, depth;
};

union VkClearColorValue {
    float float32[4];
    std::int32_t int32[4];
    std::uint32_t uint32[4];
};

struct VkClearDepthStencilValue {
    float depth;
    std::uint32_t stencil;
};

union VkClearValue {
    VkClearColorValue color;
    VkClearDepthStencilValue depthStencil;
};
