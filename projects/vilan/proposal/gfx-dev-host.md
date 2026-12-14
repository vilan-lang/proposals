# A JavaScript dev host for GPU-drawn apps

Status: RULED 2026-12-14. The owner accepted all twelve recommendations of
section 10 ("Recs accepted"); they are rulings R1 to R12 by question number.
R1 is conditional as written: the addon if the spike holds, the separate
process otherwise. Tracker F197. Written at the owner's word ("Spike and
paper") after his question of the same day: how far are we from JavaScript
support for desktop rendering, so that hot swap, a debugger and the other
tools of the dev loop exist for a GPU app. Section 3.5 (the loop)
waits on a spike that is running on branch `gfx-node-spike` (`spike/gfx-node/`,
not for merge); everything else is written from the source as of next
@dafe8f7b. Section 10 lists the decisions in the order they were asked, each
with the answer that was accepted. No slice starts before the spike reports.

## 0. The answer up front

Load the GPU crate into node. The same Rust crate that a native build links
(`vilan-rt-gfx`: windows, the renderer, text, layout, the element tree,
accessibility) is built a second time as an N-API addon, one prebuilt binary
per platform, shipped with the toolchain. Where the JavaScript backend refuses
`std::gfx` today it emits calls into that addon. A GPU app then runs under
node, and everything node already has works for it: `vilan run --watch`,
`--inspect` with breakpoints in `.vl` files, source maps, the debug adapter.

This is one implementation with two hosts, which the tree already does once:
`std::image` is one Rust decoder, linked natively and compiled to wasm for the
JavaScript build. A window and a GPU cannot be reached from wasm inside node,
so here the second host is an addon instead.

What it is not: a second renderer, a second layout engine, or a port of
`std::ui` to the DOM. The pixels are drawn by the same code in both builds.
That is the property that makes "it worked in the dev loop" mean something for
the native build.

The one thing not known is whether node's loop and the window system's loop
can share the main thread well enough (section 3.5). If they cannot, the
fallback is the same crate as a separate host process that node talks to.

## 1. What a dev loop needs

Four things, in the order they are worth having:

1. **A fast round.** Save, see it. Today each change to a GPU app is a cargo
   build of the emitted Rust. A JavaScript round is the emit alone, and node
   starts at once. (To be measured on a `std::ui` example in S4, not assumed.)
2. **A debugger on the source.** Breakpoints, stepping and values in `.vl`
   files. The JavaScript build has this today for every node program
   (`--inspect`, source maps, the debug adapter in the editor). The native
   build has a native debugger on the built binary.
3. **The window surviving a change.** Restarting the process closes and
   reopens the window. Keeping it, and then keeping the program's state, is
   what "hot swap" means for a desktop app.
4. **The same behaviour as the shipped build.** A dev host that lays out or
   draws differently teaches the wrong things. This is a gate, not a feature
   (section 5).

The first two arrive the moment a GPU app runs under node at all. The third is
new work in stages (section 4). The fourth is what the design is shaped by.

## 2. Where it stands

- native-objective.md S7 ruled: JavaScript is the dev backend (`--watch`, hot
  swap), native is the release build. It was written for servers, where both
  backends build the same program.
- A program that reaches `std::gfx`, `std::ui` or `std::window` is refused by
  the JavaScript backend by name (the transformer's native-only table, keyed
  by the `__gfx_`, `__ui_` and `__window_` prefixes). So a GPU app has no dev
  backend.
- For a package that declares `backend = "rust"` (F190), `vilan run --watch`
  and `--inspect` are refused, naming the key.
- The JavaScript dev loop restarts a node process on every save. Swapping code
  in place exists for browser legs only; its runtime (`std::web::dev`: the
  stash, the teardown registry) is written against the page.
- `std::gfx` is already fenced `[platform("@process")]`, so node qualifies as a
  platform. The refusal is at emission and nowhere else.

## 3. One crate, two hosts

### 3.1 The boundary

std reaches the GPU crate through about a hundred host functions: 37
`__gfx_*`, 60 `__ui_*` (in `std::ui` and its kit's text editing), 2
`__window_*`. What crosses:

- numbers, booleans, strings and bytes;
- five opaque host values (`Node`, `TextLayout`, `Texture`, `Path`,
  `PathBuilder`) and a window as its id;
- a handful of closures the host calls back (`gfx_on_frame`, `gfx_on_event`
  and the element callbacks);
- two async functions (`gfx_open`, `gfx_clipboard_text`).

Events are not pushed as values. The host calls a closure and the closure
reads the current event through accessors (`gfx_event_next`,
`gfx_event_number`, ...). Many accessors take a `which` index instead of
returning a record. That shape was chosen so the native emitter needs no
record types at the boundary, and it is exactly the shape an addon exports
without ceremony: every function is a flat call with scalar arguments.

`__window_*` (the webview shell) is out of scope here and stays native-only
(Q10).

### 3.2 What is tied to the native runtime

Of the crate's source, only `src/host/` names `vilan-rt` (nine files, about
6,600 lines with their tests). The element tree, layout, input mapping,
accessibility tree, text, the atlas, paths, the scene and the renderer do not.

`src/host/` is two things mixed:

- **the host proper**: windows and their sources, the event queue, frames on
  demand, the resize handled in step, the report (`VILAN_GFX_REPORT`), the
  clipboard, the accessibility adapter. None of this depends on who the
  program is;
- **the program's side**: the runtime's value types at each function's edge
  (its strings, lists, closures, `Result`), and who runs a turn of the program
  (the hosted executor of `vilan-rt`, R8 of native-ui.md).

The first slice separates them: the host proper behind a small interface with
two things to supply, how to call a callback and how to run the program until
it is idle. The native build supplies `vilan-rt`'s; the addon supplies node's.
The exit test is that the native build does not change: every golden image
byte for byte, the GPU leg green, the hardware report unchanged.

### 3.3 The addon

A new crate beside the others (`vilan-rt-gfx-node`), built with cargo as a
`cdylib` against N-API, exporting one function per host function under the
same name. Its body per function is the marshalling and one call into the host
proper. The five host values cross as N-API externals; closures as references
that the addon calls on the main thread.

N-API is ABI-stable across node versions, so there is one binary per operating
system and architecture, not one per node release. The release workflow
already builds the toolchain for five platforms; the addon is a sixth artifact
of each of those builds.

Not `node-gyp` (the owner's first suggestion, and the right family): it
compiles C++ on the developer's machine at install time, which needs a C++
toolchain and Python there, and it would put a C++ shim over a Rust crate. An
addon built from Rust on our build machines asks nothing of the developer's.
A consequence worth naming: with the dev host, writing a GPU app needs node
and the toolchain, where today it needs cargo and a platform linker as well.

### 3.4 What the JavaScript backend emits

Each `__gfx_*` and `__ui_*` extern becomes a runtime helper, like every other
host function of std in a JavaScript build, whose body forwards to the addon's
export of the same name. The addon is loaded once, by path, from beside the
toolchain. The native-only table keeps `__window_*`, and its refusal for the
other two changes from "only the native backend builds this" to naming the
addon when it is missing (an unsupported platform, a toolchain installed
without it).

The emitted `main` of a GPU program under node needs the same three things the
native one does: install the host before anything opens a window, run the
program inside the host's loop, and end when the last window closes. How that
is spelled depends on section 3.5.

### 3.5 The loop (PENDING THE SPIKE)

Today the window system's loop owns the main thread for good and runs the
program in turns inside it. That gives the three properties native-ui.md R8
was ruled for: an idle program costs no CPU; a resize is recorded, the program
runs and the frame is presented inside the one handler, so a resized window
never shows a stale frame; nothing crosses threads but a wake.

Under node the main thread is node's. The candidates:

- **A. JavaScript pumps** the window system's loop from a timer. Simple, and
  how existing window bindings for node work. An idle window costs the polling
  rate.
- **B. node's loop pumps it** through handles of the addon's own on that loop,
  woken by the display connection where the platform has one to watch.
- **C. The window system's loop is primary** and runs node's from inside it.
  Likely not open to a plain addon.
- **D. A separate host process.** No shared thread at all, and the window
  survives a restart of the program for free. The cost is that the hundred
  host calls stop being calls: text measurement and every layout query
  becomes a round trip.

What the spike has to show for the chosen one: JavaScript stays responsive
with a window open; events reach callbacks promptly; the idle cost; frame
pacing under animation; a resize without stale frames; when promise
continuations run relative to the frame; that a breakpoint freezes the window
and it recovers; that the process exits with the last window. It runs on Linux
under a virtual display here, is answered from the window library's source for
macOS, and comes with a kit for the owner to run on Windows, where the modal
resize loop is the hard case.

This section is rewritten when the spike reports.

## 4. The dev loop, in stages

1. **Restart on save.** `vilan run --watch` as it is for any node program: a
   change rebuilds the bundle and restarts the process. The window closes and
   reopens. With one addition it is already pleasant: the host remembers each
   window's place and size across the restart, so the window comes back where
   it was.
2. **The window survives.** The process stays; the program's module is loaded
   again in it; the addon keeps the windows and hands them to the new program
   when it asks to open them. The element tree is rebuilt, the window does not
   blink.
3. **State survives.** The page's hot swap for a GPU app: a value is stashed
   under a key before the swap and taken back after it, and cleanups
   registered for the swap run first, which is what `std::web::dev` gives the
   page today. `std::ui` needs its own teardown and remount for this; the
   stash can be shared.

Stage 1 comes with the first build. Stages 2 and 3 are their own slices with
their own exit tests, and 3 wants a short paper of its own once 2 has taught
us what a module reload does to live closures the host still holds.

A breakpoint stops the thread that owns the window, so the window is frozen
while the program is paused, as with any single-threaded UI under a debugger.
Candidate D would not have this property; it is the one thing it does better.

## 5. Parity

The dev host is worth having only if a program that works on it works
natively. Three things keep that true:

- **One renderer, one layout, one tree.** By construction (section 0).
- **The language's own differential.** The two backends already run the same
  programs to the same output under a gate (`native_differential`); numbers,
  strings indexed in UTF-16 units, ordering.
- **A parity leg for the host itself.** Five of the seven `std::ui` examples
  have a mode that drives the tree without a window and prints what it
  measured (S3 gives the other two one); each runs on both hosts and the
  outputs must be equal. The offscreen golden images are
  rendered through the addon as well and must match the native bytes.

What can still differ, and so gets a pin each: text offsets crossing the
boundary (a JavaScript string is UTF-16 and the crate's text is UTF-8, so
every caret and selection index is converted twice); the order of async work
around a frame (the hosted executor's turn against node's microtasks, section
3.5's requirement); bytes (a view over node's memory against the runtime's
own); and time (frame timestamps).

Speed is not parity. `std::ui`'s own code runs as JavaScript on the dev host
and as Rust natively; frame times on the dev host say nothing about the
shipped app and the docs should say so.

## 6. Shipping

- The addon is built by the release workflow for each platform it already
  builds (two Linux, two macOS, one Windows), and installed beside the
  toolchain binaries by the installer and by `vilan upgrade`.
- One catch on Linux: the toolchain's own Linux binaries are built against
  musl so they run anywhere, and an addon has to match the C library of the
  `node` that loads it, which is glibc on nearly every desktop. So the Linux
  addon is a separate glibc build with a stated minimum version, and a node
  built against musl is refused with a message.
- Its dependencies join the notices gate of the GPU crate (the addon adds the
  N-API binding crates to that lockfile).
- A source build of the toolchain builds the addon with one more cargo
  command; `scripts/ci-local.sh gfx` grows the addon's build and the parity
  leg.
- The GPU crate's build is the slowest thing in CI today. Building it a second
  time as a `cdylib` shares its dependencies' compilation with the first.

## 7. What I rejected

- **The browser through wasm as the dev loop** (native-ui.md P6). It would
  give the browser's tools and the existing hot swap for nothing. But a
  desktop program reads files, opens a database and listens on sockets, and
  none of that runs in a page. P6 stays what it was: a shipping target with
  its own paper.
- **A JavaScript reimplementation of the host** (canvas, or the DOM). Two
  renderers that must agree forever.
- **Only making the native round faster.** Worth doing for its own sake, but
  it yields no hot swap and no source-level debugger.
- **The separate process first.** It is the fallback, because it turns a
  hundred calls into messages and adds a protocol to version. If the spike
  shows the shared thread is not workable on one platform, it becomes the
  answer for all of them: two dev hosts would be worse than either.

## 8. Slices and exit tests

| Slice | What | Exit test |
|---|---|---|
| S0 | The spike | Section 3.5 rewritten with numbers; Q1 answerable |
| S1 | Split `src/host/`: the host proper behind the two-function interface | Native unchanged: goldens byte for byte, the GPU leg green, no new dependency |
| S2 | The addon, `__gfx_*` first | `examples/gfx` runs under node in a window on the virtual display; offscreen goldens equal the native bytes |
| S3 | `__ui_*` through the addon; a windowless mode for the two `std::ui` examples without one | Every `std::ui` example's windowless mode prints the same on both hosts |
| S4 | The compiler and the CLI: emission, the refusals, which command picks the dev host (Q3), restart on save with the window's place kept, docs | `vilan run --watch` and `--inspect` on `examples/ui-counter`; a breakpoint in a `.vl` file is hit, by a pin |
| S5 | CI and release: the parity leg required, the addon built and installed per platform, notices | A released toolchain runs a GPU app under `--watch` on Linux, Windows and macOS with no compiler installed |
| S6 | The window survives a reload | The window's id and its native handle are the same before and after a save, by a pin |
| S7 | State survives (its own short paper first) | A counter keeps its count across an edit to its label |

S1 is the only slice that touches code a shipped app runs. S2 and S3 can be
one lane after it. S6 and S7 are independent of S5.

## 9. What I am least sure of

- **The loop**, on Windows and macOS. Section 3.5. It is the reason the spike
  comes first.
- **Microtasks.** Native runs the program to idle inside a turn and then
  presents. Node drains promise continuations at points the addon does not
  fully control. A program whose frame depends on an `await` inside an event
  handler could present one frame late on the dev host and not natively.
- **Accessibility under node.** The adapter is the same code, but whether the
  system's accessibility API accepts a tree from a process named `node` the
  same way on each platform is untested.
- **How much of `src/host/` is really separable.** Read, not yet tried. The
  spike's stretch goal draws through the real crate from node and lists what
  it had to reach around.
- **deno and bun.** Both are in the `@process` family and both say they load
  N-API addons. Not verified; v1 is node only (Q11).

## 10. Decisions (ALL RULED as recommended, 2026-12-14)

Each question with the recommendation the owner accepted; Qn is ruling Rn.

- **Q1. Addon in the node process, or a separate host process?** Rec: the
  addon, if the spike shows a shared thread that holds the requirements of
  section 3.5 on Linux and gives no reason to doubt Windows; otherwise the
  separate process on every platform.
- **Q2. How the addon is built.** Rec: from Rust against N-API, prebuilt by
  the release workflow, one per platform. Not `node-gyp`.
- **Q3. Which commands use the dev host for a package that declares
  `backend = "rust"`?** Rec: `vilan run --watch` and `vilan run --inspect`,
  the two that are refused for it today, so no command changes meaning. Plain
  `vilan run .` and `vilan build .` stay native. `--backend js` on any command
  asks for the dev host by name. The alternative is a second manifest key
  (`dev-backend`), which I would add only if someone wants the opposite
  default. WITH IT, the owner's note at the ruling: a command that runs on a
  backend other than the one the package or the flag named must SAY so, as an
  info line and not silently ("`--watch` runs on the JavaScript dev host; this
  package's backend is `rust`"), and the same for `--inspect`. That line is
  part of S4, and the wider rule it is an instance of is tracker N216 (what
  the CLI says while it works).
- **Q4. Is a GPU app on node a dev tool only, or something to ship?** Rec: dev
  only in v1. `vilan build --backend js` of a GPU program is refused, saying
  that the JavaScript build of a GPU app is the dev host and `vilan run` uses
  it; the bundle would name an addon by a path on the developer's machine.
- **Q5. How far hot swap goes in the first build.** Rec: stage 1 (restart on
  save, window's place kept) ships with S4; stages 2 and 3 are S6 and S7.
- **Q6. Accessibility on the dev host.** Rec: on, as natively (F178's ruling:
  always on). A dev host that hides accessibility bugs is worse than none.
- **Q7. The parity leg.** Rec: required on Linux from S3 on; Windows and macOS
  join when the release builds the addon for them (S5).
- **Q8. The new dependencies.** Rec: accept the N-API binding crates, pinned,
  in the GPU crate family's notices gate; named in the paper's next revision
  with their licences once the spike has chosen between them.
- **Q9. Which node versions.** Rec: the toolchain's existing floor, stated as
  an N-API version in the addon and checked at load with a message that names
  both.
- **Q10. `std::window` (the webview shell) on the dev host.** Rec: no. It
  stays native-only; a webview app's page already has the browser's dev loop.
- **Q11. deno and bun.** Rec: node only in v1; a GPU program run on the other
  two is refused by name.
- **Q12. Where this sits against the native objective's S7.** Rec: S7 stands
  and now covers GPU apps too: JavaScript is the dev backend, native is the
  release build, and CI runs both.
