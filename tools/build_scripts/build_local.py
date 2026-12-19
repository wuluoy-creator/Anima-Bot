#!/usr/bin/env python3
from __future__ import annotations

import argparse
import sys

from common import host_platform, run
from cli_common import CLI_ARCH_CHOICES


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Build the Anima-Bot Windows App and CLI.")
    parser.add_argument("--products", choices=("app", "cli", "all"), default="all")
    parser.add_argument("--cli-arches", choices=CLI_ARCH_CHOICES, default="host")
    parser.add_argument("--enforce-lockfile", action="store_true")
    parser.add_argument("--check", action="store_true", help="Check the Windows build environment and exit.")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if host_platform() != "windows":
        raise RuntimeError("Use a Windows build host; for Android use build_flutter_android.py")
    if args.check:
        run([sys.executable, "tools/build_scripts/check_build_environment.py", "--products", args.products,
             "--cli-arches", args.cli_arches])
        return 0
    if args.products in ("app", "all"):
        command = [sys.executable, "tools/build_scripts/build_flutter_windows.py"]
        if args.enforce_lockfile:
            command.append("--enforce-lockfile")
        run(command)
    if args.products in ("cli", "all"):
        run([sys.executable, "tools/build_scripts/build_cli_windows.py", "--arches", args.cli_arches])
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"error: {error}", file=sys.stderr)
        raise SystemExit(1)
