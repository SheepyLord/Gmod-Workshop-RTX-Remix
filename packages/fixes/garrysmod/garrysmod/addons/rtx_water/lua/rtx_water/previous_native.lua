-- A previous fixes autorun publishes only its successful X handoff. This file is
-- in the Water owner, which the released verified initializer still provides.
return function(name)
    if RTXFixesXNativeReady ~= true or (name ~= "rtxwater" and name ~= "rtxdebug") then return nil end
    if not util.IsBinaryModuleInstalled(name) then return nil, "not installed" end
    require(name)
    return name
end
