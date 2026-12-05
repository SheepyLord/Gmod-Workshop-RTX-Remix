# cl_41_rtx_store.lua

Client RTX material profile store, sync and edit requests. It announces backend activation with `AdvMat.RTX.Hello`
only to a server that pooled the editor's channel; HELLO zero withdraws the mode. The local `advmat_backend` choice
is no longer a userinfo value; this file's mode-change callback continues to send the existing HELLO protocol.

Loaded by the editor's client autorun. Inputs are local profiles, Remix capability and server replies. Side
effects are local profile/cache changes and explicit editor net requests. No standalone exit code.
