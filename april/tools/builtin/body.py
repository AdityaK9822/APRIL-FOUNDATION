"""Body tools: the agent's senses and hands over the DeviceSource seam."""

from __future__ import annotations

import json
from dataclasses import asdict

from ...body import DeviceSource, Telemetry
from ..base import ToolResult, ToolSchema


class BodyTool:
    def __init__(self, devices: DeviceSource):
        self._devices = devices

    def schemas(self) -> list[ToolSchema]:
        return [
            ToolSchema(
                name="body_read",
                description=(
                    "Read a limb's telemetry. Omit device_id to list every known limb "
                    "with its kind, risk level and address. A limb's reply carries its "
                    "own state, e.g. an ESP32's `pins` list (pin, mode, level, ADC, PWM)."
                ),
                parameters={
                    "type": "object",
                    "properties": {
                        "device_id": {
                            "type": "string",
                            "description": "Limb id from the body list, e.g. 'esp32-1'.",
                        }
                    },
                    "required": [],
                },
            ),
            ToolSchema(
                name="body_write",
                description=(
                    "Command a limb; the reply is its post-command state. The reference "
                    "ESP32 firmware speaks {\"pin\":2,\"state\":\"high\"|\"low\"|\"toggle\"}, "
                    "{\"pin\":2,\"mode\":\"output\"|\"input\"|\"input_pullup\"|\"input_pulldown\"}, "
                    "{\"pin\":2,\"pwm\":0-255} (5 kHz, 8-bit), or {\"pins\":[...]} to apply "
                    "several in order. Read the limb first: its `pins` list is the "
                    "controllable surface (input-only pins refuse drive commands)."
                ),
                parameters={
                    "type": "object",
                    "properties": {
                        "device_id": {
                            "type": "string",
                            "description": "Limb id from the body list.",
                        },
                        "command": {
                            "type": "object",
                            "description": "Command for the limb, e.g. {\"pin\": 2, \"state\": \"high\"}.",
                        },
                    },
                    "required": ["device_id", "command"],
                },
            ),
        ]

    def dispatch(self, name: str, args: dict) -> ToolResult | None:
        if name not in ("body_read", "body_write"):
            return None
        if name == "body_read":
            device_id = str(args.get("device_id") or "")
            if not device_id:
                listing = json.dumps(
                    [asdict(device) for device in self._devices.devices()]
                )
                return ToolResult(True, listing)
            return _render(self._devices.read(device_id))
        command = args.get("command")
        device_id = str(args.get("device_id") or "")
        if not device_id:
            return ToolResult(False, "Error: device_id is required")
        if not isinstance(command, dict):
            return ToolResult(False, "Error: command must be an object")
        return _render(self._devices.write(device_id, command))


def _render(telemetry: Telemetry) -> ToolResult:
    if not telemetry.ok:
        return ToolResult(False, f"Error: {telemetry.error}")
    return ToolResult(True, json.dumps(telemetry.data))
