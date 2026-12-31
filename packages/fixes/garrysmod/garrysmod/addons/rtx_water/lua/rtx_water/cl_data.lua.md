# cl_data.lua

The water add-on loads this table before its client modules. It supplies material tags, texture CRCs,
transmission colours, distances in game units, indices of refraction and wave motion. The package
overrides the upstream presets for Clear spring, Lake and wave speeds. Keep each triplet of water
materials in `materials.usda` in sync. The water look tests check all eighteen tags.

The script registers `RTXWater_Data` in memory. It has no command, file writes or process exit code.
