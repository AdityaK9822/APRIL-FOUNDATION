"""What thinking controls the configured model actually offers.

The composer used to offer a fixed off/low/medium/high for every model, but a
provider only honours the levels it advertises. The picker is therefore built
from the model's own metadata, cheapest source first:

1. the endpoint's ``/models`` row, when it carries reasoning data (OpenRouter
   publishes ``reasoning.supported_efforts``);
2. the models.dev catalogue, which is the same dataset OpenCode reads — NVIDIA,
   OpenAI and friends publish nothing in ``/models`` but are described there;
3. the pre-adaptive set, so a bare endpoint never loses the picker.

``default`` always means "send no reasoning field", so it is safe even for a
model that reasons by default. Ollama is asked directly (``/api/show``).
"""

from __future__ import annotations

import json
import urllib.parse
import urllib.request

# Provider effort names, weakest first. Unknown names keep their own order.
ORDER = ("none", "minimal", "low", "medium", "high", "xhigh", "max")

# What the composer offered before this was adaptive. Last resort only.
FALLBACK = ["default", "low", "medium", "high"]

CATALOG_URL = "https://models.dev/api.json"

# Hosts whose API path does not spell the models.dev provider id.
PROVIDER_HOSTS = {
    "integrate.api.nvidia.com": "nvidia",
    "openrouter.ai": "openrouter",
    "api.openai.com": "openai",
    "api.anthropic.com": "anthropic",
    "api.deepseek.com": "deepseek",
    "api.x.ai": "xai",
    "generativelanguage.googleapis.com": "google",
}

_catalog: dict | None = None


def _ordered(efforts: list[str]) -> list[str]:
    known = [name for name in ORDER if name in efforts]
    extra = [name for name in efforts if name not in ORDER]
    return known + extra


def modes_from_entry(entry: dict | None) -> list[str] | None:
    """``default`` plus the efforts one ``/models`` row advertises.

    ``None`` means the row carries no capability metadata at all, so the caller
    should ask the catalogue instead of guessing.
    """
    if not isinstance(entry, dict):
        return None
    reasoning = entry.get("reasoning")
    params = entry.get("supported_parameters")
    if not isinstance(params, list) and not isinstance(reasoning, dict):
        return None
    params = params or []
    if not isinstance(reasoning, dict):
        return ["default"]  # the provider states this model has no reasoning
    efforts = [
        name for name in reasoning.get("supported_efforts") or [] if isinstance(name, str)
    ]
    if efforts:
        return ["default"] + _ordered(efforts)
    if "reasoning" in params or "reasoning_effort" in params:
        # The model reasons but enumerates no levels: Default, or off when the
        # provider says thinking is not mandatory.
        return ["default"] if reasoning.get("mandatory") else ["default", "off"]
    return ["default"]


def modes_from_catalog(catalog: dict, provider_id: str, model: str) -> list[str] | None:
    """``default`` plus the effort values models.dev lists for this model."""
    if not isinstance(catalog, dict):
        return None
    row = ((catalog.get(provider_id) or {}).get("models") or {}).get(model)
    if not isinstance(row, dict):
        # Model ids are namespaced, so an exact id under another provider is
        # still this model (e.g. a gateway fronting the same weights).
        row = next(
            (
                entry["models"][model]
                for entry in catalog.values()
                if isinstance(entry, dict)
                and isinstance(entry.get("models"), dict)
                and isinstance(entry["models"].get(model), dict)
            ),
            None,
        )
    if not isinstance(row, dict) or not row.get("reasoning"):
        return None
    efforts: list[str] = []
    for option in row.get("reasoning_options") or []:
        if isinstance(option, dict) and option.get("type") == "effort":
            efforts += [value for value in option.get("values") or [] if isinstance(value, str)]
    # ponytail: budget_tokens options are not a level; levels only until the
    # composer can carry a token budget.
    return (["default"] + _ordered(efforts)) if efforts else ["default"]


def modes_from_ollama(capabilities: list[str] | None) -> list[str]:
    # Ollama's native ``think`` is a boolean for every model; level strings
    # exist only for a few (gpt-oss), so only the boolean is offered.
    # ponytail: no per-model levels; upgrade when Ollama exposes them in /api/show.
    return ["default", "off"] if "thinking" in (capabilities or []) else ["default"]


def provider_id(base_url: str) -> str:
    """The models.dev key for an endpoint, from its host."""
    host = urllib.parse.urlsplit(base_url or "").hostname or ""
    if host in PROVIDER_HOSTS:
        return PROVIDER_HOSTS[host]
    return host.split(".")[0] if host else ""


def _get_json(url: str, payload: dict | None = None, api_key: str = "", timeout: float = 10.0):
    headers = {"User-Agent": "april-runtime/1.0"}
    if payload is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(
        url, data=None if payload is None else json.dumps(payload).encode(), headers=headers
    )
    if api_key:
        req.add_header("Authorization", "Bearer " + api_key)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read() or b"{}")


def catalog() -> dict:
    """models.dev, fetched once per process. A failure is just an empty map."""
    # shortcut: the whole catalogue (~2 MB) is downloaded and held in memory;
    # a per-provider endpoint upstream would make this cheap, until then it is
    # one request per app run, off the boot path.
    global _catalog
    if _catalog is None:
        try:
            _catalog = _get_json(CATALOG_URL)
        except Exception:
            _catalog = {}
    return _catalog


def for_model(provider: str, base_url: str, api_key: str, model: str) -> dict:
    """The picker's modes for one configured model. Network failure falls back."""
    base = (base_url or "").rstrip("/")
    modes: list[str] | None = None
    try:
        if provider == "ollama":
            host = base[: -len("/v1")] if base.endswith("/v1") else base
            data = _get_json(host + "/api/show", {"model": model})
            modes = modes_from_ollama(data.get("capabilities") or [])
        else:
            data = _get_json(base + "/models", api_key=api_key)
            entry = next(
                (row for row in data.get("data", []) if row.get("id") == model), None
            )
            modes = modes_from_entry(entry)
    except Exception:
        modes = None
    if modes is None:
        try:
            modes = modes_from_catalog(catalog(), provider_id(base), model)
        except Exception:
            modes = None
    return {"provider": provider, "model": model, "modes": modes or list(FALLBACK)}


def demo() -> None:
    """Assert-shaped self-check, runnable offline: `python3 -m april.llm.capabilities`."""
    gpt5 = {
        "id": "openai/gpt-5",
        "supported_parameters": ["reasoning", "reasoning_effort"],
        "reasoning": {
            "mandatory": True,
            "supported_efforts": ["high", "medium", "low", "minimal"],
            "default_effort": "medium",
        },
    }
    assert modes_from_entry(gpt5) == ["default", "minimal", "low", "medium", "high"]
    claude = {
        "id": "anthropic/claude-sonnet-4.5",
        "supported_parameters": ["reasoning"],
        "reasoning": {"mandatory": False},
    }
    assert modes_from_entry(claude) == ["default", "off"]
    plain = {"id": "meta/llama", "supported_parameters": ["tools", "temperature"]}
    assert modes_from_entry(plain) == ["default"]
    assert modes_from_entry({"id": "gpt-4o"}) is None  # no metadata at all
    assert modes_from_entry(None) is None

    # models.dev rows: effort options become levels, budget-only rows just Default.
    catalogue = {
        "nvidia": {
            "models": {
                "nvidia/nemotron": {
                    "reasoning": True,
                    "reasoning_options": [
                        {"type": "effort", "values": ["none", "medium", "high"]},
                        {"type": "budget_tokens", "min": -1, "max": 32768},
                    ],
                },
                "nvidia/plain": {"reasoning": False},
                "nvidia/budget": {
                    "reasoning": True,
                    "reasoning_options": [{"type": "budget_tokens", "max": 100}],
                },
            }
        },
        "openai": {"models": {"gateway-copy": {"reasoning": True, "reasoning_options": [
            {"type": "effort", "values": ["low", "high"]}
        ]}}},
    }
    assert modes_from_catalog(catalogue, "nvidia", "nvidia/nemotron") == [
        "default", "none", "medium", "high"
    ]
    assert modes_from_catalog(catalogue, "nvidia", "nvidia/plain") is None
    assert modes_from_catalog(catalogue, "nvidia", "nvidia/budget") == ["default"]
    # A namespaced id found under another provider is still that model.
    assert modes_from_catalog(catalogue, "nvidia", "gateway-copy") == ["default", "low", "high"]
    assert modes_from_catalog(catalogue, "nvidia", "absent") is None

    assert provider_id("https://integrate.api.nvidia.com/v1") == "nvidia"
    assert provider_id("https://openrouter.ai/api/v1") == "openrouter"
    assert provider_id("http://localhost:11434/v1") == "localhost"
    assert provider_id("") == ""
    assert modes_from_ollama(["completion", "thinking"]) == ["default", "off"]
    assert modes_from_ollama(["completion"]) == ["default"]
    print("ok: intelligence modes")


if __name__ == "__main__":
    demo()
