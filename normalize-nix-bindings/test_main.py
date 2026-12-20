# Copyright (c) 2026- Paschalis Bizopoulos
"""Check Nix formatting through files and the installed executable."""

import json
import os
import shutil
import subprocess
from pathlib import Path

import normalize_nix_bindings
import pytest
from hypothesis import given, settings
from hypothesis import strategies as st


def _run(
    executable: str, *arguments: str | Path, input_text: str | None = None
) -> subprocess.CompletedProcess[str]:
    path = shutil.which(executable)
    if path is None:
        pytest.fail(f"Missing executable in the test environment: {executable}")
    return subprocess.run(  # noqa: S603 - The Nix test environment supplies both executables.
        [Path(path).absolute(), *arguments],
        input=input_text,
        capture_output=True,
        text=True,
        check=False,
        timeout=10,
    )


def test_formatting_should_report_an_invalid_file_and_continue_with_the_next_file(
    tmp_path: Path,
) -> None:
    """Preserve invalid input while reporting it and formatting subsequent files."""
    invalid = tmp_path / "invalid.nix"
    source = "{ broken = ; }"
    invalid.write_text(source)
    original = tmp_path / "original.nix"
    original.write_text("{ a = 1; }")
    link = tmp_path / "link.nix"
    link.symlink_to(original)
    valid = tmp_path / "valid.nix"
    valid.write_text("{ z = 1; a = 2; }")
    mode = 0o750
    valid.chmod(mode)
    result = _run(os.environ["PACKAGE_E2E_EXECUTABLE"], invalid, link, valid)
    if result.returncode != 1 or str(invalid) not in result.stderr:
        raise AssertionError(result)
    if f"{link}: must be a regular file" not in result.stderr or not link.is_symlink():
        raise AssertionError(result)
    if original.read_text() != "{ a = 1; }" or valid.stat().st_mode & 0o777 != mode:
        raise AssertionError((original.read_text(), valid.stat()))
    if invalid.read_text() != source:
        raise AssertionError(invalid.read_text())
    if valid.read_text() != "{ a = 2; z = 1; }":
        raise AssertionError(valid.read_text())


def _evaluate(source: str) -> subprocess.CompletedProcess[str]:
    return _run(
        "nix",
        "--extra-experimental-features",
        "nix-command",
        "eval",
        "--store",
        "dummy://",
        "--json",
        "--file",
        "-",
        input_text=source,
    )


@settings(deadline=None, max_examples=10)
@given(
    st.dictionaries(
        st.text(alphabet="abcxyz_", min_size=1, max_size=8),
        st.integers(min_value=-1000, max_value=1000),
        max_size=12,
    ),
)
def test_formatting_should_preserve_integer_values_and_stabilize_in_one_pass(
    bindings: dict[str, int],
) -> None:
    """Generated bindings retain their Nix value and stabilize after one pass."""
    source = (
        "{ " + " ".join(f'"{key}" = {value};' for key, value in bindings.items()) + " }"
    )
    formatted = normalize_nix_bindings.format_text(source)
    if normalize_nix_bindings.format_text(formatted) != formatted:
        raise AssertionError(formatted)
    result = _evaluate(formatted)
    if result.returncode or json.loads(result.stdout) != bindings:
        raise AssertionError((source, formatted, result))


def test_formatting_should_sort_bindings_and_reach_a_stable_form_in_one_pass(
    tmp_path: Path,
) -> None:
    """Format a batch of expressions in place and verify each result on both runs."""
    depth = 64
    cases = [
        (
            "{ a = " * depth + "1" + "; }" * depth,
            "{ " + ".".join(["a"] * depth) + " = 1; }",
        ),
        ("{ a = { b = 1; }; a.c = 2; }", "{ a = { b = 1; c = 2; }; }"),
        (
            '{ z = [ 3 1 2 ]; strings = [ "c" "a" ]; f = { z, a }: z + a; }',
            '{ f = { a, z }: z + a; strings = [ "c" "a" ]; z = [ 3 1 2 ]; }',
        ),
        ("{ b.z = 1; b.x = 2; a = 1; }", "{ a = 1; b = { x = 2; z = 1; }; }"),
        ("{ passthru = { inherit python; }; }", "{ passthru.python = python; }"),
        (
            "{ passthru = { inherit z a; value = 1; }; }",
            "{ passthru = { inherit a z; value = 1; }; }",
        ),
        (
            "{ a.z = z; a.x = x; }",
            "{ a = { inherit x z; }; }",
        ),
        ("{ a = 1; a.b = 2; }", "{ a = 1; a.b = 2; }"),
        ("{ a = rec { inherit python; }; }", "{ a = rec { inherit python; }; }"),
        (
            "{ a = { inherit (python) version; }; }",
            "{ a = { inherit (python) version; }; }",
        ),
        ('{ "é" = "keep  spaces"; a = 0; }', '{ a = 0; "é" = "keep  spaces"; }'),
        (
            '{ "line\\nnext\\t\\r" = 1; a = 0; }',
            '{ a = 0; "line\\nnext\\t\\r" = 1; }',
        ),
        (
            r'{ "literal \${name}" = 1; "back\\slash\"quote" = 2; }',
            r'{ "back\\slash\"quote" = 2; "literal \${name}" = 1; }',
        ),
    ]
    expected_files = {}
    for index, (source, expected) in enumerate(cases):
        path = tmp_path / f"example {index}.nix"
        path.write_text(source, encoding="utf-8")
        expected_files[path] = expected
    for _ in range(2):
        result = _run(os.environ["PACKAGE_E2E_EXECUTABLE"], *expected_files)
        if result.returncode or result.stdout or result.stderr:
            raise AssertionError(result)
        for path, expected in expected_files.items():
            actual = path.read_text(encoding="utf-8")
            if actual != expected:
                raise AssertionError((path, expected, actual))


@pytest.mark.parametrize(
    "source",
    [
        "let z = 3; a = 1; in [ z a z ]",
        'let key = "dynamic"; in { ${key} = {}; "" = 2; z = 1; }',
        (
            "# leading comment\n"
            "[ { z = 3; a = 1; } { b = 2; # keep this comment\n a = 0; } ]\n"
            "# trailing comment\n"
        ),
        "({ z ? 3, a ? z, ... }: [ z a ]) {}",
        "let python = 7; in { passthru = { inherit python; }; }",
        "let x = 7; z = 8; in { a.z = z; a.x = x; }",
        "let x = 7; in rec { x = 9; a = { inherit x; y = 1; }; }",
        "let x = 7; in { a = rec { inherit x; y = x; }; }",
        "rec { z = 3; a = { x = z; y = 1; }; }",
        "let x = 1; in { a = { inherit x; }; a.y = { z = 2; }; }",
        "({ z, # keep this formal\n a }: [ z a ]) { z = 3; a = 1; }",
        "[ 3 # keep this element\n 1 2 ]",
        "{ z /* key comment */ = 3; a = 1; }",
        "{ z = { # nested comment\n y = 2; x = 1; }; a = 0; }",
    ],
)
def test_formatting_should_preserve_nix_values_list_order_and_comments(
    source: str,
) -> None:
    """Rewriting preserves the value that Nix evaluates, including list order."""
    rendered = normalize_nix_bindings.format_text(source)
    result = _evaluate(
        f"builtins.toJSON (\n{source}\n) == builtins.toJSON (\n{rendered}\n)"
    )
    if result.returncode or result.stdout.strip() != "true":
        raise AssertionError((source, rendered, result.stderr))
    if normalize_nix_bindings.format_text(rendered) != rendered:
        raise AssertionError(rendered)
    for line in source.splitlines():
        if "#" in line and line.split("#", 1)[1] not in rendered:
            raise AssertionError(rendered)
    if "/* key comment */" in source and "/* key comment */" not in rendered:
        raise AssertionError(rendered)


@pytest.mark.parametrize(
    ("source", "diagnostic"),
    [
        ("{ z = 1; a.x = 2; a.x = 3; }", "attribute 'a.x' already defined"),
        ("{ z = 1; a = missing; }", "undefined variable 'missing'"),
        ("({ z, a }: z + a) { z = 1; }", "without required argument 'a'"),
    ],
)
def test_formatting_should_preserve_nix_evaluation_errors(
    source: str,
    diagnostic: str,
) -> None:
    """Nix continues to reject semantic errors after canonicalization."""
    expected = _evaluate(source)
    actual = _evaluate(normalize_nix_bindings.format_text(source))
    if (
        not expected.returncode
        or actual.returncode != expected.returncode
        or diagnostic not in expected.stderr
        or diagnostic not in actual.stderr
    ):
        raise AssertionError((expected, actual))
