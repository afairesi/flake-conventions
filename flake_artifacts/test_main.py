# Copyright (c) 2026- Paschalis Bizopoulos
"""Test shared paths and publication without access to the caller's home."""

import hashlib
from pathlib import Path

import pytest

from flake_artifacts import artifact_directory, staged_output, verify_file


def test_direct_import_should_follow_the_package_route(
    flake_home: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """An installed module uses the same home-relative location as its wrapper."""
    monkeypatch.delenv("FLAKE_ARTIFACT_DIR", raising=False)
    module = str(flake_home / "main.py")
    if Path.home() != Path.cwd() or artifact_directory(module) != flake_home / "tmp":
        raise AssertionError(module)
    route = flake_home / ".flake-artifact"
    route.write_text("example.org/project/module/tmp\n")
    if artifact_directory(module) != flake_home / "example.org/project/module/tmp":
        raise AssertionError(module)
    route.write_text("../outside")
    with pytest.raises(ValueError, match="Invalid artifact"):
        artifact_directory(module)


def test_staging_should_preserve_the_original_until_validation(
    artifact_dir: Path,
) -> None:
    """A missing, corrupt or linked output cannot replace a published file."""
    destination = artifact_directory(__file__) / "data.bin"
    destination.write_bytes(b"old")
    with (
        pytest.raises(AssertionError, match="nonempty"),
        staged_output(destination) as staged,
    ):
        staged.symlink_to(destination)
    with (
        pytest.raises(AssertionError, match="one link"),
        staged_output(destination) as staged,
    ):
        staged.hardlink_to(destination)
    with (
        pytest.raises(AssertionError, match="SHA-256"),
        staged_output(destination, expected="wrong") as staged,
    ):
        staged.write_bytes(b"bad")
    with staged_output(destination) as staged:
        staged.write_bytes(b"new")
        verify_file(destination, hashlib.sha256(b"old").hexdigest())
    verify_file(destination, hashlib.sha256(b"new").hexdigest(), only=True)
    (artifact_dir / "leftover").touch()
    with pytest.raises(AssertionError, match="only"):
        verify_file(destination, only=True)
