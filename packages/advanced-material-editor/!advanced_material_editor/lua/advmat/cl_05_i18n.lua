--[[---------------------------------------------------------------------------
	Advanced Material Editor - client-side localisation

	"auto" follows gmod_language.  English is also the stable source language:
	AdvMat.LText can translate existing labels without making every VGUI call
	carry a localisation key.  New text should still use AdvMat.L directly.
-----------------------------------------------------------------------------]]

if not CLIENT then return end

AdvMat = AdvMat or {}
AdvMat.I18N = AdvMat.I18N or {}

local I = AdvMat.I18N
local DEFAULT = "en"
local SUPPORTED = { ["zh-tw"] = true, en = true, zh = true, ja = true, ko = true, fr = true, ru = true }
local ORDER = { "en", "zh", "ja", "ko", "fr", "ru" }

CreateClientConVar( "advmat_language", "auto", true, false,
	"Advanced Material Editor language; auto follows gmod_language." )

I.locales = { en = {}, zh = {}, ja = {}, ko = {}, fr = {}, ru = {} }
I.reverse = {}

local function SameTranslationVector( left, right )
	for _, lang in ipairs( ORDER ) do
		if I.locales[ lang ][ left ] ~= I.locales[ lang ][ right ] then return false end
	end
	return true
end

local function IndexReverse( text, key )
	if text == "" then return end
	local previous = I.reverse[ text ]
	if previous == nil then
		I.reverse[ text ] = key
	elseif previous ~= false and previous ~= key
	and not SameTranslationVector( previous, key ) then
		-- The same visible phrase can mean different controls in different
		-- locales (for example French "Ajuster" is both Fit and Adjust).  There
		-- is no key metadata on legacy VGUI labels, so leaving an ambiguous phrase
		-- unchanged is safer than silently translating it to the wrong action.
		I.reverse[ text ] = false
	end
end

local function ConVarString( name, fallback )
	local convar = GetConVar( name )
	return convar and convar.GetString and convar:GetString() or fallback
end

-- Keeping all six forms on one row makes omissions visible in review and
-- impossible at runtime.  Product and engine names deliberately stay native.
local function R( key, en, zh, ja, ko, fr, ru )
	local values = { en, zh, ja, ko, fr, ru }
	for n, lang in ipairs( ORDER ) do I.locales[ lang ][ key ] = values[ n ] end
	for _, text in ipairs( values ) do IndexReverse( text, key ) end
end

-- The phrase rows and the Traditional Chinese table, in files this one includes here in this order
-- (lua/advmat/i18n/, sent by advmat_loader.lua): a server sends no client Lua file over 64 KB compressed, so a
-- player whose copy differs from the server's could not get this file whole (native loader, ADR 0417).
I.Row = R
include( "advmat/i18n/rows_1.lua" )
include( "advmat/i18n/rows_2.lua" )
include( "advmat/i18n/rows_3.lua" )
I.Row = nil
include( "advmat/i18n/zh-tw.lua" )
ORDER[#ORDER + 1] = "zh-tw"
for key, text in pairs(I.locales["zh-tw"]) do IndexReverse(text, key) end

function I.DetectLanguage()
	local value = string.lower( ConVarString( "gmod_language", DEFAULT ) )
	value = string.gsub( value, "[%s%-]+", "_" )
	local function begins( prefix ) return string.sub( value, 1, #prefix ) == prefix end
	local function contains( part ) return string.find( value, part, 1, true ) ~= nil end
	if value == "tchinese" or value == "cht" or value == "zh_tw" or value == "zh_hk"
	or contains( "hant" ) then return "zh-tw" end
	if begins( "zh" ) or value == "schinese" or value == "tchinese"
	or value == "chs" or value == "cht" or contains( "chinese" )
	or contains( "hans" ) or contains( "hant" ) then return "zh" end
	if begins( "ja" ) or begins( "jp" ) or contains( "japanese" ) then return "ja" end
	if begins( "ko" ) or begins( "kr" ) or value == "koreana"
	or contains( "korean" ) then return "ko" end
	if begins( "fr" ) or contains( "french" ) or contains( "francais" ) then return "fr" end
	if begins( "ru" ) or contains( "russian" ) then return "ru" end
	return DEFAULT
end

function I.Reload()
	local selected = string.lower( ConVarString( "advmat_language", "auto" ) )
	if selected == "" or selected == "auto" then selected = I.DetectLanguage() end
	I.language = SUPPORTED[ selected ] and selected or DEFAULT
end

function I.GetLanguageOptions()
	return { "auto", "en", "zh", "zh-tw", "ja", "ko", "fr", "ru" }
end

local function Interpolate( output, variables )
	if not variables then return output end
	local replaced = string.gsub( output, "{{%s*([%w_]+)%s*}}", function( name )
		local value = variables[ name ]
		return value == nil and "{{" .. name .. "}}" or tostring( value )
	end )
	return replaced
end

function AdvMat.L( key, variables )
	local selected = I.locales[ I.language or DEFAULT ] or I.locales[ DEFAULT ]
	return Interpolate( selected[ key ] or I.locales[ DEFAULT ][ key ] or tostring( key ), variables )
end

function AdvMat.LText( source, variables )
	if not isstring( source ) or source == "" then return source end
	local key = I.reverse[ source ]
	if key then return AdvMat.L( key, variables ) end

	-- The texture editor appends shortcut hints to translated tool names and
	-- combines the name and explanation into one tooltip. Translate those exact
	-- source components independently while leaving the shortcut itself intact.
	local toolName, shortcut, toolTip = string.match( source,
		"^(.-)%s%s%((.-)%)\n(.*)$" )
	if toolName and I.reverse[ toolName ] and I.reverse[ toolTip ] then
		return AdvMat.LText( toolName ) .. "  (" .. shortcut .. ")\n" ..
			AdvMat.LText( toolTip )
	end
	local shortcutName, shortcutKey = string.match( source, "^(.-)\t(.+)$" )
	if shortcutName and I.reverse[ shortcutName ] then
		return AdvMat.LText( shortcutName ) .. "\t" .. shortcutKey
	end

	-- Foreground/background names are live values. ColourName has already
	-- localised each colour, so only the two labels need interpolation here.
	local foreground, background = string.match( source, "^FG: (.-)\nBG: (.-)$" )
	if foreground then
		return AdvMat.L( "texture.foreground_short", {
			colour = AdvMat.LText( foreground ),
		} ) .. "\n" .. AdvMat.L( "texture.background_short", {
			colour = AdvMat.LText( background ),
		} )
	end

	-- Category headers append a live row count to a translated group name.
	local prefix, count = string.match( source, "^(.-)%s%s%((%d+)%)$" )
	local prefixKey = prefix and I.reverse[ prefix ]
	if prefixKey then return AdvMat.L( prefixKey ) .. "  (" .. count .. ")" end

	for _, dynamicKey in ipairs( {
		"editor.prefix_surface", "texture.prefix_title", "texture.prefix_up_to",
		"texture.prefix_remove", "export.prefix_title", "export.prefix_written",
	} ) do
		local english = I.locales[ DEFAULT ][ dynamicKey ]
		if string.sub( source, 1, #english ) == english then
			return AdvMat.L( dynamicKey ) .. string.sub( source, #english + 1 )
		end
	end

	local n = string.match( source, "^Copied (%d+) material override%(s%)%.$" )
	if n then return AdvMat.L( "notify.copied_overrides", { count = n } ) end
	n = string.match( source, "^Pasted (%d+) material override%(s%)%.$" )
	if n then return AdvMat.L( "notify.pasted_overrides", { count = n } ) end
	n = string.match( source, "^Removed (%d+) material override%(s%)%.$" )
	if n then return AdvMat.L( "notify.removed_overrides", { count = n } ) end
	n = string.match( source, "^Copied (%d+) RTX material profile%(s%)%.$" )
	if n then return AdvMat.L( "notify.rtx_copied", { count = n } ) end
	n = string.match( source, "^Pasted (%d+) RTX material profile%(s%)%.$" )
	if n then return AdvMat.L( "notify.rtx_pasted", { count = n } ) end
	n = string.match( source, "^Removed (%d+) RTX material profile%(s%)%.$" )
	if n then return AdvMat.L( "notify.rtx_removed", { count = n } ) end
	local rejectReason = string.match( source, "^RTX profile rejected: (.+)$" )
	if rejectReason then return AdvMat.L( "notify.rtx_rejected", { reason = rejectReason } ) end
	local ruleReason = string.match( source, "^Material override rejected: (.+)$" )
	if ruleReason then return AdvMat.L( "notify.rule_rejected", { reason = ruleReason } ) end
	local diskReason = string.match( source,
		"^Your material change is live, but the server could not save it to disk: (.+)%. It will keep trying%.$" )
	if diskReason then return AdvMat.L( "notify.persist_failed", { reason = diskReason } ) end
	local dupeCount, dupeReason = string.match( source,
		"^(%d+) material override%(s%) in that dupe were not applied: (.+)$" )
	if dupeCount then
		return AdvMat.L( "notify.dupe_skipped", { count = dupeCount, reason = dupeReason } )
	end
	local detail = string.match( source, "^That surface does not report a material path(.*)%.$" )
	if detail then return AdvMat.L( "notify.surface_path", { detail = detail } ) end
	n = string.match( source, "^Set (%d+) related parameter%(s%)%.$" )
	if n then return AdvMat.L( "notify.set_related", { count = n } ) end
	local saved, removed = string.match( source, "^Saved (%d+) override%(s%), removed (%d+)%.$" )
	if saved then
		return AdvMat.L( "notify.saved", { count = saved,
			removed = AdvMat.L( "notify.removed_suffix", { count = removed } ) } )
	end
	saved = string.match( source, "^Saved (%d+) override%(s%)%.$" )
	if saved then return AdvMat.L( "notify.saved", { count = saved, removed = "" } ) end
	local name = string.match( source, "^Preset saved as (.+)$" )
	if name then return AdvMat.L( "notify.preset_saved", { name = name } ) end
	name = string.match( source, "^Deleted preset (.+)$" )
	if name then return AdvMat.L( "notify.preset_deleted", { name = name } ) end
	n = string.match( source, "^Copied to (%d+) sub%-material%(s%)%.$" )
	if n then return AdvMat.L( "notify.copied_submats", { count = n } ) end
	name = string.match( source, "^Kept as (.+)$" )
	if name then return AdvMat.L( "notify.kept", { name = name } ) end
	name = string.match( source, "^Forgot (.+)$" )
	if name then return AdvMat.L( "notify.forgot", { name = name } ) end
	n = string.match( source, "^Imported (%d+) rule%(s%)%.$" )
	if n then return AdvMat.L( "notify.imported", { count = n } ) end
	n = string.match( source, "^Importing (%d+) rule%(s%)%.%.%.$" )
	if n then return AdvMat.L( "notify.importing", { count = n } ) end
	name = string.match( source, "^Applied to (.+)$" )
	if name then return AdvMat.L( "notify.applied", { name = name } ) end
	local selected = string.match( source, "^You have ([%d%.]+)%% of the picture selected%.$" )
	if selected then return AdvMat.L( "texture.percent_selected", { value = selected } ) end
	local base = string.match( source,
		"^(.-)%s%sSome parts are hidden %- those cannot be clicked until you show them again%.$" )
	if base then return AdvMat.L( "model.hidden_suffix", { base = AdvMat.LText( base ) } ) end
	local model, subCount, modelTail = string.match( source,
		"^(.-)%s%s%s%s%((%d+) sub%-material(.-)%)$" )
	if model then return AdvMat.L( "editor.model_count", {
		model = model, count = subCount,
		trimmed = string.find( modelTail or "", "32 slot", 1, true )
			and AdvMat.L( "editor.model_trimmed" ) or "",
	} ) end
	n = string.match( source, "^(%d+) persistent rule%(s%) on the server%.$" )
	if n then return AdvMat.L( "browser.status", { count = n } ) end
	n = string.match( source, "^This needs (%d+) image file%(s%)$" )
	if n then return AdvMat.L( "export.needs_images", { count = n } ) end
	local path = string.match( source, "^could not read (.+)$" )
	if path then return AdvMat.L( "error.read", { path = path } ) end
	path = string.match( source, "^could not write (.+)$" )
	if path then return AdvMat.L( "error.write", { path = path } ) end
	local kind = string.match( source, "^no builder for (.+)$" )
	if kind then return AdvMat.L( "error.builder", { kind = kind } ) end
	local actualw, actualh, expectedw, expectedh = string.match( source,
		"^edit render target is ([%-]?%d+)x([%-]?%d+) instead of ([%-]?%d+)x([%-]?%d+)$" )
	if actualw then return AdvMat.L( "error.edit_target_size", {
		actualw = actualw, actualh = actualh,
		expectedw = expectedw, expectedh = expectedh,
	} ) end
	local width, height = string.match( source,
		"^this renderer cannot save (%d+)x(%d+) texture edits at full resolution$" )
	if width then return AdvMat.L( "error.edit_full_resolution", {
		width = width, height = height,
	} ) end

	return Interpolate( source, variables )
end

function AdvMat.NotifyLocal( message, kind, duration )
	notification.AddLegacy( AdvMat.LText( message ), kind, duration )
end

function I.HasKey( key ) return I.locales[ DEFAULT ][ key ] ~= nil end

function I.ApplyToolPhrases()
	if not language or not language.Add then return end
	language.Add( "tool.advmateditor.name", AdvMat.L( "tool.name" ) )
	language.Add( "tool.advmateditor.desc", AdvMat.L( "tool.desc" ) )
	language.Add( "tool.advmateditor.left", AdvMat.L( "tool.left" ) )
	language.Add( "tool.advmateditor.left_world", AdvMat.L( "tool.left_world" ) )
	language.Add( "tool.advmateditor.right", AdvMat.L( "tool.right" ) )
	language.Add( "tool.advmateditor.right_paste", AdvMat.L( "tool.right_paste" ) )
	language.Add( "tool.advmateditor.reload", AdvMat.L( "tool.reload" ) )
	language.Add( "tool.advmateditor.reload_strip", AdvMat.L( "tool.reload_strip" ) )
end

-- Weak roots keep localisation out of unrelated addons and do not extend a
-- closed window's lifetime.  Dynamic labels are re-read only when their text
-- changes, so switching language while a window is open remains safe.
I.roots = I.roots or setmetatable( {}, { __mode = "k" } )

local function ClassName( panel )
	return panel.GetClassName and panel:GetClassName() or ""
end

function I.LocalizePanel( panel )
	if not IsValid( panel ) then return end
	local class = ClassName( panel )
	local textPanel = class ~= "DTextEntry" and class ~= "DNumberWang"

	if textPanel and panel.GetText and panel.SetText then
		local current = panel:GetText()
		if panel.AdvMatI18NLastText == nil or current ~= panel.AdvMatI18NLastText then
			panel.AdvMatI18NSourceText = current
		end
		local translated = panel.AdvMatI18NTextKey
            and AdvMat.L( panel.AdvMatI18NTextKey ) or AdvMat.LText( panel.AdvMatI18NSourceText )
		if current ~= translated then panel:SetText( translated ) end
		panel.AdvMatI18NLastText = translated
		if panel.AdvMatI18NAutoWidth and panel.SetWide and surface
		and surface.SetFont and surface.GetTextSize and AdvMat.RowHeight then
			surface.SetFont( "AdvMatText" )
			local textWidth = surface.GetTextSize( translated )
			panel:SetWide( AdvMat.RowHeight() + textWidth + 20 )
		end
	end

	if panel.GetTooltip and panel.SetTooltip then
		local current = panel:GetTooltip()
		if panel.AdvMatI18NTipParts then
			local parts = {}
			for n, part in ipairs( panel.AdvMatI18NTipParts ) do parts[ n ] = AdvMat.LText( part ) end
			local translated = table.concat( parts, panel.AdvMatI18NTipSeparator or "\n" )
			if current ~= translated then panel:SetTooltip( translated ) end
			panel.AdvMatI18NLastTip = translated
		elseif isstring( current ) and current ~= "" then
			if panel.AdvMatI18NLastTip == nil or current ~= panel.AdvMatI18NLastTip then
				panel.AdvMatI18NSourceTip = current
			end
			local translated = AdvMat.LText( panel.AdvMatI18NSourceTip )
			if current ~= translated then panel:SetTooltip( translated ) end
			panel.AdvMatI18NLastTip = translated
		end
	end

	if panel.GetPlaceholderText and panel.SetPlaceholderText then
		local current = panel:GetPlaceholderText()
		if isstring( current ) and current ~= "" then
			if panel.AdvMatI18NLastHint == nil or current ~= panel.AdvMatI18NLastHint then
				panel.AdvMatI18NSourceHint = current
			end
			local translated = AdvMat.LText( panel.AdvMatI18NSourceHint )
			if current ~= translated then panel:SetPlaceholderText( translated ) end
			panel.AdvMatI18NLastHint = translated
		end
	end

	if class == "DComboBox" and istable( panel.Choices ) then
		panel.AdvMatI18NChoices = panel.AdvMatI18NChoices or {}
		for n, choice in ipairs( panel.Choices ) do
			local source = panel.AdvMatI18NChoices[ n ] or choice
			panel.AdvMatI18NChoices[ n ] = source
			panel.Choices[ n ] = AdvMat.LText( source )
		end
	end

	for _, child in ipairs( panel.GetChildren and panel:GetChildren() or {} ) do
		I.LocalizePanel( child )
	end
end

function I.Track( panel )
	if not IsValid( panel ) then return panel end
	I.roots[ panel ] = true
	I.LocalizePanel( panel )
	return panel
end

function I.ApplyOpenWindows()
	for panel in pairs( I.roots ) do
		if IsValid( panel ) then I.LocalizePanel( panel ) else I.roots[ panel ] = nil end
	end
end

I.Reload()
I.ApplyToolPhrases()

local nextApply = 0
hook.Add( "Think", "AdvMat.LocalizeOpenWindows", function()
	if RealTime() < nextApply then return end
	nextApply = RealTime() + 0.15
	I.ApplyOpenWindows()
end )

local function ReloadLanguage( rebuildSpawnMenu )
	I.Reload()
	I.ApplyToolPhrases()
	I.ApplyOpenWindows()
	if hook and hook.Run then hook.Run( "AdvMatLanguageChanged", I.language ) end
	if rebuildSpawnMenu then timer.Simple( 0, function() RunConsoleCommand( "spawnmenu_reload" ) end ) end
end

if cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback( "advmat_language", function()
		ReloadLanguage( true )
	end, "AdvMat.LanguageOverrideChanged" )

	cvars.AddChangeCallback( "gmod_language", function()
		local selected = ConVarString( "advmat_language", "auto" )
		if selected == "auto" or selected == "" then ReloadLanguage( true ) end
	end, "AdvMat.GModLanguageChanged" )
end

hook.Add( "InitPostEntity", "AdvMat.DetectLanguageAfterInit", function()
	local before = I.language
	I.Reload()
	I.ApplyToolPhrases()
	if before ~= I.language then RunConsoleCommand( "spawnmenu_reload" ) end
end )
