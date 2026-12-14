-- Native loader (ADR 0395): nothing of this add-on in a start where this machine's loader did not start RTX (an off switch such as -nonativeloader, a removed loader), as the companion's first autorun answers.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
-- Packaged autorun adapter. Keep the shipped 1.3.1 initializer verbatim under a private path.
-- A server-delivered standalone may already have initialized the client before verified loading.
if CLIENT and DTScreen and DTScreen.Loaded then return end
if SERVER then
    if NativeLoaderDTSServerRegistered then return end
    NativeLoaderDTSServerRegistered = true
    AddCSLuaFile()
    AddCSLuaFile("dynamic_toolgun_screen/nl_original_init.lua")
end
include("dynamic_toolgun_screen/nl_original_init.lua")
