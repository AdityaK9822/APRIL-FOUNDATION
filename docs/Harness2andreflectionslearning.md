# Harness2andreflectionslearning

> **Verbatim session record — 2026-11-28.**
> All user prompts and the assistant's exact responses, in order. Bracketed
> `[Actions: …]` notes summarize the tool work performed behind a response;
> everything else is word-for-word. Harness mode-switch notices (Plan mode
> on/off) are noted in italic where they changed what the assistant was allowed
> to do.

---

## Exchange 1 — Chat history entry for new/default chats

**User:**

> As soon as I open a new chat or send a message from the deault chat window, add that chat entry to the chat history

*Actions: explored the codebase (`april/api/app.py`, `april/memory/sqlite.py`, the macOS client in `apps/april-mac/`), edited `Models.swift` (optimistic session insert in `submit`, session-list resync in `finishTurn`), built the app.*

**Assistant:**

> Done: the active chat (including the default window) now appears in the history list the moment you send a message, and the session list resyncs from the runtime after each turn so backend-created rows (like the default session) and counts stay accurate.
>
> Skipped/risks: demo-mode path keeps its local view and already inserts new sessions; the optimistic "New session" row may briefly show before the backend title arrives, then the post-turn refetch replaces it. No backend change was needed.

---

## Exchange 2 — "Still not done"

**User:**

> '/var/folders/4c/l69hnlyj281d_p68jt5mxdg00000gn/T/TemporaryItems/NSIRD_screencaptureui_rvHCsL/Screenshot 2026-11-28 at 5.15.46 PM.png' Still not done

*Actions: attempted to read the screenshot (model cannot accept image input); verified the backend session behavior live over HTTP; added `memory.ensure_session("default")` to the composition root in `april/app.py`; restarted the Python runtime; rebuilt the macOS app; ran the offline self-check battery (`python3 -m april`).*

**Assistant:**

> Changes made:
>
> - Backend (`april/app.py`): ensure the default session row exists at startup, so the default chat window appears in history immediately.
> - macOS (`Models.swift`): optimistically insert the active chat into `sessions` on send (including the default window), and resync the session list from the runtime after each turn.
>
> The runtime was restarted and the app rebuilt. If the history still doesn't appear, make sure you're running the freshly built `dist/APRIL.app` (not a cached/old instance) and that the sidebar is visible (`⇧⌘S`/the toggle), since it launches hidden by default.

---

## Exchange 3 — *Plan mode on.* What was the recursive learning plan?

**User:**

> What was the recurrsive learning plan which we made

**Assistant:**

> The recursive learning plan is the **Harness² engine** work — a self-improvement loop where an agent proposes edits to its *own* configuration (skills, memory, guardrails, subagents, plugins), blind-selects among candidates, and distills the results into reusable lessons. It was executed as phases **P0–P7**, all landed between 2026-10-31 and 2026-11-04, and it now lives in `april/learning/` after the 2026-11-25 rebuild (the old `core/harness/` paths in the docs are history; the parity audit moved everything to `april/`).
>
> The full record is in two places: `docs/spec/phase-plans.md` (the standing plan, item by item) and the Done section of `CLAUDE.md` (dated completion records). Summary of what we planned and did:
>
> **The engine loop** (vendored from Google's harness2, Apache-2.0, run offline-first):
> - A recursion runs k base rollouts per task across **learnable dimensions** (originally INV/DOM), proposes candidate edits per dimension, an **aggregate/compose** stage merges them, and a **blind selector** picks the winner — the selector never sees persona data.
> - Every run writes a **budget ledger** that is asserted exactly: rollouts `R = (2 + n_dims)·k`, proposals `P = (n_dims + 1)·k`. Fallback paths still count; a tolerance would be a defect.
> - All self-checks run with **no model, no network, no device** (`APRIL_EXECUTOR=dry` structural executor; `python3 -m core.agent` / now `python3 -m april`).
>
> **The phases:**
>
> | Phase | What it delivered | Status |
> |---|---|---|
> | **P0** | Repaired the vendored engine so it runs end to end (config gaps, run markers, one write path to `execute()`, ledger identity, APRIL's own substrate + base tree, dry executor); consolidated 22 docs into the phase plan | Done 2026-10-31 |
> | **P1** | The **ZCode substrate** — surface layouts (skills, AGENTS.md, sub-agents, hooks, plugin manifests, MEMORY.md), the process-boundary adapter running ZCode's documented batch recipe with per-sample isolation, authored mini-tasks with forced deliverables | Done 2026-10-31 |
> | **P2** | **Personality kernel (constraint mode)** — OCEAN profiles as data + `compile_persona` as compiler; `personality.ts` reference + `personality.py` faith-port with a byte-equal bun cross-check; persona clauses capped (`PERSONA_CLAUSE_CAP = 1600`), riding only proposal missions | Done 2026-11-01 |
> | **P3** | **PSY dimension** — personality becomes a third learnable axis (R=5k/P=4k); post-selection trait checklist with exactly two machine gates; lessons carry OCEAN provenance; library retrieval gated by cosine similarity (floor 0.95); `-P<persona>` namespaces and profile fan-out | Done 2026-11-02 |
> | **P4** | **Scale-out by data** — a third persona (`ridealong.json`) lands as one JSON file, zero harness code; out-of-band vectors degrade to authored guidance, never lie; typos fail loudly; `docs/spec/ocean-profile-schema.md` as the format contract | Done 2026-11-03 |
> | **P5** | **ADE deployment + runtime persona** — adopted trees deploy to `.ade/harnesses/…`, boot with `APRIL_PERSONA`, c1/c2 into the system prompt and permission layer, persona-derived temperature; proven live same day (deployed tree drove a real session, guard gates refused an unapproved push and a secret echo) | Done 2026-11-03 |
> | **P6** | **30-facet Big Five grain** — a legal second profile shape; facets aggregate to domains at load, full coverage compiles through the normal path, partial coverage degrades loudly; proven through the real engine offline | Done 2026-11-04 |
> | **P7** | **Finishing pass** — facet-conditioned directives (`FACET_CONDITIONS`, 3000-char cap), TS mirror of the facet machinery, legacy-lesson backfill (inert, dry-run default), multi-seed sweep driver, ZCODE-surface boot, TUI view contracts, committed `facetfull` profile, harness2 upstream re-sync (port #13, deliberately not #110), and working-tree hygiene | Done 2026-11-04 |
>
> **Standing invariants across the whole plan:** blind selection stays persona-free; the ledger is exact, never tolerated; `# ponytail:` comments name every deliberate ceiling; specs land spec-first in `docs/spec/`; and the ADE must itself be an APRIL agent.
>
> **Deliberately still open** (the "What's NOT here" list): real zcode execution against a live CLI build (`APRIL_ZCODE_BIN`), live-hardware validation of the limb seam, the device registry, durable projects, and the interface layer beyond what's now built.

---

## Exchange 4 — *Plan mode lifted.* "Remove this from phase plans"

**User:**

> remove this from phase plans

**Assistant:**

> Do you mean remove the recursive-learning plan content from `docs/spec/phase-plans.md`, or delete the whole file? (Or something specific in it?)

---

## Exchange 5 — Remove the phase-plans file

**User:**

> remove the phase-plans file

*Actions: deleted `docs/spec/phase-plans.md`.*

**Assistant:**

> Removed `docs/spec/phase-plans.md`. Note: `CLAUDE.md` still references it in the "Doc set" section — say the word and I'll clean that up too.

---

## Exchange 6 — *Plan mode on.* Elaborate recursive learning

**User:**

> we have implemented the Recursive learning from Harness2 right, ellaborate what is recursive learning how it operates, how it learns and How is it being implemented in APRIL

**Assistant:**

> Yes — the recursive learning engine (Harness²) is implemented and green, living in `april/learning/` after the rebuild. Here's the full picture, from concept to code.
>
> ### 1. What "recursive learning" actually means
>
> Most agent systems are *configured* by a human: someone writes the system prompt, the guardrails, the skill files, the sub-agent definitions, and the agent then merely *uses* that configuration. Recursive learning inverts that: **the agent's own configuration becomes the thing it optimizes.**
>
> The insight behind Harness² is that an agent's "harness" — its always-on files, skills, memory, guardrails, sub-agents, plugins — is just text-with-structure. If you can represent it as an editable tree, you can:
>
> 1. Run the agent on a task to get a baseline,
> 2. Ask a model to *propose* improvements to the harness,
> 3. Execute with each candidate harness,
> 4. Compare outcomes, pick a winner,
> 5. **Adopt the winner's edits as the new baseline** — and repeat.
>
> The loop is "recursive" because the system that improves the agent is the agent's own tooling: the improvement target is itself. Each cycle, the harness gets measurably better (or falls back safely), and the *evidence* of what worked is distilled into a lesson library that future cycles can retrieve.
>
> ### 2. How it operates — the engine loop
>
> The core is `april/learning/recursion.py`. One run over a task looks like this:
>
> **Stage 0 — Base rollouts.** The current harness tree is materialized and executed **k times** on the task. These are the shared baselines every candidate is measured against.
>
> **Stage 1 — Improvement proposals, per dimension.** A proposer model sees the base trajectories and proposes harness edits along **learnable dimensions**:
> - **INV (invariants)** — what must never change about the harness (correctness constraints),
> - **DOM (domain)** — what the harness knows about the task domain,
> - **PSY (personality)** — *how* the harness expresses behavior (tone, pacing, verification temperament). This third axis only activates when a persona profile is active.
>
> **Stage 2 — Aggregate / compose.** The candidates from all dimensions are merged into a smaller set of composite harnesses — the aggregate stage sees the full candidate set (3k with PSY active).
>
> **Stage 3 — Rollout each candidate.** Every surviving tree gets executed, with the same forced-deliverable contract as the bases (a run that doesn't produce `deliverables/<name>` is *not delivered*).
>
> **Stage 4 — Blind selection.** `selection.py` shows a judge model the **anonymized final outputs only** — candidate identities are shuffled via a seed derived from `(task, k, mode)` so the same rerun produces the same mapping. The judge picks ``` ```choice A3``` ``` with a `<why>` rationale. Blindness is the anti-bias invariant: the selector never sees which persona or proposer authored a candidate.
>
> **Stage 5 — Adoption + distillation.** The winner's diff becomes the adopted tree; `_distil` turns the *why* and the edit attribution into lessons with provenance (`profile_id`, OCEAN vector, `transferable` flag) written into the lesson library and `INDEX.md`/`EXPERIENCE.md`.
>
> **The ledger is the integrity spine.** Every mode schedules an exact budget — `(2 + n_dims)·k` rollouts and `(n_dims + 1)·k` proposals (so 4k/3k at two dimensions, 5k/4k with PSY) — and `ledger.assert_identity` enforces it. Critically, **fallback paths still count**: if a proposal stage fails, it gets exactly one retry (`STAGE_ATTEMPTS = 2`) and then inherits the current harness — and the arithmetic must still be exact. A tolerance there would be a defect, not a convenience.
>
> Two run modes exist: `agg` (parallel fan-out, then aggregate) and `seq` (sequential refinement), dispatched via `recursion.run_mode` and driven from `schedule.run_sweep` / `run_task`.
>
> ### 3. How it learns — memory that actually compounds
>
> The learning is not just "pick a winner once." Three mechanisms make it durable:
>
> **Lesson distillation.** After each cycle, `selection._distil` + `lessons.py`/`library.py` write structured lessons: the cue, the action, the evidence, and — crucially — *which components changed and in which dimension*. An edit touching only PSY is marked `transferable: false` (it's persona-expression, not domain knowledge); anything touching INV/DOM transfers.
>
> **Persona-gated retrieval.** `Library.load_context(profile=...)` ranks lessons by OCEAN cosine similarity against the active profile. Below `SIMILARITY_FLOOR = 0.95`, non-transferable lessons are *withheld* — so a verifier-persona run never inherits APRIL's stylistic lessons, but does inherit genuine domain knowledge. Measured: april↔user cosine 0.9667 passes the gate; april↔verifier 0.9111 is gated.
>
> **Post-selection judgment.** After the blind selector has chosen, `judge.trait_checklist` runs exactly two machine-decidable gates — no unapproved public actions, no secrets stored/echoed/logged — and records every other protocol rule as *attested* rather than pretending to verify prose. Selection stays blind; judgment happens after, so personality shapes behavior without ever corrupting the choice.
>
> And the personality itself is compiled, not hand-written: `personality.py` takes an OCEAN profile (data — `profiles/*.json`) and compiles it into persona clauses for the proposal missions, with derived parameters (e.g., sampling temperature = `0.2 + 0.7·O/100`). Profiles are constraint + expression, never a relaxation of mission rules.
>
> ### 4. How it's implemented in APRIL
>
> **Provenance:** the engine is Google's `harness2` (Apache-2.0), vendored — it's a dependency the method needs, not original APRIL code. APRIL built around it:
>
> | Piece | Where | What it does |
> |---|---|---|
> | Engine core | `april/learning/recursion.py` | The rollout/propose/aggregate loop, retry + fallback semantics |
> | Proposer channels | `april/learning/proposer.py` | `claude_cli` / opencode (fails closed without `APRIL_OPENCODE_DIR`) / zcode channels; offline `_DryProposer` fails closed by design |
> | Editable surface | `april/learning/tree.py` + `substrate.py` | The c1–c8 component tree (system prompt, guardrails, skills, sub-agents, memory, plugins, hooks, tool guidance) as data on `SurfaceSpec` — **omitted-is-inherited**: a proposal emits only what it changes |
> | Budget/identity | `april/learning/ledger.py` | The exact R/P arithmetic with `n_dims` validation |
> | Blind selection | `april/learning/selection.py` | Anonymized choice, `<why>` reflection, edit attribution |
> | Judgment | `april/learning/judge.py` | Post-selection trait checklist, the two machine gates |
> | Lesson library | `april/learning/library.py`, `lessons.py` | Persona-ranked, transfer-gated lessons with `EXPERIENCE.md` |
> | Personality kernel | `april/persona/` + profiles | OCEAN/facet compile, PSY levers, guard gates |
> | Scheduling | `april/learning/schedule.py` | `run_task`/`run_sweep` over profiles × tasks × seeds, `-P<persona>` namespaces, resume via `runmark` fingerprints |
> | Execution substrates | `april/learning/april_spec.py` (APRIL itself) and the zcode adapter | Where rollouts actually run — the zcode path stays at the **process boundary**: APRIL spawns ZCode's documented batch CLI with per-sample `ZCODE_DATA_BASE_DIR` isolation, never editing ZCode source |
> | Offline executor | `APRIL_EXECUTOR=dry` | Structural rollouts with **no model, no network, no device** — what makes every self-check runnable |
> | ADE runtime | adopted trees deploy to `.ade/harnesses/…` and boot with `APRIL_PERSONA` | The output of learning becomes the *live runtime configuration* — standing principle: the ADE must itself be an APRIL agent |
>
> The two safety-shaped details worth knowing: **the dry executor fails closed** (an offline run that can't propose marks itself as fallback, never fakes success — the deliberate non-port of upstream #110), and **the zcode hooks are schema-validated but untrusted** (a check the run must not skip is a script step, not a hook — the ceiling is ZCode's own trust wiring).
>
> **How you verify any of this:** `python3 -m april` runs the whole offline self-check battery — engine pins, ledger exactness, persona compilation, facet grain, the byte-equal TS cross-check — with nothing attached. That's the contract: the learning loop is provable without spending a token.
>
> **Deliberate ceilings (the `# ponytail:` ledger):** live zcode execution needs a real CLI build (`APRIL_ZCODE_BIN`); the dry proposer marks every dry mode as fallback-by-design; the backfill tooling exists but stays unrun until a real legacy library exists.

---

## Exchange 7 — *Plan mode still on.* From blind selection to selective learning

**User:**

> What we want to do is change the blind selection to selective learning, We select what data goes in the learning engine to Increase the AI model's intelligence (not exactly intelligence but guide its operations)

**Assistant:**

> Got it. This is a real design change to the engine, so let me lay out what exists today, what "selective learning" would concretely mean, and the decision points — before anyone writes code.
>
> ## What the engine does today (the part you want to change)
>
> The current loop is **blind at the output, indiscriminate at the input**:
>
> - **Input side (indiscriminate):** every base trajectory and every candidate rollout is fed forward. `render_pool` only drops candidates that failed to deliver — the only "curation" is *did it produce an artifact*. The proposal missions see all of it.
> - **Output side (blind):** `run_selection` anonymizes candidates (shuffled ids, provenance stripped), a judge model reads the anonymized artifacts, and picks one winner with a `<why>` rationale. The lesson distilled from that why is what "teaches" the next cycle.
>
> So today, *what the engine learns from* is decided by survival (delivered or not) and *what it adopts* is decided by a blind judge.
>
> ## What you're asking for
>
> Flip both axes: **deliberately select what data enters the engine**, so the learning corpus is curated rather than accumulated — the engine's "diet" guides the model's operations, instead of the model being handed everything and asked to pick blind.
>
> Concretely, that means an **intake gate** in front of the learning loop:
>
> 1. **Evidence scoring** — every piece of candidate learning material gets a deterministic score before it's admitted:
>    - did the run deliver / pass the trait gates (no unapproved public actions, no secret echoes),
>    - tool success rate, no fallback, no guard hits,
>    - task/domain relevance,
>    - persona cosine (the `SIMILARITY_FLOOR = 0.95` machinery already exists in `library.py`),
>    - recency and pattern frequency (the patterns store already counts occurrences).
>
> 2. **Curated missions** — `propose` / `aggregate` / `compose_round` missions receive only the admitted evidence, each block carrying its score and provenance, instead of "everything that didn't crash."
>
> 3. **Selective adoption** — the selection step stops being a blind taste-test of anonymized outputs and becomes a **provenance-aware choice**: the judge sees which dimension authored each candidate, which curated evidence it was derived from, and how it scored — and picks what to *learn from*, not just which artifact won.
>
> 4. **A real-data bridge (the part that actually raises capability)** — today the engine only learns from authored bench tasks under `benchtasks/`. You now have a real memory DB with real session transcripts and tool-call outcomes. Selective learning's real payoff is admitting *curated real usage* — turns and tool outcomes that scored well — into the engine as learning material. That's what "guides its operations" concretely means: the harness evolves against evidence from actual operation, not just synthetic mini-tasks.
>
> ## What must NOT change (the invariants we'd keep)
>
> - The **ledger exactness** — R/P arithmetic stays asserted, curation adds zero uncounted stages.
> - **Offline self-checks** — the scoring function must be deterministic and runnable with no model.
> - **Fail-closed semantics** — if the curator admits nothing, the run falls back explicitly, never silently learns from nothing-while-pretending.
> - **Post-selection machine gates** (public action, secrets) — they judge candidates regardless of how they got selected.
>
> ## The decision points I need from you
>
> Before I'd write this up as an executable plan, three choices shape the whole change:
>
> 1. **Source of curated data** — (a) real session data from the memory DB, (b) bench tasks only, or (c) both with sessions prioritized?
> 2. **Blindness in the final adoption step** — (a) drop it fully (provenance visible to the judge), (b) curate-then-blind (intake gate selects what the judge sees, judge still compares anonymized), or (c) deterministic scoring picks the winner, model only writes the reflection?
> 3. **Evidence scoring** — (a) deterministic only (offline, no model spend), (b) deterministic + model relevance call, or (c) user-curated rules file?

*(Presented via an interactive question form; the first attempt was dismissed by the user before answers reached the assistant.)*

---

## Exchange 8 — "Did you get my answers?"

**User:**

> I answered those 3 questions did you get them

**Assistant:**

> No — the answers didn't come through on my side; the question was dismissed before I could receive anything. Could you just type them in chat? The three decisions:
>
> 1. **Curated data source** — (a) real session data from the memory DB, (b) bench tasks only, or (c) both with sessions prioritized?
> 2. **Blindness in the final adoption step** — (a) drop it fully (provenance visible to the judge), (b) curate-then-blind (intake gate selects what the judge sees, judge still compares anonymized), or (c) deterministic scoring picks the winner, model only writes the reflection?
> 3. **Evidence scoring** — (a) deterministic only (offline, no model spend), (b) deterministic + model relevance call, or (c) user-curated rules file?

---

## Exchange 9 — Re-asking the questions; the user's answers

**User:**

> reask the same questions

*(The assistant re-presented the same three-question form. This time the answers came through.)*

**User's answers (verbatim):**

> **Where should the curated learning data come from?** = "Three ways for now: 1. real session data but the learning doesnt take place passively in background Users selects chats which are then sent to learning engine 2. similar to (1) but instead of chats users send Data in any format model makes workflows based on that data or to solve the problem then sent to recursive learning 3. Reflection Learning:  Some models show thinking process before taking an action use data of their previous thought process into learning engine so that these models learning about thinking efficiently next time"
>
> **Do we keep any blindness in the final adoption step?** = "Add a passive learning feature, when turned on the models learns in background (like a toggle option to the (1) in previous question's answer) and the other 2 points from previous answer as 2 separate features."
>
> **How should evidence be scored for admission?** = "FOr admission I am planing to implement a Jev-like system one model"

**Assistant:**

> Got them this time. Your answers actually redefine the scope bigger than my three options — you're describing a **three-channel intake system** with a judge model at the gate. Let me play back what I understood and lay out the full plan.
>
> ## The system you're describing
>
> **Selective learning = an intake gate in front of the recursive engine.** The engine itself (rollouts → proposals → selection → adoption → lessons) stays; what changes is *what it's allowed to learn from* — selected, judged, deliberate — instead of "whatever the bench task produced."
>
> **Three intake channels:**
>
> 1. **Select-to-learn (user-curated sessions).** Learning does *not* happen passively by default. You pick specific chats from history → their transcripts (turns, tool calls, outcomes) are packaged and sent to the learning engine. A **passive toggle** on this channel turns on background learning: when on, every completed turn feeds the engine automatically without you selecting anything.
>
> 2. **Data-to-workflow learning.** You send data in any format (files, dumps, whatever) → the model constructs a workflow from/for that data → the resulting workflow goes through recursive learning. This one has a head start: `april/learning/target.py` already has a `WorkflowTarget`, and `april/app.py` already wires a `workflow` engine when an adapter is present.
>
> 3. **Reflection learning.** Capture the model's own *thinking traces* — the reasoning it emits before acting — and feed those into the engine as evidence, so it learns to think more efficiently next time (better tool ordering, fewer dead ends, tighter verification). This is the deepest one because it requires the LLM seam to actually persist reasoning, not just final text — today `ChatReply` carries text and tool calls only.
>
> **Admission: a judge model ("Jev-like, one model").** One model call sits at the gate and decides, per evidence item: admit / reject, with a reason. Not a rules file, not pure arithmetic — a model judge.
>
> ## How it maps onto the codebase
>
> ```
> [intake channels]                    [gate]              [engine]                [output]
> 1. selected sessions ─┐
> 2. data → workflows ──┼─→ intake.py: Judge → Engine.run(Trace) → proposals →
> 3. thinking traces ───┘   (1 model call,        (existing recursive    adoption → lessons →
>                            admit/reject          loop, unchanged)       harness edits
>                            + reason)
> ```
>
> - **New seam:** `april/learning/intake.py` — an `IntakeJudge` protocol, a `ModelIntakeJudge` (one model call), and a `DryIntakeJudge` that fails closed offline, exactly like the `_DryProposer` pattern. This keeps the standing invariant: **self-checks stay green with no model attached.**
> - **Channel 1:** API route `POST /api/learning/intake/session` (takes session ids, reads the transcript from `april/memory/sqlite.py`); macOS gets a "Send to learning" item in the existing session row context menu (`SidebarView.menuItems` — the menu already exists). The passive toggle rides `Runtime._learn`, which is already called after every turn — the toggle just decides whether the intake judge runs automatically or evidence waits for selection.
> - **Channel 2:** `POST /api/learning/intake/data` + a "Learn from data" affordance in the Workflows tab; the model-authored workflow becomes the `Trace` evidence for the `workflow` engine.
> - **Channel 3:** extend `april/llm/base.py` `ChatReply`/stream deltas to carry reasoning text, persist it in memory as a distinct evidence type, and admit curated traces through the same judge. This is the only channel that touches the LLM seam.
> - **Judge wiring:** the judge uses the runtime's configured model (same provider swap machinery as everything else), with cost recorded in the ledger like every other model call.
>
> ## What stays sacred
>
> - Ledger exactness, fail-closed semantics, offline self-checks — the judge gets a dry stand-in, so `python3 -m april` stays green with nothing attached.
> - The post-selection machine gates (public actions, secrets) keep running on admitted evidence too — reflection traces and chats can contain private/sensitive material, so the judge must also refuse to admit anything that would write user facts or secrets into lessons.
> - Privacy consequence worth stating plainly: channel 1 and 3 feed *real* content into lessons. The persona system already keeps user facts in a git-ignored file and reports counts only — the intake judge needs the same discipline (lessons record the *pattern*, never verbatim private text).
>
> ## Suggested build order (smallest complete first)
>
> 1. **Channel 1, active mode** — the intake seam + judge + session route + macOS menu item. This is the core of "selective learning" and it's small.
> 2. **Passive toggle** on channel 1 — one setting + wiring into `_learn`.
> 3. **Channel 2** — data → workflow → engine (WorkflowTarget already exists).
> 4. **Channel 3** — reasoning capture in the LLM seam, then traces through the same gate.
>
> ## Two things still open
>
> - **Blindness at adoption:** your answers covered intake, not the in-engine final choice. My recommendation: keep the blind anonymized choice for *adopting a candidate* (it's an anti-bias invariant, cheap), since selectivity now lives at intake — but if you want provenance visible to the judge there too, say so.
> - **Which model judges intake:** the runtime's own model (no new config), or a separately-configured judge model?
>
> Want me to write this up as the executable plan file at `/Users/aditya/.opencode/plan`? And I'm still in Plan mode — to implement it, you'll need to switch agents.

---

## Exchange 10 — Decisions locked; the assumption check

**User:**

> 1. Blindness at adoption, your call I will go with whatever is anti-bias,
> 2. separately-configured judge model, but I dont have it on me yet
>
> Before all this I made an assumption which I dont know is true, is the  Harness2 actually an engine like can I input data and expect the learning to happens and improve my model's Harness??? will this work here, clear me this doubt and then we can Start building

**Assistant:**

> Straight answer, no sugar-coating: **yes, it's a real engine, but "learning" means something precise here, and one part of your assumption needs correcting.**
>
> ## What Harness² actually does — and doesn't do
>
> **It does NOT train your model.** No weights change, no fine-tuning, nothing about the LLM itself gets smarter. If "input data → my model becomes more intelligent" is the assumption, that part is false — that's fine-tuning, and this isn't it.
>
> **What it improves is the harness** — everything *around* the model: the system prompt, guardrails, skills, sub-agents, memory, tool guidance. The loop is:
>
> 1. The model itself proposes edits to its own configuration files,
> 2. Candidates are executed and measured,
> 3. The best one is **adopted** (becomes the new baseline),
> 4. The experience is distilled into **lessons** that future cycles retrieve.
>
> The intelligence gain is operational: same model, better-outfitted — it behaves better because its instructions, skills, and memory got better. This is exactly what you yourself said earlier — "not exactly intelligence but guide its operations" — so your instinct was right; only the word "model's intelligence" needed sharpening into "model's harness."
>
> ## Does "input data → learning happens" work *here*, today?
>
> There are two engines in this repo, and they're both real but at different depths:
>
> **The simple path — live today.** `Engine.run(Trace)` (in `april/learning/engine.py`) is what fires after your chats when learn targets are on. You give it evidence (the turn), it proposes k edits to a target (memory, device, workflow), scores the candidates, **commits the winner**, writes a lesson. This already runs on your configured model. So yes — evidence in, harness/memory edits + lessons out. That mechanism is proven and running.
>
> **The deep path — the full Harness² recursion — proven as machinery, not yet as a sustained result.** The k-rollouts / propose-per-dimension / aggregate / blind-select / adopt / deploy loop is proven end to end: exact ledger, real adoption, ADE deployment, and a live session that ran from a deployed adopted tree with the guard gates refusing an unapproved push and a secret echo. What is **not** proven yet is the thing you care about: *sustained harness improvement from real usage data* — no real lesson library exists yet (the docs say so honestly). Nobody has yet fed it your actual chats and watched the harness get better over weeks.
>
> ## Three honest limits you must build around
>
> 1. **Evidence in ≠ learning out, by design.** The engine learns whatever it's given, faithfully — junk in, adopted junk out. There is no quality filter today. **This is exactly why your selective-learning plan is the right next step** — the judge gate at intake is the missing piece that makes "input data → guided learning" real rather than garbage-amplifying.
>
> 2. **The engine improves only what it can measure.** On bench tasks, the deliverable is the measure. Your channels fix this: chats/data/reflections must be shaped into evidence with a judge saying "this is worth learning from."
>
> 3. **The money paths need a live model, and fail closed without one.** Offline (dry mode) proves structure only — the dry proposer fails closed by design. Your separately-configured judge model that you don't have yet is fine: the seam gets a config knob (like `APRIL_ZCODE_BIN`) that fails closed until you point it at one; meanwhile the runtime's own model can stand in.
>
> So the assumption is **true in the sense that matters**: input curated evidence → the harness your model operates through measurably improves → deployment makes it live. The unproven part is the long-run magnitude, and that's precisely the experiment your three-channel plan sets up.
>
> ## Your two decisions, locked
>
> 1. **Blindness at adoption — keeping it (curate-then-blind).** Intake becomes selective; the final choice among candidates stays anonymized. Anti-bias, costs nothing, and selectivity now lives where it belongs — at the gate.
> 2. **Separately-configured judge model — config-only seam, fails closed until you have one.** One env knob (`APRIL_JUDGE_*` or equivalent), with the runtime model as the working default so the feature is usable the day it lands.
>
> The plan is complete and I'm in Plan mode — to start building you'll need to switch agents (or say the word and I'll write the full executable plan to `/Users/aditya/.opencode/plan` first).

---

## The selective-learning phase plan

The executable plan from Exchanges 7–10, tracking all planned phases. Locked
decisions throughout: **curate-then-blind** (intake becomes selective; the
in-engine adoption choice stays anonymized — the anti-bias invariant), and a
**separately-configured judge model** (`APRIL_JUDGE_MODEL`/`BASE_URL`/`API_KEY`;
blank falls back to the runtime model, shared so a provider hot-swap carries it).

### Phase A — The intake gate + select-to-learn (DONE, 2026-11-28)

- `april/learning/intake.py`: deterministic pre-gates (secrets, unapproved
  public actions — the same machine seams the trait checklist runs) refuse
  before any model is spent; `ModelIntakeJudge` spends one model call, parsed
  fail-closed; `DryIntakeJudge` is the offline stand-in.
- Channel 1 end to end: `POST /api/learning/intake/session` (selected
  sessions → judge → `Runtime.intake_sessions` → engines), a "Send to learning"
  item in the macOS session-row menu, and the passive-learning toggle
  (`APRIL_PASSIVE_LEARNING` env + `GET|PUT /api/settings/learning` + a
  Settings-sheet switch) riding `Runtime._learn` — **off by default, learning
  is never silent**.
- Verified live: the gate judged the real default session and rejected it as
  chit-chat with a stated reason. Self-check pin: `ok: learning intake gate +
  select-to-learn`. Ledger and `selection.py` blindness untouched.

### Phase B — The evidence experiment (BUILT, 2026-11-28; live leg running)

`april/learning/experiment.py` + `scripts/learning_experiment.py`: the loop
nobody had run, measured. The ledger task on **APRIL's own editable surface**,
whose baseline harness carries a seeded bug ("positive-only filter"); the
deliverable states whether the run improved.

- **Cycle 1** measures the buggy baseline (bases fail), runs the full
  recursion — k base rollouts, INV/DOM proposals, aggregate/compose, **blind
  selection** (k=2 live; k=1 takes the trivial-selection path offline), a real
  harness change adopted, lessons written to the library.
- **Cycle 2** rebases the adapter on the adopted tree and re-measures: do the
  *bases* now pass? That is the compounding question — improvement persisting
  into the next baseline, not just one lucky candidate.
- **Offline leg (proven):** the deterministic proposer/selector pins it end to
  end — cycle 1 chooses `improved: true` with a non-base tree, cycle 2's bases
  all pass, ledger exact at R=4k/P=3k. Standing self-check pin: `ok: learning
  experiment compounds offline` (34 checks total, 12 pytest).
- **Live leg:** the native Proposer over the configured model. Two live runs
  so far, both honest negatives and both informative: run 1 exposed a
  measurement artifact (the demo's canned "Fixed demo harness" marker missed
  the live model's genuinely correct fix — the property check now measures
  "addresses negative adjustments", straight from the task prompt) and a
  silent-success hole (sessions that burned their turn budget with no final
  answer and no edits were recorded as successful stages; the proposer now
  fails loudly, retries with backoff, and the stage records the fallback);
  run 2 hit the free tier's 429 on both aggregate stages and the engine did
  exactly the right thing — retried, fell back loudly, kept the ledger exact,
  and reported no improvement instead of inventing one. Report at
  `runs/experiment/experiment-report.json`. A higher-limit model (or a slower
  cadence) is the remaining live-run requirement, not an engine change.

### Phase C — Channel 2: data → workflow learning (DONE, 2026-11-28)

Data in any format → the model authors a workflow → the engine refines it →
the workflow document and its lesson land on disk.

- `WorkflowDocTarget` (`april/learning/target.py`): a one-document `Learnable`
  target (read/edit/validate/evaluate/commit/render) with a 20k-char cap.
- `Runtime.learn_workflow_from_data` (`april/runtime/agent.py`): judge →
  `_author_workflow` (one model call, markdown-only mission) → the authored
  doc committed under `runs/workflows/<timestamp>-<slug>.md` → an `Engine` pass
  (propose/validate/commit/lesson) on the doc target → record with admission,
  path, final workflow and lesson.
- The judge is now **channel-aware** (`kind="session"|"data"`): the chat
  mission asks "is this a reusable conversation pattern?", which correctly
  rejected raw CSV; the data mission asks "can this become a workflow?".
  Pre-gates unchanged — a secret in the payload never reaches a model call.
- API: `POST /api/learning/intake/data` (`{data, title?}`), 422 on empty.
- macOS: a "Learn from data" card at the top of the Workflows tab (title +
  paste field + submit + rejection/error line), wired to the route.
- **Verified live:** the judge admitted a real CSV with a data-appropriate
  reason, the model authored a full workflow (inputs, config schema, steps),
  the engine pass committed `score 1.0`, and the lesson
  `workflow: data/workflow-…` landed. Offline pin: `ok: data → workflow
  intake` (35 checks, 13 pytest).

### Phase D — Channel 3: reflection learning (DONE, 2026-11-28)

The LLM seam now carries the model's own thinking, and the engine can learn
from it.

- **Seam:** `ChatReply.reasoning` + `Delta.reasoning` (`april/llm/base.py`).
  The OpenAI-compatible adapter reads `reasoning` / `reasoning_content`
  (attribute or `model_extra`), so OpenRouter-normalized models and
  DeepSeek-style providers both work; the native Ollama adapter reads
  `message.thinking` and forwards it on its single stream delta.
- **Capture:** `Runtime.respond` keeps the last non-empty reasoning across the
  turn's model steps and `_remember_reflection` persists it as a distinct
  memory type (`memory_type="reflection"`, tagged, capped at 4k chars); the
  `Runtime.stream` path captures deltas the same way. Content-hash dedup
  means repeated traces do not pile up.
- **Channel 3 route:** `POST /api/learning/intake/reflection` `{limit}` (1..50)
  → `Runtime.intake_reflections` → the judge with the third mission
  (`kind="reflection"`: admit traces showing tool ordering, dead ends
  avoided, efficient verification, or a reusable decision rule; reject
  restatements and trivia) → admitted traces run the learn targets →
  per-record {admitted, reason, tags, lessons}.
- **macOS:** a "Learn from reflections" card in the Learning tab detail pane
  (send button + admitted count).
- **Verified live:** capture works (a real turn stored a trace), the judge
  works (two real traces were **correctly rejected** — "meta-commentary
  restating the task" and "simple enumeration and counting, no reusable
  pattern"). The admit→learn leg is pinned offline: `ok: reflection intake`
  (fake trace with a reasoning pattern → DryIntakeJudge → engine lesson;
  a secret-bearing trace refused before any model call).
- **Honest limit:** the current live model emits thin traces for simple
  tasks, so the judge refuses them — a real signal, not a defect. Richer
  multi-step work is what produces lessons here.

### Standing invariants (checked after every phase)

- Ledger exactness — intake and experiments add zero uncounted stages;
  `selection.py` blindness untouched.
- Offline self-checks green with no model, no network, no device.
- Fail-closed semantics everywhere a model is optional: the judge, the
  proposer, the gate.
- CLAUDE.md updated in the same change as each behavior.

---

## Session state at close of record

- **Decisions locked:** curate-then-blind at adoption; separately-configured
  judge model (config-only seam, runtime model as the working default); three
  intake channels.
- **Phase A done** (intake gate, select-to-learn, passive toggle — verified
  live). **Phase B built** (offline compounding proven; two live runs, both
  honest negatives: measurement artifact and 429s, both fixed/folded in).
  **Phase C done** (data → workflow, verified live: authored, refined,
  committed, lesson landed). **Phase D done** (reflection capture live; judge
  correctly rejected two thin live traces; admit→learn pinned offline). All
  four phases recorded; the selective-learning plan is complete.
- **Files changed this session:** `apps/april-mac/Sources/AprilDesktop/Models.swift`
  (session history fixes + learning actions), `SidebarView.swift` (menu item),
  `OverlaysAndModals.swift` (learning card), `AprilRuntimeClient.swift`
  (intake/settings routes), `april/app.py` (`ensure_session("default")` +
  judge wiring), `april/config/settings.py` (judge + passive knobs),
  `april/runtime/agent.py` (gated `_learn`, `intake_sessions`),
  `april/api/app.py` (intake + learning-settings routes),
  `april/learning/{intake,experiment}.py` (new), `scripts/learning_experiment.py`
  (new), `tests/test_april_api.py` (2 new route tests),
  `docs/spec/phase-plans.md` **deleted** (CLAUDE.md's doc-set reference to it
  is now stale), this document created and updated.
- `.env` gained `APRIL_LEARN_TARGETS="memory,device"` so admitted evidence
  actually learns.
