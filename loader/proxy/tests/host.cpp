// Deliberately tiny host: the loader runs before this CRT/main, via the static WINMM.dll import (host_logic.cpp
// calls timeGetTime). The stand-in for the x86-64 branch's bin\win64\gmod.exe; what it does is in host_logic.cpp.
#include "host_logic.h"

int wmain(int argc, wchar_t** argv) { return host_main(argc, argv); }
