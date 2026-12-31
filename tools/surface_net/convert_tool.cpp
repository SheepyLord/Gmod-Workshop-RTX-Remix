// Runs the converter on many pictures at once, for fit_maps.py.
//
//   convert_tool <pictures.raw> <weights.dat> <out.bin> <classes> [threads]
//
// pictures.raw: 512x512x3 bytes a picture, one after another. classes: the converter's class number of each, one
// byte each. out.bin: for each picture seven planes of 64x64 floats (8x8 pixels averaged): roughness and metal of the
// recipe without the network; the network's metal, roughness and sureness; roughness and metal the converter makes of
// all of it. It runs at idle priority, on 8 threads unless told otherwise.
//
// Build, in this folder, from a developer prompt of Visual Studio; <to_pbr> is material_pipeline\to_pbr of the patched
// fixes source (GPL-2.0, so is the program that comes out):
//
//   cl /nologo /std:c++17 /O2 /EHsc /W3 /DNOMINMAX /D_WIN64 /I <to_pbr> /Fe:convert_tool.exe convert_tool.cpp ^
//      <to_pbr>\surface_converter.cpp <to_pbr>\surface_net.cpp

#include "surface_net.h"

#include <windows.h>

#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <thread>
#include <vector>

using namespace MaterialPipeline::ToPBR::Surface;

namespace {

constexpr std::size_t Side = 512;                       // a picture's
constexpr std::size_t PictureBytes = Side * Side * 3;
constexpr std::size_t Small = 64;                       // an answer's side
constexpr std::size_t SmallSpots = Small * Small;
constexpr std::size_t Planes = 7;
constexpr float Sure = .88f;                            // of the surface: what Decide() says of a weapon's folder

std::vector<uint8_t> ReadAll(const char* path) {
    std::ifstream in(path, std::ios::binary);
    return std::vector<uint8_t>(std::istreambuf_iterator<char>(in), {});
}

// Converts one picture of 512x512 RGB and adds its seven planes, averaged, to out.
void Convert(const std::vector<uint8_t>& raw, Class cls, float* out) {
    Image picture;
    picture.width = picture.height = Side;
    picture.rgba.resize(Side * Side * 4);
    for (std::size_t x = 0; x < Side * Side; ++x) {
        for (int c = 0; c < 3; ++c) picture.rgba[x * 4 + c] = raw[x * 3 + c];
        picture.rgba[x * 4 + 3] = 255;
    }
    Seen seen;
    Net::Look(picture, seen, nullptr);
    const Maps plain = Make(picture, cls, Sure, {}, {}, {}, false);
    const Maps full = Make(picture, cls, Sure, {}, seen, {}, false);
    const Plane* planes[Planes] = {&plain.rough, &plain.metal, &seen.metal, &seen.rough,
                                   &seen.sure,   &full.rough,  &full.metal};
    for (std::size_t j = 0; j < Planes; ++j)
        for (std::size_t y = 0; y < Side; ++y)
            for (std::size_t x = 0; x < Side; ++x)
                out[j * SmallSpots + (y / 8) * Small + x / 8] += planes[j]->v[y * Side + x] / 64;
}

} // namespace

int main(int argc, char** argv) {
    if (argc < 5) return 2;
    SetPriorityClass(GetCurrentProcess(), IDLE_PRIORITY_CLASS);
    if (!Net::Load(ReadAll(argv[2]))) return 1;
    const std::vector<uint8_t> classes = ReadAll(argv[4]);
    std::vector<float> out(classes.size() * SmallSpots * Planes);
    std::atomic<std::size_t> next{0};
    std::vector<std::thread> workers;
    const int count = argc > 5 ? std::atoi(argv[5]) : 8;
    for (int k = 0; k < count; ++k) {
        workers.emplace_back([&] {
            std::ifstream pictures(argv[1], std::ios::binary);
            std::vector<uint8_t> raw(PictureBytes);
            for (std::size_t i; (i = next++) < classes.size();) {
                pictures.seekg(std::streamoff(i * PictureBytes));
                pictures.read(reinterpret_cast<char*>(raw.data()), std::streamsize(PictureBytes));
                Convert(raw, Class(classes[i]), out.data() + i * Planes * SmallSpots);
            }
        });
    }
    for (auto& worker : workers) worker.join();
    std::ofstream(argv[3], std::ios::binary)
        .write(reinterpret_cast<const char*>(out.data()), std::streamsize(out.size() * 4));
    std::printf("%zu\n", classes.size());
}
