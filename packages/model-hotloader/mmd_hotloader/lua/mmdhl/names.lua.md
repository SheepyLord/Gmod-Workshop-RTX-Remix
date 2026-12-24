# names.lua

The Model Hotloader client displays model, part and expression names in the chosen language.
The library keeps the author's name alongside a translation. The English name in a model's terms
file applies only when translation is allowed, the chosen language is English and the displayed
name contains non-ASCII characters. Listing the other rows leaves the terms files alone.

The file runs as part of the add-on. Inputs include the language, the player's translation
settings and the per-model choices. A background queue requests eligible translations from
Google Translate and saves the results in the local data folder. Changing consent removes
outstanding requests for that model. There are no command-line arguments or exit code.
