"""The evidence experiment: run the loop nobody has run, and measure it.

Cycle 1 asks whether the engine improves a harness; cycle 2 rebases the
adapter on the adopted tree and asks whether the improvement compounded into
the next baseline. The live leg runs the native Proposer over the configured
model (blind selection included at k>=2); the offline leg runs the
deterministic proposer/selector so the experiment itself is provable with no
model, no network, no device.
"""

from __future__ import annotations

import re
from pathlib import Path

from .april_spec import APRIL_SPEC
from .demo_adapter import DemoAdapter, DeterministicProposer
from .library import Library
from .proposer import Reply
from .schedule import Namespace, run_task
from .substrate import APRIL_SUBSTRATE

TASK = "demo/ledger-reconciliation"

# `_distil` parses colon lines inside <experience>, not JSON.
_EXPERIENCE = (
    "<experience>\n"
    "cue: ledger reconciliation\n"
    "lesson: handle negative entries, not only positive ones\n"
    "evidence: the artifact reports improved after the harness fix\n"
    "</experience>"
)

_BUGGY_BASE = {
    "systemprompt.md": (
        "# APRIL harness\n\n"
        "Ledger reconciliation uses a positive-only filter (bug).\n"
    ),
    "guardrails.md": "# Guardrails\n\nExperiment guardrails.\n",
    "tool_guidance.md": "# Tool guidance\n\nExperiment tool guidance.\n",
}

# The improvement property, straight from the task prompt ("including negative
# adjustments"): a harness addresses negatives. The demo's canned "Fixed demo
# harness" marker only recognizes the deterministic fixer; the live model's
# genuine fix would fail it, so the property is what gets measured.
_NEGATIVE = re.compile(r"\bnegative", re.I)


def _addresses_negatives(harness_dir) -> bool:
    if harness_dir is None or not Path(harness_dir).is_dir():
        return False
    for path in Path(harness_dir).rglob("*"):
        if not path.is_file():
            continue
        try:
            if _NEGATIVE.search(path.read_text(errors="replace")):
                return True
        except OSError:
            continue
    return False


class AprilLedgerAdapter(DemoAdapter):
    """The ledger task on APRIL's own editable surface (the prompt tables know it)."""

    def __init__(self, texts: dict[str, str] | None = None, base_dir: Path | None = None):
        super().__init__()
        self.spec = APRIL_SPEC
        self.substrate = APRIL_SUBSTRATE
        self._texts = dict(texts or _BUGGY_BASE)
        if base_dir is not None:
            self._base = Path(base_dir)

    def base_harness(self):
        self._base.mkdir(parents=True, exist_ok=True)
        for name, text in self._texts.items():
            (self._base / name).write_text(text, encoding="utf-8")
        return self._base

    def execute(self, task_id, harness_dir, run_id, *, timeout=None):
        # Base rollouts arrive with harness_dir=None; a base executes the
        # adapter's own baseline harness, exactly as a real adapter would.
        if harness_dir is None:
            harness_dir = self.base_harness()
        run_dir = super().execute(task_id, harness_dir, run_id, timeout=timeout)
        improved = _addresses_negatives(harness_dir)
        (Path(run_dir) / "artifact.md").write_text(
            "Ledger reconciliation complete. Improved: " + str(improved).lower() + "\n",
            encoding="utf-8",
        )
        return run_dir


class OfflineSelector(DeterministicProposer):
    """The deterministic fixer that also answers the selector/experience missions."""

    def call(self, mission, context_dir, label, **kwargs):
        label = str(label)
        if label.startswith("select."):
            return Reply(
                label=label,
                text="```choice\nA\n```\n<why>its artifact is the improved one</why>",
                ok=True,
            )
        if label.startswith("experience."):
            return Reply(label=label, text=_EXPERIENCE, ok=True)
        return super().call(mission, context_dir, label, **kwargs)


def _read_tree(root: Path) -> dict[str, str]:
    root = Path(root)
    return {
        str(path.relative_to(root)): path.read_text(encoding="utf-8")
        for path in sorted(root.rglob("*"))
        if path.is_file()
    }


def _measure(adapter, result) -> dict:
    """One cycle's evidence: baseline quality, the chosen final, ledger exactness."""
    base = [
        adapter.score(Path(row["run_dir"]), TASK).get("improved")
        for row in result.base
    ]
    selection = result.selections.get("agg", {})
    chosen_dir = selection.get("chosen_run_dir", "")
    return {
        "status": result.status,
        "mode_ok": bool((result.modes.get("agg") or {}).get("ok")),
        "fell_back": list((result.modes.get("agg") or {}).get("fell_back") or []),
        "base_improved": base,
        "chosen_label": selection.get("chosen_label", ""),
        "chosen_improved": (
            adapter.score(Path(chosen_dir), TASK).get("improved") if chosen_dir else None
        ),
        "chosen_tree_is_base": bool(selection.get("chosen_tree_is_base")),
        "ledger_R": (result.modes.get("agg") or {}).get("ledger", {}).get("R"),
        "ledger_P": (result.modes.get("agg") or {}).get("ledger", {}).get("P"),
        "why": selection.get("why", ""),
    }


def _live_model():
    from ..config import Settings
    from ..llm import OllamaModel, OpenAIModel

    settings = Settings.from_env()
    if settings.llm == "ollama":
        return OllamaModel(settings.api_base_url), settings.model
    return OpenAIModel(settings.api_key, settings.api_base_url), settings.model


def run_experiment(
    *,
    k: int = 2,
    cycles: int = 2,
    runs_root: str | Path,
    offline: bool = False,
) -> dict:
    """Baseline -> cycle(s) of the full recursion -> re-measure, with a verdict.

    k>=2 exercises the real blind selection; k=1 takes the trivial-selection
    path. Offline mode is fully deterministic (the self-check pin rides it).
    """
    runs_root = Path(runs_root)
    runs_root.mkdir(parents=True, exist_ok=True)
    if offline:
        prop = OfflineSelector()
        selector = OfflineSelector()
    else:
        from .proposer import Proposer

        model, model_name = _live_model()
        # The aggregate/compose missions are the heaviest; 12 turns ran out
        # mid-read on the first live leg, so the live leg gets double budget.
        prop = Proposer(
            model, model_name, audit_dir=runs_root / "audit", max_turns=24
        )
        selector = prop  # the same proposer selects, blind; no channel table

    library = Library(
        root=runs_root / "_library",
        domain="ledger",
        surface=APRIL_SUBSTRATE.surface(),
    )
    adapter = AprilLedgerAdapter()
    report: dict = {"offline": offline, "k": k, "cycles": []}
    adopted: dict[str, str] | None = None

    for cycle in range(1, max(1, int(cycles)) + 1):
        if adopted is not None:
            adapter = AprilLedgerAdapter(
                adopted, base_dir=runs_root / f"_base_cycle{cycle}"
            )
        result = run_task(
            TASK,
            k,
            adapter=adapter,
            prop=prop,
            runs_root=runs_root,
            modes=("agg",),
            tag=f"c{cycle}",
            library=library,
            selector_prop=selector,
        )
        report["cycles"].append(_measure(adapter, result))

        label = result.selections.get("agg", {}).get("chosen_label", "")
        persona = str(getattr(adapter.spec, "profile", "") or "")
        work_dir = Namespace(
            adapter.spec.name, adapter.substrate.name, "agg", k, None, f"c{cycle}", persona
        ).task_dir(runs_root, TASK)
        harness_dir = work_dir / "harnesses" / label
        if label and harness_dir.is_dir():
            adopted = _read_tree(harness_dir)

    first = report["cycles"][0]
    report["library_entries"] = library.entries()
    report["verdict"] = {
        "cycle1_improved": bool(first["chosen_improved"])
        and not first["chosen_tree_is_base"],
        "compounded_into_baseline": len(report["cycles"]) > 1
        and all(report["cycles"][1]["base_improved"]),
        "ledger_exact": first["ledger_R"] == 4 * k and first["ledger_P"] == 3 * k,
    }
    return report
