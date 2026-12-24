# Copyright (c) 2026- Paschalis Bizopoulos
"""Build a manuscript in the directory containing its generated figures and tables."""

import shutil
import subprocess
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Iterable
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
