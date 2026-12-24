# Copyright (c) 2026- Paschalis Bizopoulos
"""Check the installed command."""

import os
import subprocess
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from pathlib import Path


def test_command_should_write_the_greeting(report_path: Path) -> None:
    """The wrapped command uses the declared runtime tool and output directory."""
    binary = os.environ["PACKAGE_E2E_EXECUTABLE"]
    subprocess.run([binary], check=True)  # noqa: S603 - Installed sample command.
    if report_path.read_text(encoding="utf-8") != "ready\n":
        raise AssertionError(report_path)
