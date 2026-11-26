"""APRIL's one front door: TUI by default, ``--api`` for the FastAPI server."""

from __future__ import annotations

import argparse
import os
import sys


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(
        prog="april", description="APRIL — an assistant with a body."
    )
    parser.add_argument(
        "--api", action="store_true", help="serve the FastAPI front door"
    )
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument(
        "--port", type=int, default=int(os.getenv("APRIL_API_PORT", "8000"))
    )
    parser.add_argument("--log-level", default="WARNING")
    args = parser.parse_args(argv)
    os.environ["APRIL_LOG_LEVEL"] = args.log_level

    if args.api:
        try:
            import uvicorn

            from ..api.app import create_app

            app = create_app()
        except ImportError as exc:
            print(
                f"This Python is missing the API dependencies ({exc}).\n"
                "Use the project venv:\n"
                "  .venv/bin/python -m april.cli.main --api\n"
                "or install them: pip install -r requirements.txt",
                file=sys.stderr,
            )
            return 1
        uvicorn.run(app, host=args.host, port=args.port)
        return 0

    try:
        from .tui import APRILApp
    except ImportError as exc:
        print(
            f"This Python is missing the TUI dependencies ({exc}).\n"
            "Use the project venv:\n"
            "  .venv/bin/python -m april.cli.main\n"
            "or install them: pip install -r requirements.txt",
            file=sys.stderr,
        )
        return 1

    APRILApp().run()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
