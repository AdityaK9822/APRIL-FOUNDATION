"""Serial/USB limbs: one JSON line in, one JSON line out (UART over USB-CDC).

Env: ``APRIL_SERIAL_DEVICES="id=/dev/cu.usbserial-X,id=/dev/cu.usbmodem-Y"``.
"""

from __future__ import annotations

import json
import os
import select
import termios
import time
import tty

from .base import Device, Telemetry, actuation_denied


class SerialDevices:
    def __init__(self, devices: list[Device] | None = None, timeout: float = 2.0):
        self._devices = list(devices if devices is not None else _from_env())
        self.timeout = timeout

    def devices(self) -> list[Device]:
        return list(self._devices)

    def _find(self, device_id: str) -> Device | None:
        return next((item for item in self._devices if item.id == device_id), None)

    def read(self, device_id: str) -> Telemetry:
        return self._exchange(device_id, {"cmd": "status"})

    def write(self, device_id: str, command: dict) -> Telemetry:
        device = self._find(device_id)
        if device is not None:
            denied = actuation_denied(device)
            if denied:
                return Telemetry(device_id=device_id, ok=False, error=denied)
        return self._exchange(device_id, command)

    def _exchange(self, device_id: str, payload: dict) -> Telemetry:
        device = self._find(device_id)
        if device is None:
            return Telemetry(device_id=device_id, ok=False, error="unknown device")
        if not device.address:
            return Telemetry(device_id=device_id, ok=False, error="device has no address")
        try:
            fd = _open(device.address)
        except OSError as exc:
            return Telemetry(device_id=device_id, ok=False, error=str(exc))
        try:
            termios.tcflush(fd, termios.TCIFLUSH)
            os.write(fd, (json.dumps(payload) + "\n").encode())
            line = _read_line(fd, self.timeout)
        except OSError as exc:
            return Telemetry(device_id=device_id, ok=False, error=str(exc))
        finally:
            os.close(fd)
        if not line:
            return Telemetry(
                device_id=device_id, ok=False, error="device did not answer in time"
            )
        try:
            parsed = json.loads(line)
        except json.JSONDecodeError as exc:
            return Telemetry(device_id=device_id, ok=False, error=f"bad json from device: {exc}")
        return Telemetry(
            device_id=device_id,
            ok=True,
            data=parsed if isinstance(parsed, dict) else {"value": parsed},
        )


def _open(path: str) -> int:
    fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    attrs = termios.tcgetattr(fd)
    # shortcut: USB-CDC ignores baud; real UART pins need B115200 applied here.
    for index in (getattr(termios, "ISPEED", None), getattr(termios, "OSPEED", None)):
        if isinstance(index, int) and 0 <= index < len(attrs):
            attrs[index] = termios.B115200
    termios.tcsetattr(fd, termios.TCSANOW, attrs)
    tty.setraw(fd)
    return fd


def _read_line(fd: int, timeout: float) -> str:
    deadline = time.monotonic() + timeout
    buffer = b""
    while b"\n" not in buffer:
        remaining = deadline - time.monotonic()
        if remaining <= 0 or not select.select([fd], [], [], remaining)[0]:
            return ""
        chunk = os.read(fd, 4096)
        if not chunk:
            return ""
        buffer += chunk
    return buffer.split(b"\n", 1)[0].decode("utf-8", "replace").strip()


def _from_env() -> list[Device]:
    """``APRIL_SERIAL_DEVICES="id=/dev/path,id=/dev/path"`` or bare paths."""
    raw = os.getenv("APRIL_SERIAL_DEVICES", "").strip()
    if not raw:
        return []
    devices: list[Device] = []
    for index, part in enumerate(part for part in raw.split(",") if part.strip()):
        token = part.strip()
        if "=" in token:
            device_id, address = token.split("=", 1)
        else:
            device_id, address = f"serial-{index + 1}", token
        devices.append(
            Device(
                id=device_id.strip(),
                name=device_id.strip(),
                kind="serial",
                risk="low",
                address=address.strip(),
            )
        )
    return devices
