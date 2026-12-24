# Copyright (c) 2026- Paschalis Bizopoulos
"""Check the output directory used by the imported package."""

from typing import TYPE_CHECKING

import summary

# isort: split
from flake_artifacts import artifact_directory

if TYPE_CHECKING:
    from pathlib import Path

    import pytest


def test_directory_should_match_the_installed_package(
    artifact_dir: Path,
    monkeypatch: pytest.MonkeyPatch,
    report_path: Path,
) -> None:
    """The package route is available even outside its executable."""
    summary.main()
    if report_path.read_text(encoding="utf-8") != "ready\n":
        raise AssertionError(artifact_dir)
    monkeypatch.delenv("FLAKE_ARTIFACT_DIR")
    if artifact_directory(summary.__file__) != artifact_dir:
        raise AssertionError(artifact_dir)
