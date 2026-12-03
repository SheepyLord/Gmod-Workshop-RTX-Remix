# Shipped debug client

The editable client is checkout/tools/rtxdebug_client.py. The client-layout.patch and its complete current files in checkout/tools record the Python-only change. Applying the patch in reverse to those two files reconstructs the hashes recorded in the historical provenance.json. The native build input is recorded separately.

The client accepts the installation-root gmod_win64.exe and bin/win64/gmod.exe. It checks the Valve001 window and requested root and PID, rechecks their binding before writing a request and checks the window PID before each send. Replies must match the selected process and request.

tests/previous contains the exact three GPL Lua adapter/autorun files from revision 48248fff7f5321bb73bc95387eae52a1df8b208f. Their text suffix keeps the source fixtures out of the game's autorun list. The mixed-version LuaJIT harness executes them in synthetic realms.

