"""Serial/USB limbs: one JSON line in, one JSON line out (UART or USB-CDC).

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


# One open per tty path per process: a limb's port is exclusive, and the fd is a
# property of the device, not of the source object (limbs.source_for() builds a
# fresh SerialDevices per call). Keyed by path so two ids on one tty share it.
_OPEN: dict[str, int] = {}


class SerialDevices:
    def __init__(self, devices: list[Device] | None = None, timeout: float = 4.0):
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
            fd = _open_cached(device.address)
            termios.tcflush(fd, termios.TCIFLUSH)
            os.write(fd, (json.dumps(payload) + "\n").encode())
            line = _read_line(fd, self.timeout)
        except OSError as exc:
            _drop(device.address)
            return Telemetry(device_id=device_id, ok=False, error=str(exc))
        if not line:
            return Telemetry(
                device_id=device_id, ok=False, error="device did not answer in time"
            )
        try:
            parsed = json.loads(line)
        except json.JSONDecodeError as exc:
            return Telemetry(device_id=device_id, ok=False, error=f"bad json from device: {exc}")
        if isinstance(parsed, dict) and parsed.get("ok") is False:
            # Same contract as the HTTP limb: a refusal is a failed call with the
            # device's own reason, not a successful read carrying ok=false.
            return Telemetry(
                device_id=device_id,
                ok=False,
                error=str(parsed.get("error") or "device refused the command"),
            )
        return Telemetry(
            device_id=device_id,
            ok=True,
            data=parsed if isinstance(parsed, dict) else {"value": parsed},
        )


def _open(path: str) -> int:
    fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    attrs = termios.tcgetattr(fd)
    # 115200 both ways. macOS has no termios.ISPEED constant, so the portable path
    # is the raw struct index (4/5) — and a CP210x is a real UART, not USB-CDC:
    # without this the port stays at its default rate and the limb's replies are junk.
    attrs[4] = attrs[5] = termios.B115200
    termios.tcsetattr(fd, termios.TCSANOW, attrs)
    tty.setraw(fd)
    return fd


def _open_cached(path: str) -> int:
    fd = _OPEN.get(path)
    if fd is not None:
        return fd
    fd = _open(path)
    # Opening the tty resets a devkit wired for auto-reset, so the first command
    # would land in a booting board. Pay the boot time once: reopening per call
    # would reboot the limb and wipe every pin mode between polls.
    time.sleep(0.8)
    _OPEN[path] = fd
    return fd


def _drop(path: str) -> None:
    fd = _OPEN.pop(path, None)
    if fd is not None:
        try:
            os.close(fd)
        except OSError:
            pass


def _read_line(fd: int, timeout: float) -> str:
    """The first JSON line before the deadline; firmware logs are skipped."""
    deadline = time.monotonic() + timeout
    buffer = b""
    while True:
        while b"\n" in buffer:
            line, buffer = buffer.split(b"\n", 1)
            text = line.decode("utf-8", "replace").strip()
            if text.startswith("{"):
                return text
        remaining = deadline - time.monotonic()
        if remaining <= 0 or not select.select([fd], [], [], remaining)[0]:
            return ""
        chunk = os.read(fd, 4096)
        if not chunk:
            return ""
        buffer += chunk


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
