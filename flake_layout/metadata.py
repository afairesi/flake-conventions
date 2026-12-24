# Copyright (c) 2026- Paschalis Bizopoulos
"""Read package metadata and behavior without running Nix."""

import re
from collections import Counter
from typing import TYPE_CHECKING, TypedDict
from urllib.parse import urlsplit

import nix_syntax

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

    from tree_sitter import Node


def _bindings(
    document: nix_syntax.Document, node: Node | None, path: tuple[str, ...]
) -> Iterator[tuple[tuple[str, ...], Node]]:
    """Find bindings at or below a path in dotted or nested attribute sets."""
    node = nix_syntax.resolve_expression(document, node)
    if node is None or node.type not in {
        "attrset_expression",
        "rec_attrset_expression",
    }:
        return
    bindings = nix_syntax.binding_set(node)
    for binding in bindings.named_children if bindings else ():
        attrpath = binding.child_by_field_name("attrpath")
        parts = nix_syntax.static_attrpath(document, attrpath) if attrpath else None
        value = binding.child_by_field_name("expression")
        if parts is not None and value is not None:
            if parts[: len(path)] == path:
                yield parts[len(path) :], value
            elif path[: len(parts)] == parts:
                yield from _bindings(document, value, path[len(parts) :])


def _literal(
    document: nix_syntax.Document, node: Node | None, path: tuple[str, ...]
) -> str:
    """Read a literal Nix string, following local aliases."""
    for parts, expression in _bindings(document, node, path):
        value = nix_syntax.resolve_expression(document, expression)
        if parts or value is None:
            continue
        if value.type == "indented_string_expression" and all(
            child.type == "string_fragment" for child in value.named_children
        ):
            return document.text(value)[2:-2].strip()
        return nix_syntax.string_value(document, value) or ""
    return ""


def is_homepage(value: object) -> bool:
    """Allow only absolute web URLs without embedded credentials."""
    if not isinstance(value, str) or not value.isprintable() or " " in value:
        return False
    try:
        url = urlsplit(value)
        return (
            url.scheme in {"http", "https"}
            and bool(url.hostname)
            and url.username is None
            and "\\" not in value
            and url.port != 0
        )
    except ValueError:
        return False


def package_metadata(document: nix_syntax.Document) -> tuple[str, str]:
    """Read the description and homepage from the result or builder arguments."""
    node = nix_syntax.call_package_body(document)
    if node is not None and node.type == "apply_expression":
        node = nix_syntax.resolve_expression(
            document, node.child_by_field_name("argument")
        )
        if node is not None and node.type == "function_expression":
            node = nix_syntax.resolve_expression(
                document, node.child_by_field_name("body")
            )
    description = _literal(document, node, ("meta", "description")) or _literal(
        document, node, ("description",)
    )
    homepage = _literal(document, node, ("meta", "homepage"))
    return " ".join(description.split()), homepage if is_homepage(homepage) else ""


def _flake_arguments(document: nix_syntax.Document) -> Iterator[Node]:
    """Follow the returned outputs, including local aliases and // extensions."""
    pending = [
        value
        for parts, value in _bindings(document, document.root, ("outputs",))
        if not parts
    ]
    seen = set()
    while pending:
        node = nix_syntax.resolve_expression(document, pending.pop())
        if node is None or node.id in seen:
            continue
        seen.add(node.id)
        if node.type == "function_expression":
            pending.extend(node.children_by_field_name("body"))
        elif node.type == "binary_expression":
            operator = node.child_by_field_name("operator")
            if operator and operator.type == "//":
                pending.extend(node.children_by_field_name("right"))
                pending.extend(node.children_by_field_name("left"))
        elif node.type == "apply_expression":
            function = node.child_by_field_name("function")
            if function is not None:
                callee = nix_syntax.resolve_expression(document, function) or function
                attrpath = callee.child_by_field_name("attrpath")
                parts = (
                    nix_syntax.static_attrpath(document, attrpath) if attrpath else ()
                )
                if (parts is not None and parts[-1:] == ("mkFlake",)) or document.text(
                    callee
                ) == "mkFlake":
                    yield from node.children_by_field_name("argument")


class PackageDeclaration(TypedDict, total=False):
    """Package behavior declared in mkFlake independently of its builder."""

    role: str
    external_effects: str
    artifacts: list[str]
    recovery: str


ROLES = ("server", "cli", "job", "library")


def is_effect(value: object) -> bool:
    """Keep effect descriptions on one printable line."""
    return isinstance(value, str) and value.isprintable() and bool(value.strip())


def _filenames(document: nix_syntax.Document, files: Node) -> list[str] | None:
    if files.type != "list_expression":
        return None
    filenames = []
    for item in files.children_by_field_name("element"):
        literal = nix_syntax.resolve_expression(document, item)
        name = nix_syntax.string_value(document, literal) if literal else None
        if name is None:
            return None
        filenames.append(name)
    return sorted(filenames)


def is_artifact_component(value: str) -> bool:
    """Match the launcher's rules for package names and individual path parts."""
    return (
        value.lower() not in {".", "..", ".git"}
        and re.fullmatch(r"[a-zA-Z0-9_.+-]+", value) is not None
    )


def invalid_artifacts(files: list[str]) -> set[str]:
    """Find unsafe names, repeated outputs and file/directory conflicts."""
    counts = Counter(files)
    invalid = set()
    for path, count in counts.items():
        if count > 1 or not all(map(is_artifact_component, path.split("/"))):
            invalid.add(path)
        parent = path.rpartition("/")[0]
        while parent:
            if parent in counts:
                invalid.update((path, parent))
            parent = parent.rpartition("/")[0]
    return invalid


def _metadata_fields(
    document: nix_syntax.Document, arguments: Node
) -> Iterator[tuple[str, str, Node]]:
    """Read dotted and nested fields from artifacts.packages."""
    for parts, expression in _bindings(document, arguments, ("artifacts", "packages")):
        packages = (
            [(parts, expression)] if parts else _bindings(document, expression, ())
        )
        for names, entry in packages:
            if not names:
                continue
            name, *rest = names
            fields = [(tuple(rest), entry)] if rest else _bindings(document, entry, ())
            for key, value in fields:
                resolved = nix_syntax.resolve_expression(document, value)
                if len(key) == 1 and resolved is not None:
                    yield name, key[0], resolved


def package_builder(document: nix_syntax.Document) -> str | None:
    """Return the builder, an empty string for inference or None for native code."""
    record = nix_syntax.call_package_body(document)
    if record is None or record.type not in {
        "attrset_expression",
        "rec_attrset_expression",
    }:
        return None
    return _literal(document, record, ("builder",))


def flake_metadata(root: Path) -> tuple[str, dict[str, PackageDeclaration]]:
    """Read the repository description and package declarations in a single parse."""
    path = root / "flake.nix"
    if not path.is_file(follow_symlinks=False):
        return "", {}
    try:
        document = nix_syntax.parse(path.read_bytes(), str(path))
    except OSError, ValueError:
        return "", {}
    result: dict[str, PackageDeclaration] = {}
    for arguments in _flake_arguments(document):
        for name, field, value in _metadata_fields(document, arguments):
            if field == "files":
                files = _filenames(document, value)
                if files is not None:
                    result.setdefault(name, {}).update(role="artifact", artifacts=files)
                continue
            text = nix_syntax.string_value(document, value)
            if field == "role" and text in ROLES:
                result.setdefault(name, {})["role"] = text
            elif field == "recovery" and text in ("generate", "pull"):
                result.setdefault(name, {})["recovery"] = text
            elif field == "externalEffects" and text is not None and is_effect(text):
                result.setdefault(name, {})["external_effects"] = text
    description = _literal(document, document.root, ("description",))
    return " ".join(description.split()), result


def _wheel_fields(document: nix_syntax.Document, node: Node) -> dict[str, Node]:
    """Preserve the original source positions when collecting wheel selectors."""
    fields = {
        key[0]: value
        for key, value in _bindings(document, node, ())
        if key in {("pname",), ("version",), ("hash",)}
    }
    for parts, expression in _bindings(document, node, ("wheel",)):
        items = [(parts, expression)] if parts else _bindings(document, expression, ())
        for key, value in items:
            if key in {("python",), ("abi",), ("platform",)}:
                fields[key[0]] = value
    return fields


def python_wheels(
    document: nix_syntax.Document,
) -> Iterator[tuple[Node, dict[str, Node]]]:
    """Locate editable wheel pins in compact declarations and nested builder calls."""
    root = nix_syntax.call_package_body(document)
    if root is not None and _literal(document, root, ("builder",)) == "wheel":
        yield root, _wheel_fields(document, root)
    if b"mkPythonWheel" not in document.source:
        return
    pending = [document.root]
    while pending:
        node = pending.pop()
        pending.extend(reversed(node.named_children))
        if node.type != "apply_expression":
            continue
        function = node.child_by_field_name("function")
        argument = node.child_by_field_name("argument")
        if (
            function is not None
            and argument is not None
            and document.text(function).rsplit(".", 1)[-1] == "mkPythonWheel"
        ):
            yield argument, _wheel_fields(document, argument)
