#!/usr/bin/env python3
"""Run the Darwin CI checks without activating a system or writing result links."""
import json
import platform
import subprocess
import sys


def run(*args):
    print("+", " ".join(args), flush=True)
    subprocess.run(args, check=True)


def main():
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        sys.exit("ci-nix requires an Apple Silicon macOS host (aarch64-darwin)")
    run("nix", "flake", "check", "--no-write-lock-file")
    names = json.loads(subprocess.check_output([
        "nix", "eval", "--no-write-lock-file", "--json", ".#darwinConfigurations",
        "--apply", "builtins.attrNames",
    ], text=True))
    if not isinstance(names, list) or not names or not all(isinstance(n, str) and n for n in names):
        sys.exit("Expected at least one named Darwin configuration")
    for name in names:
        # Quote the attribute to preserve names with dots or other special characters.
        attr = ".#darwinConfigurations." + json.dumps(name) + ".system"
        run("nix", "build", "--no-write-lock-file", "--no-link", attr)


if __name__ == "__main__":
    main()
