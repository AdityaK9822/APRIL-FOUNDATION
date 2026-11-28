"""ESP32 limb telemetry and actuation over HTTP (Tier-1 wire contract)."""

from __future__ import annotations

import json
import os
import urllib.error
import urllib.request

from .base import Device, Telemetry, actuation_denied


class ESP32Devices:
    def __init__(self, devices: list[Device] | None = None, timeout: float = 5.0):
        self._devices = list(devices if devices is not None else _from_env())
        self.timeout = timeout

    def devices(self) -> list[Device]:
        return list(self._devices)

    def _find(self, device_id: str) -> Device | None:
        return next((item for item in self._devices if item.id == device_id), None)

    def read(self, device_id: str) -> Telemetry:
        device = self._find(device_id)
        if device is None:
            return Telemetry(device_id=device_id, ok=False, error="unknown device")
        if not device.address:
            return Telemetry(device_id=device_id, ok=False, error="device has no address")
        return self._call(device, urllib.request.Request(device.address))

    def write(self, device_id: str, command: dict) -> Telemetry:
        device = self._find(device_id)
        if device is None:
            return Telemetry(device_id=device_id, ok=False, error="unknown device")
        if not device.address:
            return Telemetry(device_id=device_id, ok=False, error="device has no address")
        denied = actuation_denied(device)
        if denied:
            return Telemetry(device_id=device_id, ok=False, error=denied)
        request = urllib.request.Request(
            device.address,
            data=json.dumps(command).encode(),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        return self._call(device, request)

    def _call(self, device: Device, request: urllib.request.Request) -> Telemetry:
        try:
            with urllib.request.urlopen(request, timeout=self.timeout) as response:
                raw = response.read().decode("utf-8", "replace")
            payload = json.loads(raw)
        except urllib.error.HTTPError as exc:
            # The limb's own refusal reason is the useful part, not the status line.
            return Telemetry(device_id=device.id, ok=False, error=_reason(exc))
        except Exception as exc:
            return Telemetry(device_id=device.id, ok=False, error=str(exc))
        return Telemetry(
            device_id=device.id,
            ok=True,
            data=payload if isinstance(payload, dict) else {"value": payload},
        )


def _reason(exc: urllib.error.HTTPError) -> str:
    try:
        detail = json.loads(exc.read().decode("utf-8", "replace"))
        return str(detail.get("error") or detail)
    except Exception:
        return str(exc)



def _from_env() -> list[Device]:
    """``APRIL_ESP32_DEVICES="id=url,id=url"`` or bare URLs."""
    raw = os.getenv("APRIL_ESP32_DEVICES", "").strip()
    if not raw:
        return []
    devices: list[Device] = []
    for index, part in enumerate(part for part in raw.split(",") if part.strip()):
        token = part.strip()
        if "=" in token:
            device_id, address = token.split("=", 1)
        else:
            device_id, address = f"esp32-{index + 1}", token
        devices.append(
            Device(
                id=device_id.strip(),
                name=device_id.strip(),
                kind="esp32",
                risk="low",
                address=address.strip(),
            )
        )
    return devices
