"""File-backed limb registry — add/remove limbs without a restart.

Storage: one JSON document at `.ade/limbs.json` (git-ignored runtime state).
Path resolution follows the MCP registry:

1. `APRIL_LIMB_REGISTRY` — explicit path override;
2. `APRIL_ADE_ROOT/limbs.json`;
3. `.ade/limbs.json`.

Env-registered limbs (`APRIL_ESP32_DEVICES`, `APRIL_SERIAL_DEVICES`) stay
deployment config and are *not* written here; the Body tab lists both and
refuses to delete the env ones. A limb added here is a `DeviceSource`, so
`body_read`/`body_write` see it on the next call — no restart.

# ponytail: one local file, process lock, no multi-writer story. Ceiling:
# two backends sharing one registry file.
"""

from __future__ import annotations

import glob
import json
import os
import re
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional

from .base import RISK_LEVELS, Device, DeviceSource, Telemetry
from .esp32 import ESP32Devices
from .serial import SerialDevices

TRANSPORTS = ("http", "serial")
REGISTRY_VERSION = 1

_ID_RX = re.compile(r"[^a-z0-9._-]+")


class LimbError(Exception):
    """A registry operation was refused; str(e) is UI-presentable."""


class UnknownLimb(LimbError):
    pass


class DuplicateLimb(LimbError):
    pass


def limb_id(name: str) -> str:
    """URL- and tool-safe id: lowercase, single separators, no leading dot."""
    slug = _ID_RX.sub("-", str(name or "").strip().lower())
    return re.sub(r"-{2,}", "-", slug).strip("-.")


def validate_limb(record: Dict[str, Any]) -> List[str]:
    """Return the problems in one limb record (pure)."""
    errors: List[str] = []
    known = {"id", "name", "transport", "address", "risk", "created_at"}
    unknown = sorted(set(record) - known)
    if unknown:
        errors.append(f"unknown field(s): {', '.join(unknown)}")
    if not str(record.get("name") or "").strip():
        errors.append("name is required")
    transport = record.get("transport")
    if transport not in TRANSPORTS:
        errors.append(f"transport must be one of {TRANSPORTS}")
    address = str(record.get("address") or "").strip()
    if not address:
        errors.append("address is required")
    elif transport == "http" and not address.startswith(("http://", "https://")):
        errors.append("http transport requires an address starting http:// or https://")
    elif transport == "serial" and not address.startswith("/"):
        errors.append("serial transport requires an absolute device path, e.g. /dev/cu.usbmodem1101")
    if record.get("risk", "low") not in RISK_LEVELS:
        errors.append(f"risk must be one of {RISK_LEVELS}")
    return errors


def source_for(device: Device, timeout: float = 5.0) -> DeviceSource:
    """The one dispatch rule: http(s) addresses are HTTP limbs, the rest serial."""
    if device.address.startswith(("http://", "https://")):
        return ESP32Devices([device], timeout=timeout)
    return SerialDevices([device], timeout=timeout)


def serial_ports() -> List[str]:
    """Candidate USB ttys, so nobody has to guess `/dev/cu.usbmodem1101`.

    ESP32 boards enumerate as CP210x (`usbserial`/`SLAB`), CH340
    (`wchusbserial`) or the native USB-CDC bridge (`usbmodem`); Linux exposes
    `ttyUSB*`/`ttyACM*`.

    # ponytail: the list is a glob, not a probe — opening each port to identify
    # the board would steal it from whatever is using it. Ceiling: a board whose
    # driver uses a name outside these patterns; type the path by hand.
    """
    patterns = (
        "/dev/cu.usbmodem*",
        "/dev/cu.usbserial*",
        "/dev/cu.wchusbserial*",
        "/dev/cu.SLAB*",
        "/dev/ttyUSB*",
        "/dev/ttyACM*",
    )
    return sorted({path for pattern in patterns for path in glob.glob(pattern)})


class LimbRegistry:
    """CRUD over the on-disk limb registry, and a `DeviceSource` over its rows."""

    def __init__(self, path: Optional[Path | str] = None) -> None:
        self.path = Path(
            path
            if path is not None
            else os.getenv("APRIL_LIMB_REGISTRY", "").strip()
            or _default_registry_path()
        )
        self._lock = threading.RLock()

    # -- disk ---------------------------------------------------------------

    def _read(self) -> Dict[str, Any]:
        if not self.path.is_file():
            return {"version": REGISTRY_VERSION, "limbs": []}
        try:
            doc = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            raise LimbError(f"limb registry unreadable ({self.path}): {exc}") from exc
        if not isinstance(doc, dict) or not isinstance(doc.get("limbs"), list):
            raise LimbError(
                f"limb registry corrupt ({self.path}): expected an object with a 'limbs' list"
            )
        if not all(isinstance(row, dict) for row in doc["limbs"]):
            raise LimbError(f"limb registry corrupt ({self.path}): entries must be objects")
        return {"version": doc.get("version", REGISTRY_VERSION), "limbs": doc["limbs"]}

    def _write(self, doc: Dict[str, Any]) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix(self.path.suffix + ".tmp")
        tmp.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
        os.replace(tmp, self.path)  # atomic on POSIX

    # -- CRUD ---------------------------------------------------------------

    def records(self) -> List[Dict[str, Any]]:
        with self._lock:
            return [dict(row) for row in self._read()["limbs"]]

    def get(self, device_id: str) -> Dict[str, Any]:
        with self._lock:
            for row in self._read()["limbs"]:
                if row.get("id") == device_id:
                    return dict(row)
        raise UnknownLimb(f"unknown limb id: {device_id!r}")

    def add(
        self,
        *,
        name: str,
        transport: str,
        address: str,
        risk: str = "low",
        taken: Iterable[str] = (),
    ) -> Dict[str, Any]:
        record = {
            "name": str(name or "").strip(),
            "transport": transport,
            "address": str(address or "").strip(),
            "risk": risk,
        }
        errors = validate_limb(record)
        if errors:
            raise LimbError("; ".join(errors))
        sid = limb_id(record["name"])
        if not sid:
            raise LimbError("name must contain at least one [a-z0-9] character")
        record["id"] = sid
        record["created_at"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
        with self._lock:
            doc = self._read()
            clashes = {row.get("id") for row in doc["limbs"]} | set(taken)
            if sid in clashes:
                raise DuplicateLimb(f"a limb with id {sid!r} already exists")
            doc["limbs"].append(record)
            self._write(doc)
        return record

    def delete(self, device_id: str) -> bool:
        with self._lock:
            doc = self._read()
            before = len(doc["limbs"])
            doc["limbs"] = [row for row in doc["limbs"] if row.get("id") != device_id]
            if len(doc["limbs"]) == before:
                raise UnknownLimb(f"unknown limb id: {device_id!r}")
            self._write(doc)
        return True

    # -- DeviceSource --------------------------------------------------------

    def devices(self) -> List[Device]:
        return [
            Device(
                id=str(row["id"]),
                name=str(row.get("name") or row["id"]),
                kind="esp32" if row.get("transport") == "http" else "serial",
                risk=str(row.get("risk", "low")),
                address=str(row.get("address", "")),
            )
            for row in self.records()
        ]

    def read(self, device_id: str) -> Telemetry:
        device = self._find(device_id)
        if device is None:
            return Telemetry(device_id=device_id, ok=False, error="unknown device")
        return source_for(device).read(device.id)

    def write(self, device_id: str, command: dict) -> Telemetry:
        device = self._find(device_id)
        if device is None:
            return Telemetry(device_id=device_id, ok=False, error="unknown device")
        return source_for(device).write(device.id, command)

    def _find(self, device_id: str) -> Optional[Device]:
        return next((device for device in self.devices() if device.id == device_id), None)


def _default_registry_path() -> Path:
    root = os.getenv("APRIL_ADE_ROOT", "").strip()
    return (Path(root) if root else Path(".ade")) / "limbs.json"


# -- house style: runnable check -------------------------------------------


def demo() -> None:
    """Assert-shaped self-check, runnable offline: `python3 -m april.body.limbs`."""
    import tempfile

    with tempfile.TemporaryDirectory() as td:
        reg = LimbRegistry(Path(td) / "limbs.json")
        assert reg.records() == [] and reg.devices() == []

        rec = reg.add(name="Bench Lamp", transport="http", address="http://127.0.0.1:9/")
        assert rec["id"] == "bench-lamp" and rec["risk"] == "low"
        assert [d.id for d in reg.devices()] == ["bench-lamp"]
        assert reg.devices()[0].kind == "esp32"

        for record, fragment in (
            ({"name": "x", "transport": "http", "address": "ftp://x"}, "http://"),
            ({"name": "x", "transport": "serial", "address": "usb0"}, "absolute"),
            ({"name": "x", "transport": "wifi", "address": "/dev/x"}, "transport"),
            ({"name": "", "transport": "http", "address": "http://x"}, "name"),
            ({"name": "x", "transport": "http", "address": "http://x", "risk": "huge"}, "risk"),
            ({"name": "x", "transport": "http", "address": "http://x", "colour": 1}, "unknown"),
        ):
            errors = validate_limb(record)
            assert any(fragment in e for e in errors), (record, errors)

        try:
            reg.add(name="Bench Lamp", transport="serial", address="/dev/x")
            raise AssertionError("expected duplicate refusal")
        except DuplicateLimb:
            pass
        try:
            reg.add(name="Other", transport="http", address="http://x", taken={"other"})
            raise AssertionError("expected cross-source duplicate refusal")
        except DuplicateLimb:
            pass
        try:
            reg.delete("missing")
            raise AssertionError("expected unknown id")
        except UnknownLimb:
            pass

        # persistence across instances, and an unreachable read fails honestly
        reg2 = LimbRegistry(reg.path)
        assert [d.id for d in reg2.devices()] == ["bench-lamp"]
        assert not reg2.read("bench-lamp").ok
        assert not reg2.read("missing").ok
        assert isinstance(serial_ports(), list)
        assert reg2.delete("bench-lamp") is True and reg2.records() == []
    print("ok: limb registry")


if __name__ == "__main__":
    demo()
