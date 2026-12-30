// GPL-2.0, like the rest of the RTX fixes. The native loader's review of 2026-11-16 (finding 2): the
// Remix options Lua may set through RemixConfig.SetConfigVariable. Any server's client Lua reaches that
// function, and the runtime keeps what it sets in its User layer, which the Remix menu's "Save Settings"
// writes to user.conf. R19 (ADR 0112) refused fourteen path options by name and let every other option
// through: among them the capture hotkey (a modifier alone fires on every frame it is held, and each
// capture is written under rtx-remix/captures), the sky probe's size, the replacement switches, the crash
// hotkeys and a texture path the upstream merge of 2026-11-14 added. Lua now sets only what the RTX
// package's own Lua sets: the sky, the weather and the fog, the tone curve, the game's lights, the
// session's texture lists and the RTX Remix tab's settings. Everything else stays with rtx.conf and the
// Remix menu. The security review of 2026-12-21 (the native loader's ADR 0454): a value is one line of plain
// text (or a list of hashes), and each allowed option whose value is text takes only the form its reader in
// the runtime knows.
// No SDK and no Windows header: tests/remix_option_policy_test.cpp compiles this file alone.
#pragma once

#include <cctype>
#include <cstddef>
#include <string>
#include <string_view>

#include "lua_path_policy.h"

namespace RemixOptionPolicy {

// The longest option name and value Lua may pass. The runtime's names are under 80 bytes; the longest
// values are the companion's texture lists (at most 4096 hashes of 18 characters each, about 90 KB).
constexpr size_t MaxKey = 256;
constexpr size_t MaxValue = 1024 * 1024;

// An option name as the lists below hold it: lower case, without white space.
inline std::string Normal(std::string_view key) {
    std::string out;
    out.reserve(key.size());
    for (char c : key) {
        const auto byte = static_cast<unsigned char>(c);
        if (std::isspace(byte)) continue;
        out += static_cast<char>(std::tolower(byte));
    }
    return out;
}

inline bool StartsWith(std::string_view text, std::string_view prefix) {
    return text.size() >= prefix.size() && text.compare(0, prefix.size(), prefix) == 0;
}

// Never from Lua, whatever the allowed list holds: the options whose value is a file or folder
// (LuaPathPolicy::RemixPathOption), captures, the replacement switches, key bindings, the crash and
// debugger hotkeys, the profiler, automation, the camera sequence recorder, Nsight, the splash and the
// menu's own settings, the sky probe's size, the GPU overrides, the generated mods' rank and diagnostic
// logging.
inline bool Refused(std::string_view key) {
    const std::string name = Normal(key);
    if (LuaPathPolicy::RemixPathOption(name)) return true;
    static constexpr const char* kPrefixes[] = {
        "rtx.capture",            // rtx.captureHotKey, rtx.captureShowMenuOnHotkey, ..., rtx.capture.*
        "rtx.enablereplacement",  // rtx.enableReplacementAssets, ...Lights, ...Materials, ...Meshes
        "rtx.profiler.", "rtx.automation.", "rtx.camerasequence.", "rtx.nsight.", "rtx.freecam.", "rtx.gui.",
        "rtx.gpuoverride.",
    };
    static constexpr const char* kNames[] = {
        "rtx.skyprobeside", "rtx.welcomemessage", "rtx.splashmessagedisplaytimeseconds", "rtx.hidesplashmessage",
        "rtx.enablecrashhotkey", "rtx.crashhotkey", "rtx.gpucrashhotkey", "rtx.enablebreakintodebuggeronpressingb",
        "rtx.remixmenukeybinds", "rtx.dumpallinstancesonframe", "rtx.gmod.fallbackmods",
        "rtx.gmod.enableinstrumentation",
    };
    for (const char* prefix : kPrefixes)
        if (StartsWith(name, prefix)) return true;
    for (const char* refused : kNames)
        if (name == refused) return true;
    return false;
}

// What the RTX package's Lua sets (the patch's README names each source): whole groups where its Lua
// sets many options from data (the sky, the weather and the fog; the tone curve and the content packs'
// looks; ReSTIR DI from the default map config; RTX Water; the companion's session lists), and single
// options.
inline bool Allowed(std::string_view key) {
    const std::string name = Normal(key);
    static constexpr const char* kPrefixes[] = {
        "rtx.atmosphere.", "rtx.weather.", "rtx.volumetrics.", "rtx.tonemap.", "rtx.autoexposure.", "rtx.bloom.",
        "rtx.postfx.", "rtx.di.", "rtx.translucentmaterial.", "rtx.gmod.",
    };
    static constexpr const char* kNames[] = {
        // the sky and the game's lights: the map lights, the fixes' settings, the companion's sky and menu,
        // Poolrooms RTX, the content packs, the map RTX add-ons (their fallback light)
        "rtx.skybrightness", "rtx.skymode", "rtx.ignoregamepointlights", "rtx.ignoregamespotlights",
        "rtx.ignoregamedirectionallights", "rtx.fallbacklightmode", "rtx.playermodel.enableprimaryshadows",
        "rtx.enabledirecttranslucentshadows",
        // the RTX Remix tab's Remix settings
        "rtx.graphicspreset", "rtx.upscalertype", "rtx.qualitydlss", "rtx.fsr.preset", "rtx.framegenerationtype",
        "rtx.integrateindirectmode", "rtx.pathmaxbounces",
        // the physgun's glow
        "rtx.legacyemissivecolorsstring", "rtx.legacyemissiveintensitiesstring",
        // texture lists: ARC9's scopes, the bullet break simulator, VR's held camera, the default map config
        "rtx.raytracedrendertargettextures", "rtx.recomputetexturehashonwrite", "rtx.opacitymicromapignoretextures",
        "rtx.ignoretextures", "rtx.hideinstancetextures",
        // the default map config's settings for API lights
        "rtx.neecache.enableanalyticallight", "rtx.rislightsamplecount",
        "rtx.denoisedirectandindirectlightingseparately", "rtx.suppresslightkeeping",
        // the options RemixConfig's own shortcuts set (SetRaytracing, SetUpscaler, ...)
        "rtx.enableraytracing", "rtx.upscaler", "rtx.denoiser", "rtx.reflectionupscaler",
        "rtx.renderresolutionscale", "rtx.maxbounces", "rtx.volumetricenabled", "rtx.defaulttoadvancedui",
    };
    for (const char* prefix : kPrefixes)
        if (StartsWith(name, prefix)) return true;
    for (const char* allowed : kNames)
        if (name == allowed) return true;
    return false;
}

// The allowed options whose value is a list of texture or mesh hashes (fast_unordered_set and
// std::vector<XXH64_hash_t> in the runtime). The runtime reads each item with std::stoull, unguarded:
// an item that is not a hash would throw through the Remix API.
inline bool HashList(std::string_view key) {
    const std::string name = Normal(key);
    static constexpr const char* kNames[] = {
        "rtx.ignoretextures", "rtx.hideinstancetextures", "rtx.raytracedrendertargettextures",
        "rtx.opacitymicromapignoretextures", "rtx.postfx.motionblurmaskouttextures",
        "rtx.gmod.particletexturesforsession", "rtx.gmod.decaltexturesforsession",
        "rtx.gmod.legacyeffecttexturesforsession", "rtx.gmod.ignoredoutlinetextures",
        "rtx.gmod.importedmodelsmoothnormaltextures", "rtx.gmod.mmdalphatexturesforsession",
        "rtx.gmod.meshreplacementhashaliases",
    };
    for (const char* list : kNames)
        if (name == list) return true;
    return false;
}

// One line of plain text: no control character (a line break and a tab among them) and no quotation mark. The
// runtime keeps an option as one line of a settings file; no value the package sends needs any of these.
inline bool PlainLine(std::string_view text) {
    for (char c : text) {
        const auto byte = static_cast<unsigned char>(c);
        if (byte < 0x20 || byte == 0x7F || c == '"') return false;
    }
    return true;
}

// An option's name as the runtime writes it: letters, digits, dots and underscores.
inline bool PlainName(std::string_view key) {
    for (char c : key)
        if (!std::isalnum(static_cast<unsigned char>(c)) && c != '.' && c != '_') return false;
    return true;
}

inline std::string_view Trimmed(std::string_view text) {
    auto space = [](char c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; };
    while (!text.empty() && space(text.front())) text.remove_prefix(1);
    while (!text.empty() && space(text.back())) text.remove_suffix(1);
    return text;
}

// 1 to 16 hex digits after an optional 0x.
inline bool Hash(std::string_view text) {
    if (text.size() >= 2 && text[0] == '0' && (text[1] == 'x' || text[1] == 'X')) text.remove_prefix(2);
    if (text.empty() || text.size() > 16) return false;
    for (char c : text)
        if (!std::isxdigit(static_cast<unsigned char>(c))) return false;
    return true;
}

// A decimal number of at most 32 characters: an optional sign, digits and at most one point.
inline bool Number(std::string_view text) {
    if (!text.empty() && (text.front() == '-' || text.front() == '+')) text.remove_prefix(1);
    if (text.size() > 32) return false;
    bool digit = false, point = false;
    for (char c : text) {
        if (c >= '0' && c <= '9') digit = true;
        else if (c == '.' && !point) point = true;
        else return false;
    }
    return digit;
}

// Whether `good` accepts every item of a list. White space around an item and empty items are fine, as the
// runtime skips them.
template <class Good>
inline bool EveryItem(std::string_view list, char separator, Good good) {
    for (;;) {
        const size_t end = list.find(separator);
        const std::string_view item = Trimmed(list.substr(0, end));
        if (!item.empty() && !good(item)) return false;
        if (end == std::string_view::npos) return true;
        list.remove_prefix(end + 1);
    }
}

// Comma-separated hashes, each, to take it out of a lower layer's list, with an optional leading '-' (the
// runtime's HashSetLayer).
inline bool HashListValue(std::string_view value) {
    return EveryItem(value, ',', [](std::string_view item) {
        if (item.front() == '-') item.remove_prefix(1);
        return Hash(item);
    });
}

// The two parts of an item at its first `separator`; false without one.
inline bool Halves(std::string_view item, char separator, std::string_view& left, std::string_view& right) {
    const size_t at = item.find(separator);
    if (at == std::string_view::npos) return false;
    left = Trimmed(item.substr(0, at));
    right = Trimmed(item.substr(at + 1));
    return true;
}

// rtx.legacyEmissiveColorsString: "HASH:r,g,b" for each texture, separated by ';'.
inline bool EmissiveColorsValue(std::string_view value) {
    return EveryItem(value, ';', [](std::string_view item) {
        std::string_view hash, rgb, r, gb, g, b;
        return Halves(item, ':', hash, rgb) && Halves(rgb, ',', r, gb) && Halves(gb, ',', g, b) && Hash(hash) &&
               Number(r) && Number(g) && Number(b);
    });
}

// rtx.legacyEmissiveIntensitiesString: "HASH:intensity" for each texture, separated by ','.
inline bool EmissiveIntensitiesValue(std::string_view value) {
    return EveryItem(value, ',', [](std::string_view item) {
        std::string_view hash, intensity;
        return Halves(item, ':', hash, intensity) && Hash(hash) && Number(intensity);
    });
}

// rtx.gmod.eyeWhiteAliases: "HASH=HASH" for each eye texture, separated by ','.
inline bool HashPairsValue(std::string_view value) {
    return EveryItem(value, ',', [](std::string_view item) {
        std::string_view proxy, original;
        return Halves(item, '=', proxy, original) && Hash(proxy) && Hash(original);
    });
}

// rtx.gmod.water.kinds: "KIND X Y Z X0 Y0 X1 Y1", eight numbers for each body of water, separated by ';', or "none".
inline bool WaterKindsValue(std::string_view value) {
    if (Trimmed(value) == "none") return true;
    return EveryItem(value, ';', [](std::string_view item) {
        size_t numbers = 0;
        return EveryItem(item, ' ', [&numbers](std::string_view part) { return ++numbers <= 8 && Number(part); }) &&
               numbers == 8;
    });
}

// The rule of an allowed option whose value is text, or nullptr for every other option (a switch, a number, a
// vector or a hash list, which the runtime parses into its own type). An option of text without a rule here must
// not be allowed: the regression holds the runtime's whole list against this.
using ValueRule = bool (*)(std::string_view);
inline ValueRule TextRule(std::string_view key) {
    const std::string name = Normal(key);
    if (name == "rtx.legacyemissivecolorsstring") return EmissiveColorsValue;
    if (name == "rtx.legacyemissiveintensitiesstring") return EmissiveIntensitiesValue;
    if (name == "rtx.gmod.eyewhitealiases") return HashPairsValue;
    if (name == "rtx.gmod.water.kinds") return WaterKindsValue;
    return nullptr;
}

inline bool Refuse(std::string* reason, const char* why) {
    if (reason) *reason = why;
    return false;
}

// Whether Lua may set `key` to `value`; `reason` says why not.
inline bool LuaMaySet(std::string_view key, std::string_view value, std::string* reason = nullptr) {
    if (key.empty() || key.size() > MaxKey) return Refuse(reason, "the option name is empty or longer than 256 bytes");
    if (Refused(key)) return Refuse(reason, "Lua may not set this option");
    if (!Allowed(key)) return Refuse(reason, "the RTX package's Lua does not set this option");
    if (!PlainName(key)) return Refuse(reason, "the option name holds a character no option name has");
    if (value.size() > MaxValue) return Refuse(reason, "the value is longer than 1 MiB");
    // The FSR quality selector offers five standard tiers, from Ultra Performance to Native AA.
    if (Normal(key) == "rtx.fsr.preset" && (value.size() != 1 || value[0] < '0' || value[0] > '4'))
        return Refuse(reason, "choose one of the five FSR quality levels");
    // A hash list is only hashes, commas and white space (below), and the runtime writes it anew from the hashes.
    if (!HashList(key) && !PlainLine(value))
        return Refuse(reason, "the value holds a line break, another control character or a quotation mark");
    if (LuaPathPolicy::AbsolutePathValue(value))
        return Refuse(reason, "the value names a drive, a root, a network path or a parent folder");
    if (HashList(key) && !HashListValue(value)) return Refuse(reason, "the value is not a list of hashes");
    if (const auto rule = TextRule(key); rule && !rule(value))
        return Refuse(reason, "the value does not have the form this option takes");
    return true;
}

}  // namespace RemixOptionPolicy
