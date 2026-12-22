# Copyright (c) 2026- Paschalis Bizopoulos
"""Build a manuscript in the directory containing its generated figures and tables."""

import hashlib
import shutil
import subprocess
from contextlib import chdir
from typing import TYPE_CHECKING
from unittest.mock import patch

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable
    from pathlib import Path

LATEXMK = "latexmk"


def compile_pdf(
    source: Path,
    work: Path,
    *,
    document: str = "ms.tex",
    assets: Iterable[str] = ("ms.bib",),
) -> Path:
    """Stage selected resources beside generated assets and compile the document."""
    work.mkdir(parents=True, exist_ok=True)
    for name in (document, *assets):
        destination = work / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        if (source / name).resolve() != destination.resolve():
            shutil.copy2(source / name, destination)
    subprocess.run(  # noqa: S603 - The package pins the LaTeX toolchain.
        [LATEXMK, "-pdf", document], cwd=work, check=True
    )
    return (work / document).with_suffix(".pdf")


def check_pdf(
    generate: Callable[[], object],
    home: Path,
    pdf: Path,
    expected: str,
    *,
    only: bool = False,
) -> None:
    """Run a smoke generator in an isolated home and check its published output."""
    with chdir(home), patch.dict("os.environ", HOME=str(home)):
        generate()
    if only and list(pdf.parent.iterdir()) != [pdf]:
        msg = f"Expected only the published manuscript in {pdf.parent}"
        raise AssertionError(msg)
    actual = hashlib.sha256(pdf.read_bytes()).hexdigest()
    if actual != expected:
        msg = f"{pdf.name} SHA-256: expected {expected}, got {actual}"
        raise AssertionError(msg)
