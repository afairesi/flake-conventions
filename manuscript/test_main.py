# Copyright (c) 2026- Paschalis Bizopoulos
"""Test compilation with a generated input and isolated output checks."""

import hashlib
from pathlib import Path

import pytest

from manuscript import check_pdf, compile_pdf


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


def test_smoke_should_check_the_digest_and_optional_output_set(tmp_path: Path) -> None:
    """Keep isolation and reject unexpected files or changed content."""
    output = tmp_path / "result.pdf"

    def generate() -> None:
        if Path.home() != tmp_path or Path.cwd() != tmp_path:
            raise AssertionError(tmp_path)
        output.write_bytes(b"fixture")

    digest = hashlib.sha256(b"fixture").hexdigest()
    check_pdf(generate, tmp_path, output, digest, only=True)
    (tmp_path / "leftover").touch()
    with pytest.raises(AssertionError, match="only"):
        check_pdf(generate, tmp_path, output, digest, only=True)
    with pytest.raises(AssertionError, match="SHA-256"):
        check_pdf(generate, tmp_path, output, "other")
