# premake5.lua

The complete fixes project from patch 21. Run Premake with the checked helper and VS 2022 target. The optional `--classic-fixes` selects the RTXFixesBinaryMain workspace and Lua name. MSBuild generates the clients from the same source. Generated solutions, projects, intermediate files and DLLs belong in build scratch. [Build procedure](../../../../../tools/ci/build_modules.ps1.md)
