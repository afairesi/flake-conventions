# Copyright (c) 2026- Paschalis Bizopoulos
"""Check Nix parsing and literal decoding through the shared library."""

import pytest
from hypothesis import example, given
from hypothesis import strategies as st

import nix_syntax


def test_nix_parser_should_identify_invalid_utf8_before_parsing() -> None:
    """The diagnostic identifies the input even when invalid bytes are in a comment."""
    with pytest.raises(
        nix_syntax.NixSyntaxError, match=r"^input\.nix: source is not UTF-8$"
    ):
        nix_syntax.parse(b"{} # \xff", path="input.nix")


@pytest.mark.parametrize(
    ("source", "location"),
    [(b"{\n  x = 1;", "2:9"), (b"[ 1 2 ) ]", "1:7")],
    ids=["missing-closing-brace", "unexpected-parenthesis"],
)
def test_nix_parser_should_report_the_file_line_and_column_of_a_syntax_error(
    source: bytes, location: str
) -> None:
    """Locate both a missing token and an unexpected token in the source."""
    with pytest.raises(
        nix_syntax.NixSyntaxError, match=rf"^input\.nix:{location}: parse error$"
    ):
        nix_syntax.parse(source, path="input.nix")


@pytest.mark.parametrize(
    ("literal", "expected"),
    [
        (r'"café\r\n\${name}"', "café\r\n${name}"),
        ('"a\rb\r\nc\\\r\n"', "a\nb\nc\r\n"),
        (r'"\q\\\t\"$$"', 'q\\\t"$$'),
        ('""', ""),
    ],
)
def test_quoted_strings_should_decode_escapes_and_newlines_at_the_selected_position(
    literal: str, expected: str
) -> None:
    """Read the literal at its UTF-8 byte offset using Nix escape and newline rules."""
    document = nix_syntax.parse(f'["préfixe" {literal} undefined]')
    value = nix_syntax.string_value(document, document.root.named_children[1])
    if value != expected:
        raise AssertionError(value)


@pytest.mark.parametrize("source", ['"${undefined}"', "42", "''indented''"])
def test_literal_inspection_should_read_only_uninterpolated_double_quoted_strings(
    source: str,
) -> None:
    """Leave interpolations and other expression types unresolved."""
    document = nix_syntax.parse(source)
    if nix_syntax.string_value(document, document.root) is not None:
        raise AssertionError(source)


@given(st.text(alphabet=st.characters(exclude_characters="\0")))
@example('café "quoted" \\ \r\n\t ${name}')
def test_string_quoting_should_preserve_text_and_keep_interpolation_literal(
    value: str,
) -> None:
    """Encode a string as Nix source and read the same literal back."""
    encoded = nix_syntax.quote_string(value).encode()
    document = nix_syntax.parse(encoded)
    actual = nix_syntax.string_value(document, document.root)
    if actual != value or document.source != encoded:
        raise AssertionError((value, actual))


@pytest.mark.parametrize(
    ("source", "expected"),
    [
        ('let a = b; b = "value"; in (a)', '"value"'),
        ('let a = "outer"; in args: let a = "inner"; in a', '"inner"'),
        ('let a = "outer"; in a: a', None),
        ('let a = "outer"; in { a }: a', None),
        ("let a = b; b = a; in a", None),
    ],
)
def test_package_aliases_should_resolve_locals_but_skip_parameters_and_cycles(
    source: str, expected: str | None
) -> None:
    """Inspect a package result without evaluating its Nix expression."""
    document = nix_syntax.parse(source)
    body = nix_syntax.call_package_body(document)
    actual = None if body is None else document.text(body)
    if actual != expected:
        raise AssertionError((source, actual))
