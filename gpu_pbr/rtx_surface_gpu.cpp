// MIT License. Cross-GPU Surface PBR inference engine (ONNX Runtime + DirectML).

#define RTX_SURFACE_GPU_EXPORTS
#include "rtx_surface_gpu.h"

#include <Windows.h>
#include <onnxruntime_c_api.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <mutex>
#include <string>
#include <vector>

namespace {

namespace fs = std::filesystem;

// Minimal prefix of OrtDmlApi (from dml_provider_factory.h) so we need neither d3d12.h nor DirectML.h at build time.
struct OrtDmlApiPrefix {
    OrtStatus*(ORT_API_CALL* SessionOptionsAppendExecutionProvider_DML)(OrtSessionOptions* options, int device_id);
};

using FnOrtGetApiBase = const OrtApiBase*(ORT_API_CALL*)();
using FnAppendDmlLegacy = OrtStatus*(ORT_API_CALL*)(OrtSessionOptions* options, int device_id);

void CopyStr(char* dst, int cap, const std::string& src) {
    if (!dst || cap <= 0) return;
    const std::size_t n = (std::min)(src.size(), std::size_t(cap - 1));
    std::memcpy(dst, src.data(), n);
    dst[n] = '\0';
}

struct Engine {
    std::mutex mutex;
    HMODULE hOrt = nullptr;
    const OrtApi* api = nullptr;
    uint32_t apiVersion = 0;
    OrtEnv* env = nullptr;
    OrtSession* session = nullptr;
    OrtMemoryInfo* cpuMem = nullptr;
    std::wstring modelPath;
    std::wstring runtimeDir;
    std::string backend = "none";
    bool configured = false;
    bool useDirectML = false;
    std::string inName = "image";
    std::array<std::string, 3> outNames = {"whole", "families", "pbr"};

    bool Check(OrtStatus* status, std::string& err) {
        if (!status) return true;
        if (api) {
            const char* msg = api->GetErrorMessage(status);
            err = msg ? msg : "ONNX Runtime error";
            api->ReleaseStatus(status);
        } else {
            err = "ONNX Runtime error";
        }
        return false;
    }

    void ReleaseSessionLocked() {
        if (session && api) {
            api->ReleaseSession(session);
            session = nullptr;
        }
    }

    void ShutdownLocked() {
        ReleaseSessionLocked();
        if (cpuMem && api) { api->ReleaseMemoryInfo(cpuMem); cpuMem = nullptr; }
        if (env && api) { api->ReleaseEnv(env); env = nullptr; }
        api = nullptr;
        if (hOrt) { FreeLibrary(hOrt); hOrt = nullptr; }
        configured = false;
        useDirectML = false;
        backend = "none";
    }

    bool LoadRuntimeLocked(const std::wstring& dir, std::string& err) {
        if (api && env && cpuMem) return true;
        std::vector<fs::path> candidates;
        if (!dir.empty()) candidates.push_back(fs::path(dir) / L"onnxruntime.dll");
        // Also probe the directory containing rtx_surface_gpu.dll itself.
        HMODULE selfMod = nullptr;
        if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                               reinterpret_cast<LPCWSTR>(&CopyStr), &selfMod)) {
            wchar_t selfPath[MAX_PATH * 4]{};
            if (GetModuleFileNameW(selfMod, selfPath, static_cast<DWORD>(std::size(selfPath))) > 0) {
                candidates.push_back(fs::path(selfPath).parent_path() / L"onnxruntime.dll");
            }
        }
        for (const fs::path& cand : candidates) {
            std::error_code ec;
            if (!fs::is_regular_file(cand, ec)) continue;
            // Preload sibling DirectML.dll if present so onnxruntime.dll binds to our modern redistributable.
            const fs::path dmlSib = cand.parent_path() / L"DirectML.dll";
            if (fs::is_regular_file(dmlSib, ec)) {
                LoadLibraryExW(dmlSib.c_str(), nullptr, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
            }
            hOrt = LoadLibraryExW(cand.c_str(), nullptr, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
            if (hOrt) break;
        }
        if (!hOrt) hOrt = LoadLibraryW(L"onnxruntime.dll");
        if (!hOrt) {
            err = "onnxruntime.dll not found";
            return false;
        }
        auto getBase = reinterpret_cast<FnOrtGetApiBase>(GetProcAddress(hOrt, "OrtGetApiBase"));
        if (!getBase) {
            err = "OrtGetApiBase missing in onnxruntime.dll";
            ShutdownLocked();
            return false;
        }
        const OrtApiBase* base = getBase();
        if (!base) {
            err = "OrtGetApiBase returned null";
            ShutdownLocked();
            return false;
        }
        for (uint32_t ver : {uint32_t(ORT_API_VERSION), 20u, 17u, 14u}) {
            api = base->GetApi(ver);
            if (api) { apiVersion = ver; break; }
        }
        if (!api) {
            err = "incompatible onnxruntime.dll API version";
            ShutdownLocked();
            return false;
        }
        if (!Check(api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "RtxSurfaceGpu", &env), err)) {
            ShutdownLocked();
            return false;
        }
        if (!Check(api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &cpuMem), err)) {
            ShutdownLocked();
            return false;
        }
        return true;
    }

    bool TryAppendDirectML(OrtSessionOptions* opts) {
        const OrtDmlApiPrefix* dmlApi = nullptr;
        OrtStatus* st = api->GetExecutionProviderApi("DML", apiVersion, reinterpret_cast<const void**>(&dmlApi));
        if (!st && dmlApi && dmlApi->SessionOptionsAppendExecutionProvider_DML) {
            OrtStatus* st2 = dmlApi->SessionOptionsAppendExecutionProvider_DML(opts, 0);
            if (!st2) return true;
            api->ReleaseStatus(st2);
        } else if (st) {
            api->ReleaseStatus(st);
        }
        auto legacy = reinterpret_cast<FnAppendDmlLegacy>(GetProcAddress(hOrt, "OrtSessionOptionsAppendExecutionProvider_DML"));
        if (legacy) {
            OrtStatus* st3 = legacy(opts, 0);
            if (!st3) return true;
            api->ReleaseStatus(st3);
        }
        return false;
    }

    bool EnsureSessionLocked(std::string& err) {
        if (session) return true;
        if (!configured) { err = "GPU PBR engine not initialized"; return false; }
        if (!LoadRuntimeLocked(runtimeDir, err)) return false;

        OrtSessionOptions* opts = nullptr;
        if (!Check(api->CreateSessionOptions(&opts), err)) return false;
        // DirectML requires sequential execution and disabled memory pattern.
        (void)Check(api->DisableMemPattern(opts), err);
        (void)Check(api->SetSessionExecutionMode(opts, ORT_SEQUENTIAL), err);
        (void)Check(api->SetSessionGraphOptimizationLevel(opts, ORT_ENABLE_ALL), err);
        (void)Check(api->SetIntraOpNumThreads(opts, 2), err);

        useDirectML = TryAppendDirectML(opts);
        backend = useDirectML ? "DirectML" : "ORT-CPU";

        OrtStatus* st = api->CreateSession(env, modelPath.c_str(), opts, &session);
        api->ReleaseSessionOptions(opts);
        if (!Check(st, err)) {
            session = nullptr;
            return false;
        }

        // Read actual model input/output names so exported graphs always bind cleanly.
        OrtAllocator* alloc = nullptr;
        if (Check(api->GetAllocatorWithDefaultOptions(&alloc), err) && alloc) {
            size_t nIn = 0, nOut = 0;
            if (Check(api->SessionGetInputCount(session, &nIn), err) && nIn >= 1) {
                char* nm = nullptr;
                if (Check(api->SessionGetInputName(session, 0, alloc, &nm), err) && nm) {
                    inName = nm;
                    api->AllocatorFree(alloc, nm);
                }
            }
            if (Check(api->SessionGetOutputCount(session, &nOut), err) && nOut >= 3) {
                for (size_t i = 0; i < 3; ++i) {
                    char* nm = nullptr;
                    if (Check(api->SessionGetOutputName(session, i, alloc, &nm), err) && nm) {
                        outNames[i] = nm;
                        api->AllocatorFree(alloc, nm);
                    }
                }
            }
        }
        return true;
    }
};

Engine& Global() {
    static Engine e;
    return e;
}

// Bilinear resize from RGBA8 (w x h) into planar float32 RGB [3, S, S] in [0, 1].
void ResizeToPlanarRGB(const uint8_t* rgba, int w, int h, int side, std::vector<float>& dst) {
    const std::size_t plane = std::size_t(side) * std::size_t(side);
    dst.resize(plane * 3);
    float* rOut = dst.data();
    float* gOut = dst.data() + plane;
    float* bOut = dst.data() + plane * 2;
    const float sx = float(w) / float(side);
    const float sy = float(h) / float(side);
    for (int y = 0; y < side; ++y) {
        const float fy = (y + 0.5f) * sy - 0.5f;
        const int y0 = (std::max)(0, (std::min)(h - 1, int(std::floor(fy))));
        const int y1 = (std::min)(h - 1, y0 + 1);
        const float wy = (std::max)(0.f, (std::min)(1.f, fy - y0));
        const uint8_t* row0 = rgba + std::size_t(y0) * std::size_t(w) * 4;
        const uint8_t* row1 = rgba + std::size_t(y1) * std::size_t(w) * 4;
        for (int x = 0; x < side; ++x) {
            const float fx = (x + 0.5f) * sx - 0.5f;
            const int x0 = (std::max)(0, (std::min)(w - 1, int(std::floor(fx))));
            const int x1 = (std::min)(w - 1, x0 + 1);
            const float wx = (std::max)(0.f, (std::min)(1.f, fx - x0));
            const uint8_t* p00 = row0 + std::size_t(x0) * 4;
            const uint8_t* p10 = row0 + std::size_t(x1) * 4;
            const uint8_t* p01 = row1 + std::size_t(x0) * 4;
            const uint8_t* p11 = row1 + std::size_t(x1) * 4;
            const float w00 = (1.f - wx) * (1.f - wy);
            const float w10 = wx * (1.f - wy);
            const float w01 = (1.f - wx) * wy;
            const float w11 = wx * wy;
            const std::size_t idx = std::size_t(y) * std::size_t(side) + std::size_t(x);
            rOut[idx] = (p00[0] * w00 + p10[0] * w10 + p01[0] * w01 + p11[0] * w11) * (1.f / 255.f);
            gOut[idx] = (p00[1] * w00 + p10[1] * w10 + p01[1] * w01 + p11[1] * w11) * (1.f / 255.f);
            bOut[idx] = (p00[2] * w00 + p10[2] * w10 + p01[2] * w01 + p11[2] * w11) * (1.f / 255.f);
        }
    }
}

} // namespace

extern "C" {

RTX_GPU_API int RtxGpuPbr_GetPbrSide() {
    return RTX_GPU_PBR_SIDE;
}

RTX_GPU_API int RtxGpuPbr_Init(const wchar_t* modelPath,
                               const wchar_t* runtimeDir,
                               char* backendOut,
                               int backendCap,
                               char* errorOut,
                               int errorCap) {
    Engine& e = Global();
    std::lock_guard<std::mutex> lock(e.mutex);
    std::string err;
    if (!modelPath || !*modelPath) {
        CopyStr(errorOut, errorCap, "empty model path");
        return 0;
    }
    std::error_code ec;
    if (!fs::is_regular_file(fs::path(modelPath), ec)) {
        CopyStr(errorOut, errorCap, "model file not found");
        return 0;
    }
    e.ReleaseSessionLocked();
    e.modelPath = modelPath;
    e.runtimeDir = runtimeDir ? runtimeDir : L"";
    if (!e.LoadRuntimeLocked(e.runtimeDir, err)) {
        CopyStr(errorOut, errorCap, err);
        return 0;
    }
    // Probe DirectML EP creation without allocating full model weights yet (0 MiB idle VRAM!).
    OrtSessionOptions* probeOpts = nullptr;
    if (e.Check(e.api->CreateSessionOptions(&probeOpts), err)) {
        e.useDirectML = e.TryAppendDirectML(probeOpts);
        e.api->ReleaseSessionOptions(probeOpts);
    }
    e.backend = e.useDirectML ? "DirectML" : "ORT-CPU";
    e.configured = true;
    CopyStr(backendOut, backendCap, e.backend);
    CopyStr(errorOut, errorCap, "");
    return 1;
}

RTX_GPU_API int RtxGpuPbr_Infer(const uint8_t* rgba,
                                int width,
                                int height,
                                float* outWhole18,
                                float* outFam18x112x112,
                                float* outPbr6x448x448,
                                char* errorOut,
                                int errorCap) {
    if (!rgba || width <= 0 || height <= 0 || !outWhole18 || !outFam18x112x112 || !outPbr6x448x448) {
        CopyStr(errorOut, errorCap, "invalid arguments");
        return 0;
    }
    Engine& e = Global();
    std::lock_guard<std::mutex> lock(e.mutex);
    std::string err;
    if (!e.EnsureSessionLocked(err)) {
        CopyStr(errorOut, errorCap, err);
        return 0;
    }

    std::vector<float> inputBuf;
    ResizeToPlanarRGB(rgba, width, height, RTX_GPU_INPUT_SIDE, inputBuf);
    const int64_t inShape[4] = {1, 3, RTX_GPU_INPUT_SIDE, RTX_GPU_INPUT_SIDE};
    OrtValue* inTensor = nullptr;
    if (!e.Check(e.api->CreateTensorWithDataAsOrtValue(
                     e.cpuMem, inputBuf.data(), inputBuf.size() * sizeof(float),
                     inShape, 4, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &inTensor),
                 err)) {
        CopyStr(errorOut, errorCap, err);
        return 0;
    }

    const char* inNames[1] = {e.inName.c_str()};
    const char* outNames[3] = {e.outNames[0].c_str(), e.outNames[1].c_str(), e.outNames[2].c_str()};
    OrtValue* outTensors[3] = {nullptr, nullptr, nullptr};

    const bool okRun = e.Check(e.api->Run(e.session, nullptr, inNames, &inTensor, 1, outNames, 3, outTensors), err);
    e.api->ReleaseValue(inTensor);
    if (!okRun) {
        for (OrtValue* v : outTensors) if (v) e.api->ReleaseValue(v);
        CopyStr(errorOut, errorCap, err);
        return 0;
    }

    const auto copyTensor = [&](OrtValue* val, float* dst, std::size_t expectedCount) -> bool {
        if (!val) return false;
        OrtTensorTypeAndShapeInfo* info = nullptr;
        if (!e.Check(e.api->GetTensorTypeAndShape(val, &info), err)) return false;
        size_t elemCount = 0;
        const bool okCount = e.Check(e.api->GetTensorShapeElementCount(info, &elemCount), err);
        e.api->ReleaseTensorTypeAndShapeInfo(info);
        if (!okCount || elemCount != expectedCount) {
            err = "unexpected output tensor element count";
            return false;
        }
        float* ptr = nullptr;
        if (!e.Check(e.api->GetTensorMutableData(val, reinterpret_cast<void**>(&ptr)), err) || !ptr) return false;
        std::memcpy(dst, ptr, expectedCount * sizeof(float));
        return true;
    };

    const auto copyPbrTensor = [&](OrtValue* val, float* dst) -> bool {
        if (!val) return false;
        OrtTensorTypeAndShapeInfo* info = nullptr;
        if (!e.Check(e.api->GetTensorTypeAndShape(val, &info), err)) return false;
        size_t elemCount = 0;
        const bool okCount = e.Check(e.api->GetTensorShapeElementCount(info, &elemCount), err);
        e.api->ReleaseTensorTypeAndShapeInfo(info);
        if (!okCount) return false;

        constexpr std::size_t dstPlane = std::size_t(RTX_GPU_PBR_SIDE) * RTX_GPU_PBR_SIDE;
        constexpr std::size_t fullCount = std::size_t(RTX_GPU_PBR_CHANNELS) * dstPlane;
        constexpr std::size_t halfSide = 224;
        constexpr std::size_t halfPlane = halfSide * halfSide;
        constexpr std::size_t halfCount = std::size_t(RTX_GPU_PBR_CHANNELS) * halfPlane;

        float* ptr = nullptr;
        if (!e.Check(e.api->GetTensorMutableData(val, reinterpret_cast<void**>(&ptr)), err) || !ptr) return false;

        if (elemCount == fullCount) {
            std::memcpy(dst, ptr, fullCount * sizeof(float));
            return true;
        }
        if (elemCount == halfCount) {
            // Transparently bilinear-upsample legacy 224x224 ONNX models to 448x448.
            const float scale = float(halfSide) / float(RTX_GPU_PBR_SIDE);
            for (int c = 0; c < RTX_GPU_PBR_CHANNELS; ++c) {
                const float* sp = ptr + std::size_t(c) * halfPlane;
                float* dp = dst + std::size_t(c) * dstPlane;
                for (int y = 0; y < RTX_GPU_PBR_SIDE; ++y) {
                    const float fy = (y + 0.5f) * scale - 0.5f;
                    const int y0 = (std::max)(0, (std::min)(int(halfSide) - 1, int(std::floor(fy))));
                    const int y1 = (std::min)(int(halfSide) - 1, y0 + 1);
                    const float wy = (std::max)(0.f, (std::min)(1.f, fy - y0));
                    const float* r0 = sp + std::size_t(y0) * halfSide;
                    const float* r1 = sp + std::size_t(y1) * halfSide;
                    float* drow = dp + std::size_t(y) * RTX_GPU_PBR_SIDE;
                    for (int x = 0; x < RTX_GPU_PBR_SIDE; ++x) {
                        const float fx = (x + 0.5f) * scale - 0.5f;
                        const int x0 = (std::max)(0, (std::min)(int(halfSide) - 1, int(std::floor(fx))));
                        const int x1 = (std::min)(int(halfSide) - 1, x0 + 1);
                        const float wx = (std::max)(0.f, (std::min)(1.f, fx - x0));
                        const float v0 = r0[x0] * (1.f - wx) + r0[x1] * wx;
                        const float v1 = r1[x0] * (1.f - wx) + r1[x1] * wx;
                        drow[x] = v0 * (1.f - wy) + v1 * wy;
                    }
                }
            }
            return true;
        }
        err = "unexpected PBR output tensor element count";
        return false;
    };

    const bool okCopy =
        copyTensor(outTensors[0], outWhole18, std::size_t(RTX_GPU_FAMILIES)) &&
        copyTensor(outTensors[1], outFam18x112x112, std::size_t(RTX_GPU_FAMILIES) * RTX_GPU_FAM_SIDE * RTX_GPU_FAM_SIDE) &&
        copyPbrTensor(outTensors[2], outPbr6x448x448);

    for (OrtValue* v : outTensors) if (v) e.api->ReleaseValue(v);
    if (!okCopy) {
        CopyStr(errorOut, errorCap, err);
        return 0;
    }
    CopyStr(errorOut, errorCap, "");
    return 1;
}

RTX_GPU_API void RtxGpuPbr_ReleaseSession() {
    Engine& e = Global();
    std::lock_guard<std::mutex> lock(e.mutex);
    e.ReleaseSessionLocked();
}

RTX_GPU_API void RtxGpuPbr_Shutdown() {
    Engine& e = Global();
    std::lock_guard<std::mutex> lock(e.mutex);
    e.ShutdownLocked();
}

} // extern "C"
