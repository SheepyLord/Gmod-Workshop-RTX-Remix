# Packed server Lua compile bridge

The exact reviewed transport bootstrap captures this wrapper while GMod's own
client libraries initialize. The native module supplies a digest check for
package-pinned stock Lua and a reference to the later filtered server view.
Official stock bytes compile into the real realm so GMod can initialize its
libraries. Other unpacked server code compiles into the view. If that view is
not ready, the native callback requests a disconnect before the chunk runs.

The wrapper is installed only around the exact transport bootstrap; the real
global `CompileString` is restored immediately afterward. The transport keeps
its captured reference for later packed files. See the server-invisible report
for the tested source hash, server behavior and limits.
