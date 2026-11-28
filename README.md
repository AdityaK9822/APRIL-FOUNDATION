# APRIL

An assistant with a body — the body is the networked physical world.

APRIL is a Python agent runtime with four seams:

- `april/llm/` — one OpenAI-compatible model backend.
- `april/learning/` — the Harness² recursive loop (propose/probe/compose, blind selection,
  lessons) with a native proposer, plus the intake gate (selective learning).
- `april/tools/` — MCP, skills, hooks, plugins, subagents, builtins (incl. body read/write).
- `april/persona/`, `april/memory/`, `april/body/` — OCEAN persona kernel, one memory store,
  networked limbs (ESP32 HTTP + serial, actuation).

`april/runtime/agent.py` is the composer; `april/app.py` is the only composition root.

## Run

```bash
cp .env.example .env                        # point it at an OpenAI-compatible endpoint
.venv/bin/python -m april                   # offline self-check
.venv/bin/python -m april.cli.main          # Textual TUI
.venv/bin/python -m april.cli.main --api    # FastAPI on 127.0.0.1:8000
```

The TUI/API need the project venv (`textual`, `fastapi`, `uvicorn`); the self-check
is stdlib-only and also runs under system `python3`.

Install the console script:

```bash
pip install -e .
april
```

## Desktop app (macOS)

A native SwiftUI client for the same FastAPI front door, with an explicitly
labelled demo mode when it is offline:

```bash
cd apps/april-mac
./build-app.sh
open dist/APRIL.app
```

No third-party dependencies. Build details, the CLT SDK workaround, the API
contract, keyboard map, and the honest "not wired" list live in
[`docs/frontend.md`](docs/frontend.md).

## Configuration

`.env` / `.env.example`: `OPENAI_API_KEY`, `OPENAI_API_BASE_URL`, `OPENAI_MODEL`,
`APRIL_LLM` (`ollama` uses the native `/api/chat` route and honours the Think
toggle; defaults to `ollama` when the base URL is `:11434`),
`APRIL_PERSONA`, `APRIL_MEMORY_DB`, `APRIL_WORKSPACE`, `APRIL_LEARN_TARGETS`,
`APRIL_ESP32_DEVICES`, `APRIL_SERIAL_DEVICES`, `APRIL_MCP_REGISTRY`,
`APRIL_TRUST_WORKSPACE_HOOKS`, `APRIL_JUDGE_MODEL` (and `_BASE_URL`/`_API_KEY`),
`APRIL_PASSIVE_LEARNING`.

## Layout

```
april/
├── app.py        # composition root
├── runtime/      # the composer (turn sequence)
├── llm/          # model seam
├── learning/     # recursive engine, targets, native proposer, intake gate
├── persona/      # OCEAN kernel, profiles, guards
├── memory/       # one store, extraction, patterns
├── tools/        # MCP, skills, hooks, plugins, subagents, body tools
├── events/       # one bus and logger
├── body/         # networked limbs (HTTP + serial, actuation)
├── api/          # FastAPI front door
├── cli/          # Textual TUI
└── config/       # settings

apps/april-mac/   # native SwiftUI client (see docs/frontend.md)
```

Reference clones live at `docs/Ref/ZCode` and `docs/Ref/harness2` (git-ignored).

## Tests

```bash
.venv/bin/python -m april  # offline self-check
.venv/bin/pytest tests -q  # API + TUI front-door tests
```

The macOS client has no XCTest target; its debug launch self-check covers the
markdown parser, persona temperature, and one demo turn.

## License

See `LICENSE`.
