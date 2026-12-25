# workshop.lua

The Model Hotloader loads this file in both realms. It discovers model packages in mounted
add-ons, checks their manifests and installed files, and queues missing or updated files for
the native transfer and model check. The client labels subscribed models, remembers deletions
and updates its library. Dedicated servers also install packages. A listen server shares the
host's cache.

The first Workshop listing of an unchanged single-player inventory shares the scan's four
millisecond budget. The existing delayed refresh starts this listing. The Think hook gives it
priority over further checks, then updates both libraries together. An intervening edit,
deletion, package change or install discards the staged rows and uses a fresh listing.
A single file read or decode can exceed the budget.

A texture used by several models needs one check of its size and time within a single scan step.
No filesystem result survives a yield. Installed models already check the sizes of both required
files. A clean scan avoids writing the state file again. Changes to the loader journal, pending
saves, failed writes, missing state and removed records still cause a write.

Inputs include the mounted package manifests in `data_static/mmdhl/packages`, their compressed
files and the local cache. This module writes verified files, settings and the installation
records under `data/mmd_hotloader`, reports errors to the game and coordinates client and host
through the add-on's network messages. It has no standalone command or exit status.

## Packets stored in Workshop enhancement archives

After the add-on's own lookup and the `GAME` lookup both miss a packet, the installer
can use `nlengineguard.ReadPackedV1`. It probes by the expected digest and packed size
before opening a native transfer. Each returned string advances the offset by the number
of bytes actually read, up to 48 KiB. A missing or malformed response ends the job and
cancels its outstanding transfers. A loose packet with the wrong size still fails.

The small `data_static/mmdhl/packages` manifests and pack ownership records continue through
the ordinary discovery path. The native installer still verifies and decodes each file,
checks the model as a whole, and keeps the working cache needed for play. Older loaders and
ordinary mounted add-ons continue to use the original loose-file path.
