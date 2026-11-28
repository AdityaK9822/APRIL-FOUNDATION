"""Built-in tools: shell + workspace files + body, one source."""

from __future__ import annotations

from pathlib import Path

from ..base import ToolResult, ToolSchema
from .body import BodyTool
from .files import FilesTool
from .shell import ShellTool


class BuiltinSource:
    name = "builtin"

    def __init__(self, workspace: str | Path | None = None, devices=None):
        self.shell = ShellTool()
        self.files = FilesTool(workspace)
        self.body = BodyTool(devices) if devices is not None else None

    def schemas(self) -> list[ToolSchema]:
        schemas = [self.shell.schema(), *self.files.schemas()]
        if self.body is not None:
            schemas.extend(self.body.schemas())
        return schemas

    def dispatch(self, name: str, args: dict) -> ToolResult | None:
        if name == self.shell.name:
            return self.shell.dispatch(args)
        if self.body is not None:
            result = self.body.dispatch(name, args)
            if result is not None:
                return result
        return self.files.dispatch(name, args)

    def context(self) -> str:
        return ""
