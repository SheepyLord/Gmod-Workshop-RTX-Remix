# enhanced_editor_panel.lua

Builds the third page in the RTX Remix tab's Sky and weather category from the [editor schema](enhanced_editor.lua.md).
The page follows the current sky and VR state and offers the desktop Enhanced switch. The native **Light and mist**
group holds twelve style controls. **Mist** comes first and shares its setting with the Sky page. **Mist on the map**
offers Enhanced mist, nearby Remix fog and Off. Off leaves the sky's haze visible at the chosen strength.
Eight collapsible groups hold 46 look controls, each with a label and wrapped help.
Groups build on first expansion. The inline colour mixers are four native font lines tall, and the companion's panel
helper moves long translated labels above controls. The page hides the padded rows around the Standard notice and
switch, then lays out the form and its parent. The spawn menu supplies the width and scrolling.

The visibility slider shows metres throughout. Its first tenth covers 0–50 m and the remainder is logarithmic
to 50,000 m. Haze density runs from 0 to 100 with just over half the track devoted to 0–10. Both number boxes
accept exact values in the displayed units. **Haze darkness** follows density and uses one linear slider from
0 to 3 in steps of 0.01. It scales all three absorption channels equally. **Haze colour** supplies the tint.
A colour can be picked visually or entered as three
normalised channels. Opening the page, expanding groups and reflecting changed convar values only update widgets.

**Preset weather** (named **Start from** until ADR 0333) offers the twelve weathers, four library looks, five reviewer
looks and the player's named looks. The twelve weathers are the Sky and weather page's **Weather**, one choice
([ADR 0333](../../../../docs/decisions/0333-the-weather-setting-and-the-editors-preset-weather-are-one-choice.md)): picking one
calls the autorun's `chooseWeather(name, true)`, which sets `nativeloader_weather` (or, for the weather the sky already
has, ends the player's own look the same way); the weather's look fills the controls, **My own look** turns off, and
the sky changes in the editor's two seconds. A look or a named look fills the controls as the player's own look, as
before. The box shows what the sky shows: the weather's name, "(leave to Remix)", **My own look**, or "My look
(name)" for a named look loaded or saved. **Reset to current weather** picks the current weather the same way. Save
as and Delete confirm replacement or removal of an existing named file. Copy writes one line to the clipboard.
Paste accepts text in a dialog and uses the file validator.

The client Lua include returns the page builder, called with the panel, the editor, the weather choices, the
weather's name, the VR test, the Enhanced setting and `chooseWeather`. The autorun supplies the live sky state.
There is no process exit code.
