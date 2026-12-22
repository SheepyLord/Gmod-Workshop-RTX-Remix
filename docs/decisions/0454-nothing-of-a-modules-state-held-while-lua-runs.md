# 0454. Nothing of a module's state is held while Lua runs, and options take text in one form

- **Status** Accepted 2026-12-21, in the round the user asked for that day ("Review and merge all items, and also review
  the repo's current state"). Six findings of that review; a second reader confirmed each of them.
- **Scope** Package only. The RTX fixes' client module (its twenty-sixth native patch, both builds), the debug module (its
  second patch, 0.2.3, both builds), the Model Hotloader's natives, the RTX client module and the companion's loader
  notice; `tools/check_repo.py`; documents. No loader change. The runtime's side is
  [ADR 0455](0455-a-mods-files-name-no-other-computer.md).
- **Amends** [ADR 0234](0234-what-a-server-a-workshop-item-and-lua-may-reach.md) (what `RemixConfig` takes) and
  [ADR 0394](0394-loader-updates-install-by-default.md), decision 3 (what counts as the player's choice).
- **Report** [security-fixes-report.md](../handover/security-fixes-report.md).

## Context

- **Options.** Since ADR 0234, `RemixConfig` sets only the options the package's own Lua sets. The name was checked. An
  allowed option whose value is text took any text, and the runtime keeps an option as one line of a settings file.
- **Native functions.** Lua can run in the middle of a native function that only builds an answer:
  - Pushing a string, a table, a vector or a C function can take a step of Lua's garbage collector, and finalizers are Lua
    functions. In the game's LuaJIT an error in a finalizer goes on to whoever pushed.
  - Reading a table with `GetTable` or `GetField` can call a metamethod.
  - The first use of a material after a load, and each bind of it, call its proxies, which `matproxy.Add` makes Lua
    functions.

  Several functions held a pointer into their module's state over such a call: the loaded map, a list of overrides, the
  texture tracker's cache, the character being drawn. Lua that takes that state away in between leaves the function with
  freed memory. The least it does is end the game.
- **Lua errors.** Our natives are compiled with `/EHsc`. A Lua error passes a C++ frame without running its destructors,
  and `catch (...)` does not see it. A lock or a share held in that frame is then never released.
- **The choices about loader updates** live in one file. A file that was there but could not be read or understood counted
  as the default, which installs updates by itself.
- **Account ids.** Three Steam account ids of the maintainers' computer stood in the research notes and two reports, most
  of them as bare numbers. AGENTS.md's rule 10 keeps account names out of tracked files, and an id opens a public profile.

## Decision

1. **A Remix option takes text from Lua only as one plain line, in the form its reader knows.** No control character, no
   quotation mark. Each allowed option of text has its own form (hash and colour, hash and number, pairs of hashes). A
   hash list may still hold tabs and line ends between its hashes: it holds nothing else, and the runtime writes it anew
   from the hashes. `RemixConfig`'s three shortcuts ask the same policy. The regression holds the runtime's whole list of
   options against this, so an option of text cannot be allowed without a form.
2. **A native function holds nothing of its module's state over a call that may run Lua.** In this order:
   1. Read the arguments, copy what the answer needs, then push. Never push while a lock is held.
   2. Read plain tables with raw reads.
   3. Where copying costs too much, take a share, in a frame that no Lua error passes: the answer is built in a protected
      call, and the error is raised again once the share is released (`RTXMapReader`).
   4. Where a draw or a scan is under way, what is taken away meanwhile is kept, and freed when the outermost one ends
      (`DrawScope` in the Model Hotloader, `CacheWalks` in the texture tracker).
3. **A choices file that does not say what the player chose is no consent.** The defaults hold only when there is no file.
   Otherwise nothing installs by itself, and the main menu's box offers **Install**. A file that cannot be read stays as it
   is. One that was read and is not in our format gives way to the player's next choice.
4. **No tracked text names a Steam account.** `check_repo.py` finds the forms Steam writes an id in, outside test folders,
   and the ids of the accounts that signed in on the computer it runs on, in any form. It gives file and line, never the id.

## Alternatives

- **A shared pointer alone** for the map. A Lua error on the way out would skip its release. The test with such a build kept
  the whole map in memory after each error.
- **Building the natives with `/EHa`**, so that a Lua error runs destructors. It changes the code of the whole module and
  does not reach the SDK's libraries.
- **Refusing to write over any choices file that is not understood.** The tick box could then not keep a choice until
  someone deletes the file by hand.
- **A recorded number of drive paths for each file**, so that new ones fail the check. About 170 files hold old ones, and
  the record would need care at every cleanup. The two new ones are placeholders now.

## Consequences

- Every value the package's map configs and content profiles set is checked against the policy in the gate. An add-on that
  sends a value out of its form gets `false`, and the console says why.
- An answer of `RTXMapReader` costs one protected call more. Its errors read as before.
- New native functions follow decision 2. `test_lua_safety.py` checks it for the ones named here, and the Lua stand-in it
  uses can run any code at each call that may collect.
- The text on GitHub's package workflow now says that three files come from `packages/` as they are: a loader release's two
  DLLs (ADR 0323) and RTX IO 7's library (ADR 0423).
- The repository's history still holds the account ids. Whether to rewrite it is the owner's decision.
