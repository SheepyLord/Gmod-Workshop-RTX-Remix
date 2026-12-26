# cl_28_rtx_enhance.lua

The client loads this module with the Advanced Material Editor. It resolves mod-relative
texture paths and reads material definitions for the editor's preview and import tools.
Existing physical files take priority, including an empty file.
Check `file.Exists` before trusting `file.Size` because the public game can return zero
for a missing `BASE_PATH` file. For an absent DDS, the optional engine guard reader
can return the selected Workshop member's size, content digest and bounded byte ranges.
The same read budget and image checks apply. A digest change invalidates the cached preview.

A failed or unavailable read leaves the asset unavailable. Metadata and preview reads do
not extract the source into the mod directory. The user can explicitly import a texture
through the [native bridge](../../../source/rtx_bridge/README.md). As an in-game module
it has no command-line exit status.
