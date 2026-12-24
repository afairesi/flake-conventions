# Copyright (c) 2026- Paschalis Bizopoulos
"""Test compilation with a generated input."""

from typing import TYPE_CHECKING

from manuscript import compile_pdf

if TYPE_CHECKING:
    from pathlib import Path


def test_compilation_should_use_generated_assets(tmp_path: Path) -> None:
    """Compile a real custom document with no bibliography."""
    work = tmp_path / "paper"
    work.mkdir()
    (tmp_path / "report.tex").write_text(
        r"\documentclass{article}\begin{document}\input{figure}\end{document}"
    )
    (work / "figure.tex").write_text("Generated result")
    pdf = compile_pdf(tmp_path, work, document="report.tex", assets=())
    if not pdf.read_bytes().startswith(b"%PDF"):
        raise AssertionError(pdf)
