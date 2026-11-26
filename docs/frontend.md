# APRIL Desktop (macOS)

A native SwiftUI control center and chat client for the local APRIL runtime.
No third-party dependencies, no web view, no Electron.

- **Location:** `apps/april-mac/`
- **Runtime:** Swift 6, SwiftUI, AppKit (`NSTextView`, `NSPanel`, `NSWindow`)
- **Deployment target:** macOS 15
- **Backend:** the existing FastAPI front door (`python3 -m april.cli.main --api`)

The app never reads `.env` and never displays `OPENAI_API_KEY`. Model selection
and credentials stay with the Python runtime.

---

## Build and run

```bash
cd apps/april-mac
./build-app.sh              # release, produces dist/APRIL.app
open dist/APRIL.app
```

Debug build with the assert-based self-check:

```bash
./build-app.sh debug
./dist/APRIL.app/Contents/MacOS/AprilDesktop   # prints "april-desktop self-check ok"
```

### The Command Line Tools SDK workaround

The CLT-only toolchain (no Xcode) ships SDK 27's SwiftUI, whose property
wrappers are macros backed by a `SwiftUIMacros` plugin that lives only in Xcode.
`swift build` fails with `external macro implementation type 'SwiftUIMacros.StateMacro'
could not be found`.

Older CLT SDKs declare the wrappers directly and build fine. `build-app.sh`
type-checks a tiny `@State` view against each installed SDK and picks the newest
one that compiles (currently `MacOSX26.5.sdk`). Override with:

```bash
APRIL_MAC_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./build-app.sh
```

With full Xcode installed, the default SDK works and the script still builds.

### App icon

`Resources/icon.svg` is the source of truth (three-blade rotor with a hub, white
on a dark squircle — black and white only, matching the palette).
`build-app.sh` re-renders it into
`AppIcon.icns` inside the bundle when `rsvg-convert` is installed, and otherwise
copies the committed `Resources/AppIcon.icns`. Edit the SVG, never the `.icns`.

---

## Runtime modes

| Mode | Trigger | Data |
|---|---|---|
| **Live** | `GET /healthz` → 200 on `127.0.0.1:8000` | Sessions, tools, skills, MCP, patterns, events, chat |
| **Demo** | health probe fails | Fixtures only, labelled in the runtime pill and empty state |
| **Probing** | launch / reconnect | transient |

The app does **not** start the server. Settings shows the command and re-probes.
There is no auto-reconnect loop while in demo mode; reconnect manually after
starting the API.

Demo data is never mixed into live mode. On going live the app clears device,
lesson, workflow, code, and diff fixtures; tabs with no route show a `Not wired`
card naming the missing endpoint. The one labelled exception is the OCEAN
panel: it shows the committed APRIL profile with a `fixture · /api/persona
missing` badge, because the API exposes no persona route.

---

## API contract used

| Route | Use |
|---|---|
| `GET /healthz` | mode probe |
| `POST /api/chat` (SSE) | one turn |
| `GET /api/events` (SSE) | tool activity, telemetry, status, errors |
| `GET /api/sessions` | sidebar list |
| `GET /api/session/current` | active transcript |
| `GET /api/session/{id}` | transcript after restore |
| `POST /api/sessions/new` | new session |
| `POST /api/session/restore` | switch session |
| `GET /api/tokens` | usage in the inspector |
| `GET /api/tools` | builtin tool names + descriptions |
| `GET /api/skills` | skills and workspace root |
| `GET /api/mcp/servers` | registry list |
| `POST/PATCH/DELETE /api/mcp/servers/{id}` | registry CRUD |
| `POST /api/mcp/servers/{id}/test` | record/probe validation |
| `GET /api/patterns` | experience patterns |
| `PATCH /api/patterns/{id}/status` | approve / reject / candidate |

### What the API actually does (and the UI reflects)

- **Chat is one SSE delta per model turn, not token streaming.** Live text
  arrives at the end of `runtime.respond`. The 18–45ms token reveal exists only
  in demo mode.
- **`/api/chat` and `/api/events` both emit `message.delta`, with different
  payloads.** The client owns assistant text from `/api/chat` and ignores
  `message.delta` on the event stream. Tool activity comes only from
  `tool_call.start` / `tool_call.done`.
- **Stop cancels the client stream.** `Runtime.respond` runs in a worker thread
  and has no abort path, so the turn may still finish and be stored. The UI
  marks the turn as interrupted.
- **No mid-turn steering.** ⌘⏎ queues a prompt for after `chat.done`; the label
  says Queue, not Steer.
- **No streaming tool calls.** A turn with tool calls is returned as one final
  text delta; tool events still arrive on the control stream.
- **Session replay has role + content only.** No timestamps, tool calls, or
  reasoning survive a reload. Rich turns are client-live or fixtures.
- **Errors are SSE events**, not HTTP statuses: `event: error` with `{"message": ...}`.

### Routes that do not exist yet

These show `Not wired` cards rather than fabricated data:

| Surface | Missing route |
|---|---|
| Body telemetry | `GET /api/body` (`Runtime.device_status()` is unrouted; ESP32 is read-only) |
| Learning lessons | `GET /api/lessons` (`runs/lessons.jsonl` is real, unread by the API) |
| Runtime status | `GET /api/status` (model, base URL, persona, learn targets) |
| Persona profiles | `GET /api/persona`, profile writes |
| Workspace / diff | `GET /api/workspace/*`, git diff |
| Workflows | `POST /api/workflows/run` (no engine wired into `build()`) |
| Ephemeral mode | a `remember: false` turn flag |

Actuation is never presented as available: `april/body/esp32.py` has no GPIO
write path, so the Body tab renders locked, disabled controls.

---

## Interaction

### Keyboard

| Keys | Action |
|---|---|
| `⌘1` … `⌘7` | Home, Body, Learning, Workflows, Tools & MCP, Memory & Persona, Code |
| `⌘N` | New session |
| `⌘K` | Quick search / command palette |
| `⌘\` | Toggle sidebar |
| `⌘⇧L` | Toggle the Live Devices widget |
| `⌥Space` | Quick Entry panel (Carbon global hotkey) |
| `⌘,` | Runtime settings |
| `⏎` / `⇧⏎` / `⌘⏎` | Send / newline / queue |
| `esc` | Close palette or quick entry |

`⌥Space` is registered with Carbon. If another app owns it, registration fails
silently; the menu item still opens Quick Entry.

### Composer

`NativePromptTextView` wraps `NSTextView` (not `TextEditor`) so IME commits,
undo, and dictation keep working. `insertNewline:` and `cancelOperation:` are
intercepted in `doCommand(by:)`; Return sends, Shift-Return inserts a newline,
Command-Return queues.

- The input grows 44 → 200pt from the text container's used height.
- `/` shows local command suggestions. Commands are handled client-side:
  `/home`, `/body`, `/learning`, `/workflows`, `/mcp`, `/memory`, `/code`,
  `/new`, `/clear`, `/help`. Anything else is sent as a normal prompt.
- Attachments (files, demo devices, workflow references) are folded into the
  prompt as an "Attached context" block; the chat route accepts text only.
- Quick-start chips on the empty state submit their prompt immediately.

### Live Devices

Collapsed pill → hover expands a telemetry peek → click opens Body. The pill is
anchored top-right over the canvas and does not reserve layout space, so the
expanded card overlays content by design. In live mode with no body route it
says `Live Devices · —` and the peek explains the missing route.

### Omitted from v1

- Voice input. macOS system dictation works inside the `NSTextView`; there is no
  in-app waveform toggle.
- Subagent pipeline mode and Harness² probe-depth pickers — neither is a
  per-turn API parameter.
- Mid-turn steering. Stop is client-side; ⌘⏎ queues after the turn.
- Resizable sidebar (fixed 244pt), session rename/delete.
- Message versioning/branching; Retry appends a new turn.
- Line-level PR comments; review notes are local strings.

---

## Architecture

```
apps/april-mac/
├── Package.swift
├── Info.plist
├── build-app.sh
└── Sources/AprilDesktop/
    ├── AprilDesktopApp.swift     @main, Window scene, commands, AppDelegate,
    │                             window config, debug self-check
    ├── ContentView.swift         shell, tab routing, overlays, sheets
    ├── ThemeTokens.swift         palette, type, radii, motion, shared controls
    ├── Models.swift              @Observable AppState, all domain models
    ├── MockData.swift            fixtures + canned demo turns
    ├── AprilRuntimeClient.swift  URLSession + SSE, live routes, demo stream
    ├── TopDockBarView.swift      titlebar/dock, runtime pill, tab matcher
    ├── SidebarView.swift         sessions, pinning, footer, theme
    ├── ChatCanvasView.swift      transcript, markdown renderer, tool/gate cards
    ├── ComposerView.swift        input, attachments, suggestions, send states
    ├── NativePromptTextView.swift  NSTextView bridge
    ├── AprilSparkleView.swift    living mark + sparkline
    ├── LiveDevicesFloatingWidget.swift
    ├── FeatureTabsView.swift     Body, Learning, Workflows, Tools, Memory, Code
    └── OverlaysAndModals.swift   palette, inspector, settings, MCP add,
                                  artifact sheet, Quick Entry panel + hotkey
```

### State and concurrency

`AppState` is a `@MainActor @Observable` singleton. It is shared with the Quick
Entry panel and the Carbon hotkey, so a singleton is cheaper than threading an
environment through AppKit. Views read it directly. Preferences use the named
`foundation.april.desktop` defaults suite, so a bare SwiftPM launch and another
local app named "APRILDesktop" cannot collide.

`AprilRuntimeClient` is `@MainActor`; the SSE loops are `Task`s that suspend on
`URLSession.AsyncBytes.lines`. No `Task.detached`, no crossing actors, no
locks in the UI. Every stream exposes `onTermination` cancellation.

`URLSession` is ephemeral with a 600s request timeout because a tool-using turn
can outlive the 60s default.

### Theming

Tokens are dynamic `NSColor`s built with `NSColor(name:dynamicProvider:)`. Both
SwiftUI and AppKit-backed views resolve the same value. `app.themeMode` is
stored in the `foundation.april.desktop` defaults suite (key `theme`);
`ContentView` applies `.preferredColorScheme` and `NSApp.appearance` is set for
`NSTextView`/panels.

Dark is the fresh-install default, independent of the system appearance.
The sidebar sun/moon button flips it; the stored choice wins on later launches.

### Window

`Window("APRIL", id: "main")` + `.windowStyle(.hiddenTitleBar)` keeps the native
traffic lights. The 52pt dock draws under the titlebar and reserves 78pt on the
left. A visibility guard centers the window only when its restored frame has no
usable slice on any attached display. Sidebar width is fixed at 256pt.

---

## Design tokens

| Token | Light | Dark |
|---|---|---|
| Canvas | `#F8F9FA` | `#16171A` |
| Sidebar / dock | `#EFEFF2` | `#1D1F23` |
| Card / composer | `#FFFFFF` | `#24262B` |
| Hover | `#E4E5E9` | `#2D3037` |
| Prompt pill | `#ECECEF` | `#282A30` |
| Hairline | `#D4D6DC` | `#353841` |
| Primary ink | `#111215` | `#F5F6F8` |
| Body text | `#3A3D45` | `#C4C7D0` |
| Muted | `#5C606B` | `#9CA0AC` |
| Accent (instrument teal) | `#0F766E` | `#2DD4BF` |
| On accent | `#FFFFFF` | `#0A0A0B` |

Three colours: black, white, and one teal. Every grey above is a tint of the
first two; there is no second or third hue.

- Type: New York serif for workspace headers and assistant prose; SF Pro for
  chrome and prompts; SF Mono for code, telemetry, and diffs. Nothing renders
  below 12pt; the debug self-check asserts the floor and that the scale never
  inverts.
- Radii: 8 / 12 / 16pt continuous superellipses.
- Controls follow shadcn's anatomy, not its CSS: `AprilButton`
  (primary/secondary/outline/ghost/link; xs/sm/md = 28/32/36pt), `Kbd`,
  `.fieldStyle()` inputs at 36pt, 16pt icons, a 3pt focus ring at 50%, and
  disabled controls at 50%. Card padding stays 16pt here because the tabs are
  information-dense.

### Type scale

| Role | Size | Face |
|---|---|---|
| Display (empty state) | 30 | New York |
| Title (tab pages) | 28 | New York |
| Assistant H1 / H2 | 24 / 20 | New York |
| Assistant H3 | 17 | SF Pro semibold |
| Prose | 16 | New York |
| Prompt / input | 15 | SF Pro |
| UI default | 14 | SF Pro |
| Code | 13 | SF Mono |
| Labels, badges, kbd | 12 | SF Pro / SF Mono |

- One accent only. Instrument teal marks live state, selection, the primary
  action, links, and focus. Status is carried by icon, label, fill weight, and
  inversion — never by hue. Errors and blocked gates use ink, not red; there
  are no gradients.
- Motion: `spring(0.34, 0.88)` for layout/dock, `spring(0.22, 0.90)` for tab
  selection, `spring(0.26, 0.84)` for overlays, 0.96 press scale at 0.10s.
  Every app animation routes through `Motion.enabled(_:reduce:)`, so Reduce
  Motion makes them instant; the living mark, pulse dots, and shimmer also stop.
  The command palette is deliberately unanimated — it is keyboard-initiated.

### Accessibility

- WCAG 2.1 AA contrast holds in both appearances: body 10.9:1, muted 5.3:1,
  accent 4.64:1 minimum (light pill); accent glyphs on a fill use `onAccent`
  (white in light, near-black in dark) at 5.47 / 10.63.
- Inputs carry a 1pt `inputBorder` at 3.13:1 or better against both the field
  fill and the card (WCAG 1.4.11).
- Every plain button and row gets a 2pt accent focus ring; `AprilButton` and
  `ChromeIconButton` draw their own. Icon-only controls carry
  `accessibilityLabel`; decorative dots are hidden from VoiceOver.
- Hover-only actions still exist for density, but each has a keyboard path:
  message actions are always visible; session and diff rows expose the same
  actions through a context menu.
- Small icon targets are 24pt (pointer platform); primary controls are 32/36.
- No state is carried by hue alone: device cards print "online"/"offline",
  status chips carry their word, diffs keep `+`/`−`.

---

## Verification

Built and launched on macOS 27 with Swift 6.4.2 / CLT SDK 26.5:

- Release `.app` builds and launches.
- Debug self-check asserts the markdown block parser, persona temperature
  (0.69), and the demo "poll nodes" turn.
- Demo mode: Home transcript, markdown/code/table, tool pills, persona gate
  card, artifact sheet, all seven tabs, command palette, Quick Entry panel.
- Live mode against `python3 -m april.cli.main --api`: `/healthz`, sessions,
  tools, MCP list, patterns, `/api/events` subscription; runtime pill flips
  accent; Body shows the exact missing-route card with no fixture data.
- Light and dark appearances rendered.

Not verified in this environment:

- A real model-backed chat turn (the configured endpoint was offline; the app's
  SSE error path is wired but only exercised by code review).
- Real ESP32 telemetry, real MCP servers, and actuation (none exist/wired).
- Multi-display restoration beyond the "fully off-screen" guard.

---

## Extending

1. Add the route in `april/api/app.py` with a test in `tests/test_april_api.py`.
2. Add a decode struct + method in `AprilRuntimeClient`.
3. Load it in `AppState.loadLive()`, and clear the corresponding fixture.
4. Render it; if the route is absent, keep the `Not wired` card.

Do not add fixture data to live mode "just to show the screen". The point of
this client is that live and demo are visibly different.

For a new tab: add a `TopDockTab` case (title, icon, shortcut), a switch arm in
`ContentView`, and the view in `FeatureTabsView`. Update the shortcut table here
and the `Navigate` menu is generated from `allCases`.
