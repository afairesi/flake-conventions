# Copyright (c) 2026- Paschalis Bizopoulos
"""Share the report location across package tests."""

from typing import TYPE_CHECKING

import pytest

if TYPE_CHECKING:
    from pathlib import Path


@pytest.fixture
def report_path(artifact_dir: Path) -> Path:
    """Locate this test's report in the isolated artifact directory."""
    return artifact_dir / "nested/report.txt"
