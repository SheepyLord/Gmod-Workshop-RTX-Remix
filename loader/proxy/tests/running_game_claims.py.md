# running_game_claims.py

Exercises deployment while a synthetic launcher-route game denies new process-query handles. CTest supplies the host, proxy, launcher, and a scratch directory below the repository’s `out`. Use `ctest -R nl_running_game_claims --output-on-failure` in the Release build directory.

An empty DACL does not stop a token whose SeDebugPrivilege is enabled: Windows then grants any process access
whatever its DACL (GitHub's runner, an elevated administrator, inherits it enabled; the run of 2026-12-03 failed at the
fixture's own check). An elevated player's token holds the privilege disabled, and the loader never enables it. So the
script first disables SeDebugPrivilege in its own token, which needs no privilege; every process it starts afterwards,
the deploying hosts included, inherits that state. It prints one line,
`token: elevated=<yes|no>, SeDebugPrivilege <was enabled, disabled for this test and the processes it starts|not enabled>`.
If the fixture's check still opens the child, the failure names the token's elevation and enabled privileges.

Both fixture roots use a unique executable name. The test sets an empty DACL on its own already-running child, tries the same and another root, kills the child and checks the claim disappeared. A second child takes a loader-off route. The test also creates a false claim with that child’s actual PID and birth time but with the test process owning its mutex. The unknown process must defer writes. The claim is built in the loader's own form (a header with or without the
root folder's identity, then the root).

Review finding I-1: the same install under another spelling. A junction (`mklink /J`) to the first root and a `subst`
drive letter for it (the first free letter from Z down, removed afterwards) start the held game or the deployment;
each pairing must defer as "running from this folder", with the game unreadable (its claim) and, for the junction,
readable (its image's folder). The second root, a real other install, must still deploy beside each. The script removes the temporary installs and returns zero on success.
