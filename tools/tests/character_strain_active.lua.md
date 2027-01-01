# character_strain_active.lua

Run through [test_character_strain.py](test_character_strain.py.md). The first argument is the
active Lua harness and the second is the Hotloader Lua directory. The harness supplies the generated
carrier, mock server and real gesture code. Both sides run at 50 and 100 simulation steps per second.
A deviated wrist gets a limited return toward the forearm during the brow gesture and its lowering.
A hand at rest, a custom stop, a frozen hand and the opposite arm keep their ownership.
An opposite arm that braces during the gesture, and one too hurt for it, never count as the hand at the brow.
The script writes no files or settings outside the mock. It prints `PASS brow_wrist` on success and
raises a Lua error on a failed assertion.
