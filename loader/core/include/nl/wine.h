#pragma once
// Wine and Proton as the loader sees them (ADR 0379). Only Wine's ntdll exports `wine_get_version`;
// Windows' does not, so on Windows version() is empty, active() is false and every branch of the
// loader that asks it is skipped.

#include <string>

namespace nl::wine {

// The Wine version this process runs under ("10.0"), from ntdll's wine_get_version; empty on Windows.
std::string version();
// Wine's build string ("wine-10.0 (Proton-10.0-3)"), from ntdll's wine_get_build_id; empty on
// Windows or when the export is missing.
std::string build_id();
// True when this process runs under Wine (Proton included): version() is not empty.
bool active();

}  // namespace nl::wine
