#!/usr/bin/env python3
# Copyright (c) 2026- Paschalis Bizopoulos
"""Publish the result of a command supplied by the package wrapper."""

import shutil
import subprocess

from shared import GREETING

# isort: split
from flake_artifacts import artifact_directory, staged_output


def main() -> None:
    """Write a small file in a nested directory."""
    hello = shutil.which("hello")
    if hello is None:
        msg = "missing runtime dependency"
        raise RuntimeError(msg)
    with staged_output(artifact_directory(__file__) / "nested/report.txt") as staged:
        staged.write_bytes(
            subprocess.check_output([hello, "--greeting", GREETING])  # noqa: S603
        )
