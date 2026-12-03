-- Stock lua.Run formats only a quoted process token. No executable input comes from files.
local token = %s
if not IsValid(pnlMainMenu) then return end
local function small(key)
    local value = cookie.GetString(key, "")
    return isstring(value) and #value <= 128 and value or ""
end
local result = {
    can_review_update = type(NativeLoaderRTXClient) == "table" and type(NativeLoaderRTXClient.ReviewUpdate) == "function",
    session_token = token,
    update_seen = _G.NativeLoaderUpdateSession == token,
    ignored_version = small("nativeloader.loader-update-ignored")
}
pnlMainMenu:Call("window.NativeLoaderReceiveMenuState(" .. util.TableToJSON(result) .. ")")
