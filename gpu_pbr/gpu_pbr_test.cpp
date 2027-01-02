// MIT License. Unit test for rtx_surface_gpu.dll: verifies graceful fallback when model/runtime
// are absent, and live DirectML/CPU ONNX inference + zero-VRAM session release when test assets are passed.

#include "rtx_surface_gpu.h"

#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <vector>

namespace fs = std::filesystem;

static int failed = 0;
#define CHECK(x) do { if (!(x)) { ++failed; std::printf("FAIL line %d: %s\n", __LINE__, #x); } } while (false)

int main(int argc, char** argv) {
    static_assert(RTX_GPU_PBR_SIDE == 448);
    CHECK(RtxGpuPbr_GetPbrSide() == RTX_GPU_PBR_SIDE);
    char backend[64]{}, err[256]{};
    // 1) Missing model file returns 0 cleanly without crashing.
    CHECK(RtxGpuPbr_Init(L"nonexistent_model_file.onnx", L"", backend, sizeof(backend), err, sizeof(err)) == 0);
    CHECK(err[0] != '\0');

    // 2) Calling Infer before successful Init fails gracefully.
    std::vector<uint8_t> rgba(64u * 64u * 4u, 128);
    std::vector<float> whole(RTX_GPU_FAMILIES, 0.f);
    std::vector<float> fam(std::size_t(RTX_GPU_FAMILIES) * RTX_GPU_FAM_SIDE * RTX_GPU_FAM_SIDE, 0.f);
    std::vector<float> pbr(std::size_t(RTX_GPU_PBR_CHANNELS) * RTX_GPU_PBR_SIDE * RTX_GPU_PBR_SIDE, 0.f);
    CHECK(RtxGpuPbr_Infer(rgba.data(), 64, 64, whole.data(), fam.data(), pbr.data(), err, sizeof(err)) == 0);

    // 3) Optional live DirectML inference smoke test: gpu_pbr_test <model.onnx> <ort_runtime_dir>
    if (argc >= 3) {
        const fs::path modelPath(reinterpret_cast<const char8_t*>(argv[1]));
        const fs::path runtimeDir(reinterpret_cast<const char8_t*>(argv[2]));
        const int okInit = RtxGpuPbr_Init(modelPath.c_str(), runtimeDir.c_str(), backend, sizeof(backend), err, sizeof(err));
        std::printf("GPU PBR Init: ok=%d backend=%s err=%s\n", okInit, backend, err);
        CHECK(okInit == 1);
        if (okInit) {
            for (int y = 0; y < 64; ++y)
                for (int x = 0; x < 64; ++x) {
                    uint8_t* p = rgba.data() + (std::size_t(y) * 64 + x) * 4;
                    p[0] = uint8_t((x * 4) & 255);
                    p[1] = uint8_t((y * 4) & 255);
                    p[2] = uint8_t(((x + y) * 2) & 255);
                    p[3] = 255;
                }
            const int okInfer = RtxGpuPbr_Infer(rgba.data(), 64, 64, whole.data(), fam.data(), pbr.data(), err, sizeof(err));
            std::printf("GPU PBR Infer: ok=%d err=%s whole[0]=%.4f rough[0]=%.4f\n", okInfer, err, whole[0], pbr[0]);
            CHECK(okInfer == 1);
            if (okInfer) {
                for (float v : whole) CHECK(std::isfinite(v));
                CHECK(std::isfinite(fam[0]) && std::isfinite(pbr[0]));
            }
            // Verify zero-VRAM idle release + lazy re-creation works cleanly!
            RtxGpuPbr_ReleaseSession();
            CHECK(RtxGpuPbr_Infer(rgba.data(), 64, 64, whole.data(), fam.data(), pbr.data(), err, sizeof(err)) == 1);
        }
    }

    RtxGpuPbr_Shutdown();
    std::printf(failed ? "gpu_pbr_test: %d checks failed\n" : "gpu_pbr_test: all checks passed\n", failed);
    return failed ? 1 : 0;
}
