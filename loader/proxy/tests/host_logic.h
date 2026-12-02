#pragma once
// What the synthetic game does once its own code runs: the probes and the marker the tests read. Shared by
// the two stand-ins for Garry's Mod's 64-bit game (ADR 0308):
//   host.cpp              bin\win64\gmod.exe of the x86-64 branch, whose work starts in main;
//   fixture_launcher.cpp  bin\win64\launcher.dll of the main branches, whose work starts in LauncherMain.
//
// argv[1] is a mode (--m4-probe, --m5-probe, --m4-hold) or the marker file to write; see host_logic.cpp.
// `marker_lines` are extra key=value lines for the marker, each ending in a newline.
int host_main(int argc, wchar_t** argv, const char* marker_lines = "");

// The text LauncherMain was given as its command line, for the activation probe's "winmain_arguments".
// Null in the x86-64 stand-in, which has no LauncherMain.
extern const char* g_host_winmain_arguments;
