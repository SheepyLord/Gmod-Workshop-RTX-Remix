# 0596. Explain a requested ReShade layer the game has never seen

Accepted for the 1.1.1 candidate, 25 December 2026.
Extends [ADR 0592](0592-reshade-startup-and-layer-observation.md).

## Evidence

The [follow-up on issue 57](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/57#issuecomment-8078245778)
confirms that a default-branch player had settings beside the executable, a Home binding and a
cached profile. On 1.1.0 there was still no ReShade log or named layer after repeated restarts.
The first-launch fix alone cannot explain that observation. A search override on 1.1.0 and a
deliberate Vulkan disable filter both reproduced this combination in isolated tests.
The cause on the reporter's computer remains unconfirmed.

Khronos documents [layer search and filtering](https://github.com/KhronosGroup/Vulkan-Loader/blob/main/docs/LoaderLayerInterface.md#layer-filtering)
and the [elevated-process exception](https://github.com/KhronosGroup/Vulkan-Loader/blob/main/docs/LoaderLayerInterface.md#exception-for-elevated-privileges).
The Windows loader checks the current process's
[integrity level](https://github.com/KhronosGroup/Vulkan-Loader/blob/main/loader/loader_environment.c#L83-L101).

## Decision

When preparing ReShade, record three local facts in `activation.reshade`. They say whether
the process runs at high integrity, whether an inherited `VK_LAYER_PATH` was present and
whether a nonempty `VK_LOADER_LAYERS_DISABLE` filter was present. An unavailable integrity
query produces `null`. Never log the inherited paths or filter text in those fields.
The process token is opened for a read-only query and closed immediately.

`nativeloader_status` shows relevant hints only for a requested package layer that a fresh
matching session has never seen. A filter can apply to unrelated layers. Seeing a DLL cannot
prove an overlay is visible. Keep the game's hotkey and the user's Vulkan policy intact.
Do not elevate the game, register a layer system-wide or override a disable filter.
