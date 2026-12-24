# Copyright (c) 2026- Paschalis Bizopoulos
"""Locate generator outputs and publish checked files from a sibling staging area."""

import hashlib
import os
import stat
from contextlib import contextmanager
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Generator


def artifact_directory(module: str) -> Path:
    """Locate outputs for a launched command, installed module or source checkout."""
    if directory := os.environ.get("FLAKE_ARTIFACT_DIR", ""):
        return Path(directory)
    package = Path(module).resolve().parent
    route = package / ".flake-artifact"
    if not route.is_file():
        return package / "tmp"
    relative = Path(route.read_text(encoding="utf-8").strip())
    if relative.is_absolute() or ".." in relative.parts or not relative.parts:
        msg = f"Invalid artifact location in {route}"
        raise ValueError(msg)
    return Path.home() / relative


def verify_file(path: Path, expected: str | None = None, *, only: bool = False) -> None:
    """Check a nonempty regular file, its optional digest and exclusive output."""
    try:
        info = path.lstat()
    except FileNotFoundError:
        info = None
    if (
        info is None
        or not stat.S_ISREG(info.st_mode)
        or not info.st_size
        or info.st_nlink != 1
    ):
        msg = f"Expected a nonempty regular file with one link at {path}"
        raise AssertionError(msg)
    if expected is not None:
        with path.open("rb") as stream:
            actual = hashlib.file_digest(stream, "sha256").hexdigest()
        if actual != expected:
            msg = f"{path.name} SHA-256: expected {expected}, got {actual}"
            raise AssertionError(msg)
    if only and list(path.parent.iterdir()) != [path]:
        msg = f"Expected only the published file in {path.parent}"
        raise AssertionError(msg)


@contextmanager
def staged_output(destination: Path, *, expected: str | None = None) -> Generator[Path]:
    """Publish one completed file atomically, retaining its predecessor on failure."""
    destination.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=destination.parent) as directory:
        staged = Path(directory) / destination.name
        yield staged
        verify_file(staged, expected)
        staged.replace(destination)
