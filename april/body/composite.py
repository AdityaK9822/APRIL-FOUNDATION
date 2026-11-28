"""Several device sources presented as one body."""

from __future__ import annotations

from .base import Device, DeviceSource, Telemetry


class CompositeDevices:
    def __init__(self, sources: list[DeviceSource]):
        # Public: the API finds the limb registry through this list.
        self.sources = list(sources)

    def devices(self) -> list[Device]:
        return [device for source in self.sources for device in source.devices()]

    def _source_for(self, device_id: str) -> DeviceSource | None:
        for source in self.sources:
            if any(device.id == device_id for device in source.devices()):
                return source
        return None

    def read(self, device_id: str) -> Telemetry:
        source = self._source_for(device_id)
        if source is None:
            return Telemetry(device_id=device_id, ok=False, error="unknown device")
        return source.read(device_id)

    def write(self, device_id: str, command: dict) -> Telemetry:
        source = self._source_for(device_id)
        if source is None:
            return Telemetry(device_id=device_id, ok=False, error="unknown device")
        return source.write(device_id, command)
