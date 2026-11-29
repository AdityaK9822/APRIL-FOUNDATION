# APRIL Desktop (macOS)

A native SwiftUI control center and chat client for the local APRIL runtime.
No third-party dependencies, no web view, no Electron.

- **Location:** `apps/april-mac/`
- **Runtime:** Swift 6, SwiftUI, AppKit (`NSTextView`, `NSPanel`, `NSWindow`)
- **Deployment target:** macOS 15
- **Backend:** the existing FastAPI front door (`python3 -m april.cli.main --api`)

The app never reads `.env` directly and never displays `OPENAI_API_KEY`. Model
selection and credentials stay with the Python runtime; the Settings sheet can
write a new provider/key/model through `PUT /api/settings/llm`, which the runtime
persists and hot-swaps without a restart.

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

The mark is a flame black hole rendered by a WebGL fragment shader in
`Resources/logo.html` — the shader is the art, so there is no vector source. Its
palette is the theme accent: `#7B3FA0` deep, `#B98FE8` bright, with a cool white
photon ring. The base is charcoal (`#1C1E22`), not pitch black, so the logo no
longer reads as a black box; the glow is intentionally flat (multipliers
1.0/1.5/1.2/1.5, pow 1.7/2.4) and the photon ring is one step wider (48/9)
so it doesn't vanish into the canvas. If `Theme.accent` changes, change those
`vec3` literals and re-render.
Both committed PNGs are that render with the black keyed out (alpha =
luminance, 46→70 of 255; the charcoal base and the horizon drop to transparent,
so the logo floats on the pitch-black canvas with no box). `Resources/logo.png`
is the 1024 icon source; `Resources/logo-mark.png` is the 512 in-window mark.
Re-render with:

```bash
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new \
  --enable-unsafe-swiftshader --window-size=1024,1024 --virtual-time-budget=4000 \
  --screenshot=/tmp/hole.png "file://$PWD/Resources/logo.html"
```

then key the alpha in Pillow (luminance → alpha, LUT 46→70, `optimize=True`).
`build-app.sh` scales `logo.png` into `AppIcon.icns` inside the bundle (falling
back to the committed `Resources/AppIcon.icns`) and copies `logo-mark.png` in for
`LogoMark`. Edit the shader, re-render, never hand-edit the `.icns`.

Ceiling: the fire is dark-theme art keyed to transparent. On a white surface
the surviving outer embers still read as a faint grey haze, because semi-
transparent near-black over white is grey; the key (46→70) keeps the fire's
core solid while dropping the charcoal. If the icon needs a solid backing on
light wallpapers, restore a charcoal plate for `logo.png` only.

---

## Runtime modes

| Mode | Trigger | Data |
|---|---|---|
| **Live** | `GET /healthz` → 200 on `127.0.0.1:8000` | Sessions, tools, skills, MCP, patterns, events, chat |
| **Demo** | health probe fails | Fixtures only; the dock's runtime pill is hidden and empty states say what the live route would provide |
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
| `GET /api/sessions` | sidebar list (`include_archived`, title/pinned/archived flattened) |
| `GET /api/session/current` | active transcript (`session_id` optional) |
| `GET /api/session/{id}` | one transcript, timestamps included (`limit`, `before_id`) |
| `POST /api/sessions/new` | allocate a session id (stored on first turn) |
| `POST /api/session/restore` | switch session |
| `PATCH /api/session/{id}` | title / pinned / archived |
| `DELETE /api/session/{id}` | drop the session and its transcript |
| `GET /api/tokens` | usage in the inspector |
| `GET /api/tools` | builtin tool names + descriptions |
| `GET /api/skills` | skills and workspace root |
| `GET /api/skills/{name}` | full SKILL.md body + raw text for the detail pane |
| `GET /api/mcp/servers` | registry list |
| `POST/PATCH/DELETE /api/mcp/servers/{id}` | registry CRUD |
| `POST /api/mcp/servers/{id}/test` | record/probe validation |
| `GET /api/body` | limbs (env + app-registered) with `source`/`removable`, plus detected USB `ports` |
| `POST /api/body` | register a limb (`name`, `transport` http\|serial, `address`, `risk`) |
| `DELETE /api/body/{id}` | remove an app-registered limb |
| `POST /api/body/{id}/test` | real read over the limb's transport (HTTP or serial) |
| `GET /api/patterns` | experience patterns |
| `PATCH /api/patterns/{id}/status` | approve / reject / candidate |
| `GET /api/settings/llm` | provider, endpoint, model, `key_set` |
| `PUT /api/settings/llm` | persist `.env` and hot-swap the live model |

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
- **Session replay restores text and timestamps, nothing more.** Tool calls,
  blocked gates, reasoning, and attachments are never stored per message, so a
  reloaded chat shows prose plus its original times. Restoring is
  `POST /api/session/restore` **then** `GET /api/session/{id}` — the restore
  body carries an integer count, so the client validates the status and does not
  decode it (a strict `[String: String]` decode there broke every click and is
  the reason history looked dead).
- **Errors are SSE events**, not HTTP statuses: `event: error` with `{"message": ...}`.

### Routes that do not exist yet

These show `Not wired` cards rather than fabricated data:

| Surface | Missing route |
|---|---|
| Learning lessons | `GET /api/lessons` (`runs/lessons.jsonl` is real, unread by the API) |
| Runtime status | `GET /api/status` (model, base URL, persona, learn targets) |
| Persona profiles | `GET /api/persona`, profile writes |
| Workspace / diff | `GET /api/workspace/*`, git diff |
| Workflows | `POST /api/workflows/run` (no engine wired into `build()`) |
| Ephemeral mode | a `remember: false` turn flag |

Actuation is not a UI control: `body_write` is the agent's tool, and the Body
tab shows the telemetry a limb returned rather than pretending a pin panel
exists. A high-risk limb still refuses every write until an approval surface
lands.

---

## Interaction

### Keyboard

| Keys | Action |
|---|---|
| `⌘1` … `⌘7` | Home, Body, Learning, Workflows, Tools & MCP, Memory & Persona, Code |
| `⌘N` | New session |
| `⌘K` | Quick search / command palette |
| `↑` / `↓` | Move the command-palette selection |
| `⏎` | Run the selected palette result |
| `⌘\` | Toggle sidebar |
| `⌥Space` | Quick Entry panel (Carbon global hotkey) |
| `⌘,` | Runtime settings |
| `⏎` / `⇧⏎` / `⌘⏎` | Send / newline / queue |
| `esc` | Close palette or quick entry |

`⌥Space` is registered with Carbon. If another app owns it, registration fails
silently; the menu item still opens Quick Entry.

The sidebar starts visible. It is a layout column, not an overlay: `⌘\` or the
dock's layout button adds or drops its 260pt column and the workspace reflows
beside it. Its content is context-aware — Home lists sessions; every feature tab
hosts that tab's rail in the title band (a compact New session icon replaces the
Home card).
hosts that tab's rail (limbs, lessons, pipelines, tools, patterns, workspace
files), so the tab itself is only the focused detail pane.

### Settings sheet

`⌘,` opens a fixed 620×690 sheet laid out as shadcn cards: a header with the
live/demo status chip, a scrolling body, and a footer carrying the connection
line plus Close.

- **Runtime bridge** — port field with Reconnect, and the start command with a
  copy button.
- **Model provider** — a 2×2 toggle group of provider tiles (OpenRouter,
  Ollama, OpenAI, Custom) above Field-style inputs for base URL, model, and a
  write-only key. Save enables only when the form is dirty, the runtime is live,
  and the URL starts with `http(s)`; the inline state reads Unsaved / Saved /
  Could not.
- **Appearance** — segmented theme picker.

The sheet uses `Theme` semantic roles and the role type scale only: no raw
colors, nothing below 12pt, 24pt minimum hit targets, and Reduce Motion turns
off the provider-selection transition.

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

### Turn trace

Every assistant turn carries a step trace, seeded with "Sending to the
runtime" and closed with a terminal step — "Replied", "Failed" or "Stopped".
Completed replies keep the same expandable `Worked for …s · N steps`
disclosure that stopped/failed turns always had, so the trace stays
inspectable after the model has answered. Steps are session-local: the backend
stores role/content only, so a restored transcript has no steps.

### New chat

A new chat is a landing composition, not a bottom-docked composer
(`NewChatLanding.swift`). The hero (app mark, title, composer, quick-start
chips) is centred in the page; a past session is reached from the sidebar or
the ⌘K palette instead of a bottom band.

- Below 700pt the view falls back to a scrolling column so the hero cannot clip.

The mark is `LogoMark`, which loads `logo-mark.png` from the bundle (the same
flame black hole as the app icon).
The first submitted prompt swaps the landing for the transcript layout, where the
composer returns to the bottom.

### Sessions

Each sidebar row is one hit target: the row background (active / hover) wraps the
title, the message meta line, and the `⋯` menu button, so the highlight covers
the dots instead of stopping short of them. The dots only fade in on hover,
pinned rows, and the active row; their 24pt slot is always laid out so the row
never reflows.

The row menu (identical to the right-click context menu) offers Mark as unread,
Pin/Unpin, Rename…, Archive/Unarchive, Delete… (confirmed), and Copy session ID.

- **Live mode**: every mutation writes through — `PATCH /api/session/{id}` for
  title, `pinned`, `archived`; `DELETE` drops the session row and its
  `conversations` in one transaction. Deleting is real, not cosmetic, and a
  deleted session reports 404 if anything still asks for it. Learned memory
  survives: it is cross-session knowledge, not transcript.
- **Demo mode** (`runtime == .demo`) has no server, so the same state lives in
  UserDefaults: `april.unread`, `april.pinned`, `april.archived` id sets plus an
  `april.titles` map. That path is fixtures only and never mixes with live data.
- **Unread is local in both modes** — a per-device marker, not server state. The
  dot clears when the session is opened.
- Titles come from the server: the first user turn names the session
  (`_title_if_needed`, 48 chars) and a rename persists in `sessions.metadata`.
  The client's optimistic title is overwritten by the next `/api/sessions` load.
- **A session is stored when it has a turn.** `POST /api/sessions/new` only
  allocates the id; the `sessions` row is created by the first `remember()`.
  The server filters `message_count = 0` rows and the client lists
  `savedSessions` only, so legacy empty rows and brand-new windows stay out of
  the sidebar, recents, and palette. Demo mode follows the same rule.

### Omitted from v1

- Voice input. macOS system dictation works inside the `NSTextView`; there is no
  in-app waveform toggle.
- Subagent pipeline mode and Harness² probe-depth pickers — neither is a
  per-turn API parameter.
- Mid-turn steering. Stop is client-side; ⌘⏎ queues after the turn.
- Resizable sidebar (fixed 260pt). No "open in new window", projects, sections,
  or cross-device sync — the app has a single window and no project model.
  Search across transcripts is not built; only the ⌘K palette over session
  titles.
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
    ├── SidebarView.swift         context sidebar: session list or the tab rail,
    │                             pinning, footer, theme
    ├── ChatCanvasView.swift      transcript, markdown renderer, tool/gate cards
    ├── NewChatLanding.swift      new-chat greeting, composer, starters, recents
    ├── ComposerView.swift        input, attachments, suggestions, send states
    ├── NativePromptTextView.swift  NSTextView bridge
    ├── AprilSparkleView.swift    living mark + sparkline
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

`Window("APRIL", id: "main")` + `.windowStyle(.hiddenTitleBar)`. The 52pt dock
draws its own 14pt red/yellow/green controls at the leading edge so they centre
in the bar; the native titlebar buttons are hidden. Hover shows ×/−/expand,
Option-click on green zooms instead of entering full screen, and the cluster
dims when the window is inactive. A visibility guard centers the window only
when its restored frame has no usable slice on any attached display. Sidebar
width is fixed at 260pt.

---

## Design tokens

| Token | Light | Dark |
|---|---|---|
| Canvas | `#FFFFFF` | `#000000` |
| Sidebar / dock | `#F7F7F8` | `#000000` |
| Card / composer | `#FFFFFF` | `#0D0D0F` |
| Hover | `#F0F0F2` | `#17171A` |
| Prompt pill | `#F4F4F5` | `#141416` |
| Hairline | `#E4E4E7` | `#26262A` |
| Primary ink | `#09090B` | `#FAFAFA` |
| Body text | `#3F3F46` | `#C9C9CE` |
| Muted | `#52525B` | `#A1A1AA` |
| Accent (amethyst) | `#7B3FA0` | `#B98FE8` |
| On accent | `#FFFFFF` | `#09090B` |
| Glass charcoal tint | `#16171A` @ 15% | `#16171A` @ 75% |

Three colours: white, black, and one amethyst. Every grey above is a tint of the
first two; there is no second or third hue.

- Type: New York serif for workspace headers and assistant prose; SF Pro for
  chrome and prompts; SF Mono for code, telemetry, and diffs. Nothing renders
  below 12pt; the debug self-check asserts the floor and that the scale never
  inverts.
- Radii: 8 / 12 / 16pt continuous superellipses.
- Controls follow shadcn's anatomy, not its CSS: `AprilButton`
  (primary/secondary/outline/ghost/link; xs/sm/md = 28/32/36pt), `Kbd`,
  `.fieldStyle()` inputs at 36pt, 16pt icons, a 2pt full-accent focus ring, and
  disabled controls at 50%. Card padding stays 16pt here because the tabs are
  information-dense.
- Components ported from shadcn: `Card` with `CardHeader`/`CardContent`/
  `CardFooter` (`cardSurface()` is the shared border/fill), `Badge` (primary/
  secondary/outline/muted), `Separator`, `Callout` (shadcn `Alert`), `Tabs`,
  `Sidebar` with `SidebarGroup`/`SidebarItem`, `ChartContainer` + `BarChart`
  (the device sparkline is a filled chart), `EmptyState`, and `PageHeader`.
  Views compose these instead of drawing their own rounded rectangles.
- Every feature tab is one `TabScaffold`: a page header over one scrolling
  detail pane. The header is `TitleBand.height` tall and the sidebar header
  matches it, so their hairlines meet as one line across the whole window;
  Quick search sits in the sidebar content below that line. The rail lives in
  the shared sidebar — `TabRail` renders the
  current tab's grouped `SourceRow`s there — so opening the sidebar widens the
  context instead of covering the detail. A `SourceGroupHeader` carries the
  count or the group action (Browse, Add); a detail opens with `DetailHeader`
  — uppercase eyebrow, New York title, optional trailing reading (address,
  score, temperature, diff stat) — followed by the item's cards and any
  supporting panels. Home is the exception: it is the chat surface, and its
  sidebar content is the session list.
- Glass: on macOS 26+ the glass surfaces use the native Liquid Glass effect
  (`glassEffect`, which refracts/lenses the backdrop, not just blur+brighten).
  `glassPanel()` backs the sidebar and the dock with the clearer `.clear`
  glass variant, tinted by the charcoal token
  (`#16171A` at 15% light / 75% dark) so it is smoky but still see-through;
  `glassSurface()` / `glassCapsule()` back tabs, the ⌘K palette, and quick
  entry. Sheet windows keep
  `GlassWindowBackground` (`.behindWindow`) plus
  `.presentationBackground(.clear)`. On macOS 15–25 the same tokens fall back
  to `NSVisualEffectView` material, a thin white lift, one 0.6pt border, and a
  top-only specular stroke; Reduce Transparency forces the opaque card. Two
  faint neutral light radials give the lens a backdrop. The sidebar mounts as a
  layout column (the workspace reflows); the live log remains a trailing
  overlay.

### Type scale

| Role | Size | Face |
|---|---|---|
| Display | 32 | New York |
| Title (tab pages) | 22 | New York |
| Assistant H1 / H2 | 26 / 22 | New York |
| Assistant H3 | 18 | SF Pro semibold |
| Prose | 17 | New York |
| Prompt / input | 16 | SF Pro |
| UI default | 15 | SF Pro |
| Code | 14 / 13 | SF Mono |
| Labels, badges, kbd | 13 / 12 | SF Pro / SF Mono |

Page titles sit at 22pt so the item's 26pt detail header remains the hero.

- One accent only. Amethyst marks live state, selection, the primary action,
  links, and focus. Status is carried by icon, label, fill weight, and
  inversion — never by hue. Errors and blocked gates use ink, not red. There
  are no decorative gradients; the only gradients are the glass specular
  stroke and two faint neutral light radials behind the workspace that give
  the glass something to refract.
- Motion: `spring(0.34, 0.88)` for layout/dock, `spring(0.22, 0.90)` for tab
  selection, `spring(0.26, 0.84)` for overlays, 0.96 press scale at 0.10s.
  Every app animation routes through `Motion.enabled(_:reduce:)`, so Reduce
  Motion makes them instant; the living mark stops. Status dots are static — a
  repeating SwiftUI pulse forced a full-window AppKit drag-region pass every
  frame and cost ~40% CPU while idle, so the live state is carried by the label
  beside the dot instead. In-flight phase dots advance at 1 Hz, and the old
  repeat-forever shimmer was removed for the same reason. The command palette is
  deliberately unanimated — it is keyboard-initiated.

### Accessibility

- WCAG 2.1 AA contrast holds in both appearances: body 10.4:1, muted 7.0:1,
  accent 6.24:1 minimum (light pill); accent glyphs on a fill use `onAccent`
  (white in light, near-black in dark) at 6.86 / 7.73.
- Inputs carry a 1pt `inputBorder` at 3.13:1 or better against both the field
  fill and the card (WCAG 1.4.11).
- Every plain button and row gets a 2pt full-accent focus ring; `AprilButton`
  and `ChromeIconButton` draw their own. Icon-only controls carry
  `accessibilityLabel`; decorative dots are hidden from VoiceOver. Limb
  reachability and MCP enablement use filled/hollow/dotted glyphs plus an
  accessibility value, never colour alone; the selected rail row carries a 2pt
  accent bar in addition to its tint.
- Plain text actions keep a 24pt pointer target via `actionTarget()` (WCAG
  2.5.8); the custom traffic lights are 24pt frames. Page, detail, card and
  source-group titles carry `.isHeader` traits for the VoiceOver rotor; form
  fields have stable labels, the palette results expose a selected trait, and
  the telemetry sparkline carries a samples/latest/range summary.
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
  accent; Body lists the mounted limbs and the registration form adds/removes
  through `/api/body` (verified against a loopback HTTP limb: add → probe →
  the agent's `body_read` sees it → delete).
- Light and dark appearances rendered.
- Sidebar reflow: on Body with the sidebar open the detail's scroll area starts
  at x=333 (260pt sidebar + window edge); hiding the sidebar moved it to x=73,
  and the sidebar hosted the Body rail ("LIMBS", "No limbs registered").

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
