#pragma once
// Vectors in Source units (Z up), and what a unit and a second are to sound.
#include <algorithm>
#include <cmath>

namespace nl::audio {

struct V3 {
  float x = 0, y = 0, z = 0;
  V3 operator+(V3 o) const { return {x + o.x, y + o.y, z + o.z}; }
  V3 operator-(V3 o) const { return {x - o.x, y - o.y, z - o.z}; }
  V3 operator*(float s) const { return {x * s, y * s, z * s}; }
  V3 operator-() const { return {-x, -y, -z}; }
  float dot(V3 o) const { return x * o.x + y * o.y + z * o.z; }
  V3 cross(V3 o) const { return {y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x}; }
  float length() const { return std::sqrt(dot(*this)); }
  bool finite() const { return std::isfinite(x) && std::isfinite(y) && std::isfinite(z); }
  float operator[](int i) const { return i == 0 ? x : i == 1 ? y : z; }
};
inline V3 unit(V3 v, V3 otherwise = {1, 0, 0}) {
  const float l = v.length();
  return l > 1e-6f ? v * (1 / l) : otherwise;
}
inline V3 mix(V3 a, V3 b, float t) { return a + (b - a) * t; }
inline V3 min(V3 a, V3 b) { return {std::min(a.x, b.x), std::min(a.y, b.y), std::min(a.z, b.z)}; }
inline V3 max(V3 a, V3 b) { return {std::max(a.x, b.x), std::max(a.y, b.y), std::max(a.z, b.z)}; }

// Maps are built at 16 units to the foot (a figure of 72 units is a little taller than its doors want it): rooms sound as large as they look
// with this one, not with the 0.0254 the physics use.
constexpr float kMetres = 0.01905f;
constexpr float kSpeedOfSound = 343.0f;                     // metres a second
constexpr float kRate = 44100.0f;                           // the engine paints at this rate and no other
constexpr float kSamplesPerUnit = kMetres / kSpeedOfSound * kRate;

// Three bands everywhere: below 500 Hz, 500 to 4,000 Hz, above. What a wall or the air does is reckoned at one frequency of each.
constexpr int kBands = 3;
constexpr float kBandEdge[2] = {500.0f, 4000.0f};
constexpr float kBandCentre[kBands] = {200.0f, 1400.0f, 8000.0f};
struct Bands {
  float v[kBands]{};
  float& operator[](int i) { return v[i]; }
  float operator[](int i) const { return v[i]; }
  static Bands all(float x) { return {{x, x, x}}; }
  Bands operator*(float s) const { return {{v[0] * s, v[1] * s, v[2] * s}}; }
  Bands operator*(const Bands& o) const { return {{v[0] * o[0], v[1] * o[1], v[2] * o[2]}}; }
  Bands operator+(const Bands& o) const { return {{v[0] + o[0], v[1] + o[1], v[2] + o[2]}}; }
  float most() const { return std::max({v[0], v[1], v[2]}); }
};
inline float db(float amplitude) { return 20 * std::log10(std::max(amplitude, 1e-9f)); }
inline float from_db(float decibel) { return std::pow(10.0f, decibel / 20); }

}  // namespace nl::audio
