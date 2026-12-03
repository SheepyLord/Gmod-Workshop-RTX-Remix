-- Included by the RTXFixesBinary workspace (premake5.lua at the repository root).
-- gmcl_rtxwater_win64.dll, RTX Water's native core: the water surface and its wave
-- simulation, handed straight to Remix through its C API. It is 64-bit only, like the
-- Remix runtime it talks to. Use tools/ci/build_modules.ps1 in the native loader repository.
function CreateRTXWaterProject(sourcePath, remixIncludePath)
	filter({})
	CreateProject({
		serverside = false,
		name = _OPTIONS["classic-fixes"] and "rtxwaterMain" or "rtxwater",
		source_path = sourcePath,
		manual_files = true
	})
		removeplatforms({"x86"})

		IncludeSDKCommon()
		undefines("GMOD_USE_SOURCESDK") -- Water uses the Lua ABI; only engine_open.cpp includes the SDK.
		cppdialect("C++17")
		exceptionhandling("On")
		floatingpoint("Fast")
		includedirs({sourcePath, remixIncludePath})
		files({
			sourcePath .. "/rtxwater.cpp",
			sourcePath .. "/engine_open.cpp",
			sourcePath .. "/wavesim.cpp",
			sourcePath .. "/wavesim.h"
		})
	filter({})
end
