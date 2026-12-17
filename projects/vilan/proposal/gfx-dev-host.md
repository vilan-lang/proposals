# A JavaScript dev host for GPU-drawn apps

Status: RULED 2026-12-14. The owner accepted all twelve recommendations of
section 10 ("Recs accepted"); they are rulings R1 to R12 by question number.
R1 was conditional and is FINAL since 2026-12-17: the addon. Tracker F197. Written at the owner's word ("Spike and
paper") after his question of the same day: how far are we from JavaScript
support for desktop rendering, so that hot swap, a debugger and the other
tools of the dev loop exist for a GPU app. Section 3.5 (the loop) is written from a spike, branch `gfx-node-spike`
@75172990 (`spike/gfx-node/`, not for merge), run on Linux under a virtual
display and on the owner's Windows machine. Everything else is
written from the source as of next @dafe8f7b. Section 10 lists the decisions in
the order they were asked, each with the answer that was accepted. S1 (the
host split) is needed by either design and starts once the window options
(tracker F198) have landed in the same files; it is done, and S2 has started.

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

The one thing that was not known was whether node's loop and the window
system's loop can share the main thread. The spike says yes on Linux, with
every requirement met and an idle window costing nothing (section 3.5). Windows
is read from the window library's source and waits for a run on real hardware.
If that run fails, the fallback is the same crate as a separate host process
that node talks to.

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

### 3.5 The loop (from the spike; run on Linux and Windows, not on macOS)

Today the window system's loop owns the main thread for good and runs the
program in turns inside it. That gives the three properties native-ui.md R8
was ruled for: an idle program costs no CPU; a resize is recorded, the program
runs and the frame is presented inside the one handler, so a resized window
never shows a stale frame; nothing crosses threads but a wake.

Under node the main thread is node's. The spike built three designs as an
addon in a stock node (24.2, unpatched, nothing embedded) and measured each
under a virtual display with software Vulkan, twice, on a loaded machine (so
the wall-clock figures are noisy; the CPU figures and the counts are firm):

- **A. JavaScript pumps** the window system's loop from a timer.
- **B. node's loop pumps it**: the addon puts its own handles on node's loop
  (a poll on the display connection's descriptor, a prepare handle for what
  the libraries read behind it, a timer for deadlines) and calls into
  JavaScript through a callback scope.
- **C. The window system's loop on top**, running node's loop from inside it.

| Requirement | A | B | C |
|---|---|---|---|
| JavaScript stays responsive (a 10 ms timer; a TCP echo) | late by 0.35 ms; 0.5 ms | late by 0.14 ms; 0.54 ms | timers fire, but no promise continuation ever runs |
| A click reaches its callback, which draws and presents | 1.4 to 2.0 ms median | 0.41 ms median, 1.0 ms at the 95th percentile | not measured |
| Idle CPU over 30 s | 1.2 % (it polls: 7,272 pumps) | 0.00 % (one pump, no wakes) | 0.00 % |
| A 60 Hz animation, 5 s | 17.3 ms median | 16.5 ms median, 18 ms at the 95th percentile | not paced |
| Resize with the animation running | 10 of 10 drawn inside the handler, none at a stale size | the same; the new-size frame 5 to 11 ms after the request | not run |
| Promise continuations run before the frame is presented | never (they run after the pump returns) | always (2,457 of 2,457) | never |
| A breakpoint held 1.5 s, then resumed | recovers | recovers (62 frames in the next second; a click made during the pause is delivered) | not run |
| Closing the last window ends node; a throw is a node error | yes; exit 1 with the stack | yes; exit 1 with the stack at the throw | returns |

**B is the design.** It is the only one that meets all eight, it is the
fastest path from an event to a callback, and an idle window is completely
quiet. A works but polls, and it cannot run promise continuations before the
frame, which is the parity hazard section 5 names. C cannot work from a plain
addon: the program's main script already runs inside node's own callback
scope, so nothing nested under it ever reaches the level at which node drains
promise continuations.

The separate process (D) was not needed and was only costed: each of the
hundred host calls would be a pipe round trip, tens of microseconds against
well under one in process, and text measurement is called in bulk.

What the spike could not show, and what is expected instead:

- **No display pacing under the virtual display.** There is no vsync there;
  the 60 Hz figures are paced by a clock. Real pacing is for the Windows run.
- **Windows (read from the window library's source, not run).** Window
  messages cannot wake node's loop, so B needs a short timer while a window is
  open: measured here in that shape at 0.5 % idle CPU with a 4 ms timer. A
  resize drag runs in the system's own modal loop INSIDE one pump: the resize
  and the repaint reach JavaScript synchronously, so frames should stay in
  step, and promise continuations still drain. But node's own timers and
  sockets do not run until the drag ends. The native host freezes the same way
  during a drag today; it matters more here because the program's `await`s are
  node's.
  RUN 2026-12-17 on the owner's machine (Windows 11, a discrete GPU, node
  22.13): the window KEPT DRAWING while its corner was dragged, while the
  button was held still, and while it was moved by its title bar; text drawn by
  the real crate was readable; the breakpoint run passed (held 1.5 s, 61 frames
  in the second after). NOT MEASURED: idle CPU and how long node's timers stall
  in a drag. A fault in the test driver (no error handler on the server's side
  of its own echo socket, whose reset Windows reports) ended both runs before
  they printed. The picture did not keep up with the size: that spike predates
  F203's fix and presents through Vulkan, so it says nothing about the addon.
  THE ADDON'S OWN RUN there (S2, the same day, F203's fix included): the three
  exits end with 0, 1 and 3, so rules 4 and 5 hold; 0 of 7052 frames at a stale
  size; every promise continuation before its present; no flash of the desktop
  and no black. Idle: 0.47 % of a core, from the timer (about 460 wakes a
  second). In a drag, node's own timers and sockets stopped for as long as the
  button was held, 7.3 s at the longest, as expected from the modal loop: the
  window draws on, a program waiting for a timer or a reply does not. With an
  animation that asks for each next frame at once, a local socket round trip
  took 15 ms at 280 Hz (rule 1; at 60 Hz it would be several times that). The
  owner saw a square held at the right edge ghost while the window was dragged
  by its top left corner: a late frame, tracker F204, not the addon's.
  `std::ui` THERE (S3, the same evening; a program built by vilan for node): with
  an animation running, node's 10 ms timer is 1.5 ms late and a local socket
  round trip takes 0.18 ms (medians; 15 ms before the pacing), at 260 frames a
  second on a display the run before drew 280 on. Idle: 240 wakes a second,
  half of before, and 0.8 % of a core (it was 0.5 % with a plainer window; the
  clock counts in steps of 16 ms, so the two are not far apart). Its first run
  hung at the close, which gave rule 6.
- **macOS (source only, unverified).** The same timer as Windows. The library
  warns that drawing outside its handler during a live resize gives artifacts,
  so redraws must stay inside the handler, as B has them.

Six rules for the real build that came out of it, 4 and 5 from the spike's
Windows run, where node ended with a crash's exit code in place of 1, and 6
from S3's:

1. **The frame callback must not ask for the next frame itself** in a way that
   blocks node's loop on the display: each turn of node's loop then costs a
   frame, and an unpaced run pushed a socket round trip from 0.5 ms to 8 ms.
   Pace from the display's frame event or a clock.
2. **Never run node's loop from inside an addon call** (that is C), and never
   drop the window system's loop (the library allows one per process).
3. **Redraws stay inside the window library's handler.**
4. **Nothing of the window or the GPU is dropped by the process's exit.** With a
   window still open, the spike's thread-local values were dropped while the
   process was unloading its libraries, the graphics driver's among them
   (access violation, 0xC0000005; the order is read from the code, not traced).
   A window closed first ended cleanly. The addon's state is torn down by a
   close, or deliberately leaked.
5. **A program's error reaches node outside the window system's callback.** The
   spike reported it from inside one, so node ended the process in the middle
   of a window procedure (0xC000041D). Keep it, leave the handler, then report
   it. `process.exit()` called in a callback is the same case and gets a pin.
6. **The last window's close is not the process's end.** Natively it is, so
   whatever it leaves behind goes with the process. Here node may live on, so
   the addon lets go of everything itself: element timers stop holding node's
   loop (a text input's caret blinks on one, and kept node running for ever),
   and the window system is pumped until the window is gone (on Windows a
   dropped window is only asked to go).

The stretch goal also ran: with one switch the spike draws through the real
crate (its window renderer, scene, text, and an element tree with layout and
hit testing) under node, unchanged. Idle 0 %, every resize in step, 20 of 20
clicks routed to the element's handler. What it had to reach around is the
list for S1:

1. `host` is always compiled in, and its loop assumes it owns the main thread.
   Split it into the state the host functions share and a loop driver that can
   be replaced (the native one; node's).
2. The translation of window events into the element tree's input lives in
   `host` and is private. It moves out.
3. The host's clock is private (press times went in as zero).
4. The text scale is private.
5. The crate re-exports the window library but not the GPU library, so a
   second crate must match its version by hand.
6. The crate forbids `unsafe`; the binding to node needs it, so the binding is
   its own crate.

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

STAGE 1 MEASURED (S4, 2026-12-17). On Linux, save to the new window's first
frame is about 1.0 s against 4.0 s for the same edit natively (debug build of
the CLI, warm caches). On the owner's Windows machine, with a release build:
806 and 934 ms, the window back at the place and size he had dragged it to,
both times; a syntax error reported in 150 ms with the app left running; the
watcher's Ctrl+C closed the app and left no process.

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
every caret and selection index was expected to be converted twice; S3 found
that the tree counts UTF-16 units on both backends, so nothing is converted,
and pinned it); the order of async work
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
| S0 | The spike (DONE: Linux, and Windows 2026-12-17) | Section 3.5 rewritten with numbers; Q1 answerable |
| S1 | Split `src/host/`: the host proper behind the two-function interface | Native unchanged: goldens byte for byte, the GPU leg green, no new dependency |
| S2 | The addon, `__gfx_*` first (BUILT 2026-12-17, run on Linux and Windows) | `examples/gfx` runs under node in a window on the virtual display; offscreen goldens equal the native bytes |
| S3 | (BUILT 2026-12-17, run on Linux and Windows) `__ui_*` through the addon; a windowless mode for the two `std::ui` examples without one | Every `std::ui` example's windowless mode prints the same on both hosts |
| S4 | (BUILT 2026-12-17, run on Linux and Windows) The compiler and the CLI: emission, the refusals, which command picks the dev host (Q3), restart on save with the window's place kept, docs | `vilan run --watch` and `--inspect` on `examples/ui-counter`; a breakpoint in a `.vl` file is hit, by a pin |
| S5 | CI and release: the parity leg required, the addon built and installed per platform, notices | A released toolchain runs a GPU app under `--watch` on Linux, Windows and macOS with no compiler installed |
| S6 | The window survives a reload | The window's id and its native handle are the same before and after a save, by a pin |
| S7 | State survives (its own short paper first) | A counter keeps its count across an edit to its label |

S1 is the only slice that touches code a shipped app runs. S2 and S3 can be
one lane after it. S6 and S7 are independent of S5.

## 9. What I am least sure of

- **The loop on macOS.** Linux and Windows are measured (section 3.5); macOS is
  unverified and has no machine to run on here.
- **node frozen during a resize drag on Windows.** Frames keep coming, but a
  program awaiting a timer or a socket stalls until the drag ends. Probably
  acceptable for a dev host; to be seen in the Windows run.
- **Microtasks.** Native runs the program to idle inside a turn and then
  presents. With design B the spike saw promise continuations run before the
  present every time. What is not yet shown is a continuation that waits on
  node's own loop (a timer, a file read) inside an event handler: natively
  that is a later turn too, so it should match, and it gets a parity pin.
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
  separate process on every platform. AFTER THE SPIKE: the addon, design B.
  Linux holds all eight requirements. FINAL 2026-12-17: the Windows run kept
  drawing through every kind of drag, so the addon, design B, on every
  platform.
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
  with their licences once the spike has chosen between them. AFTER THE SPIKE:
  none may be needed. The spike declares the N-API and libuv functions it
  calls by hand and looks them up in the host process at load, so it links
  against nothing of node's and needs no import library on Windows. A hundred
  hand-written bindings want a small generator or macro of our own; whether a
  binding crate is worth it instead is decided in S2 and comes back as a
  question only if the answer is yes.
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
