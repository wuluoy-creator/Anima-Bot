#!/usr/bin/env python3
"""Build and optionally run the local Windows CLI."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import sys

from common import REPO_ROOT, run


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release", action="store_true")
    parser.add_argument("--no-build", action="store_true", help="Run an existing artifact")
    parser.add_argument("cli_args", nargs=argparse.REMAINDER, help="Arguments to animabot, after --")
    args = parser.parse_args()
    if os.name != "nt":
        raise ValueError("The CLI requires Windows")
    cli = REPO_ROOT / "apps" / "cli"
    if not args.no_build:
        command = ["cargo", "build", "--locked", "--manifest-path", str(cli / "Cargo.toml")]
        if args.release:
            command.append("--release")
        run(command)
    profile = "release" if args.release else "debug"
    target = Path(os.environ.get("CARGO_TARGET_DIR", cli / "target"))
    if not target.is_absolute():
        target = REPO_ROOT / target
    binary = target / profile / "animabot.exe"
    command_args = args.cli_args[1:] if args.cli_args[:1] == ["--"] else args.cli_args
    if command_args:
        os.execv(str(binary), [str(binary), *command_args])
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, RuntimeError) as error:
        print(f"error: {error}", file=sys.stderr)
        raise SystemExit(1)
