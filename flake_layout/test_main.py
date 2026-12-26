# Copyright (c) 2026- Paschalis Bizopoulos
"""Test flake layout validation and static Python test discovery."""

import os
import re
import shutil
from pathlib import Path
from typing import TYPE_CHECKING

import pytest

import flake_layout
import nix_syntax
from flake_layout.metadata import flake_metadata

if TYPE_CHECKING:
    from collections.abc import Iterator


pytest_plugins = ("pytester",)


def test_python_test_inventory_should_match_functions_and_methods_collected_by_pytest(
    pytester: pytest.Pytester,
) -> None:
    """Compare the static inventory with the node IDs collected by pytest."""
    path = pytester.makepyfile("""
import unittest as unit
from unittest import IsolatedAsyncioTestCase as AsyncCase
from unittest import TestCase
from unittest import TestCase as Case
def test_removed(): pass
del test_removed
def test_shadowed(): pass
test_shadowed = None
def testCamelCase(): pass
def test(): pass
def helper():
    def test_nested(): pass
class TestArguments:
    def testCamelCase(self): pass
    async def test_missing_input(self): pass
class Arguments(Case):
    def test_valid_input(self): pass
class Derived(Arguments):
    def test_other_input(self): pass
class Helper:
    def test_not_collected(self): pass
class Reports(TestCase):
    def testCamelCase(self): pass
class Cases:
    def test_result(self): pass
class Intermediate(Cases): pass
class TestInherited(Intermediate): pass
class Disabled(Cases):
    __test__ = False
class TestStillDisabled(Disabled): pass
class TestReenabled(Disabled):
    __test__ = True
class Masked(Cases):
    test_result = None
class TestDiamond(Intermediate, Masked): pass
class TestOverride(Cases):
    test_result = None
    def test_visible(self): pass
class TestDisabled(Cases):
    __test__ = False
    __test__: bool
class TestEnabled(Cases):
    __test__ = False
    del __test__
class Qualified(unit.TestCase):
    def test_qualified(self): pass
class AsyncBase(AsyncCase): pass
class AsyncReports(AsyncBase):
    async def test_result(self): pass
""")
    collected = {item.nodeid.split("::", 1)[1] for item in pytester.getitems(path)}
    declared = flake_layout.python_test_names(path)
    if declared != collected:
        raise AssertionError((declared, collected))


@pytest.fixture
def root(tmp_path: Path) -> Path:
    """Stage a flake containing an executable Python package."""
    flake_layout.git(tmp_path, "init", "--quiet")
    (tmp_path / "flake.nix").write_text("{}\n")
    (tmp_path / "flake.lock").touch()
    package = tmp_path / "example"
    package.mkdir()
    (package / "default.nix").write_text(
        "{ inputs, pkgs, ... }: inputs.self.lib.mkPythonPackage "
        "{ inherit pkgs; src = ./.; executable = true; }"
    )
    (package / "main.py").write_text("def main(): pass\n")
    flake_layout.git(tmp_path, "add", ".")
    return tmp_path


@pytest.mark.parametrize("exported", [False, True], ids=["git", "export"])
def test_layout_check_should_skip_nested_assets_without_running_package_code(
    root: Path, monkeypatch: pytest.MonkeyPatch, *, exported: bool
) -> None:
    """Check package files without executing code or traversing nested assets."""
    (root / "example/main.py").write_text("raise RuntimeError('must not execute')\n")
    assets = root / "example/assets"
    assets.mkdir()
    (assets / "default.nix").write_text("invalid nested declaration")
    (assets / "nested.rs").touch()
    flake_layout.git(root, "add", "--", "example")
    local = root / "experiments"
    local.mkdir()
    (local / "main.py").write_text("invalid untracked source")
    if exported:
        shutil.rmtree(root / ".git")
    original = os.scandir

    def guarded(path: str | os.PathLike[str]) -> Iterator[os.DirEntry[str]]:
        if Path(path).is_relative_to(assets) or (
            not exported and Path(path).is_relative_to(local)
        ):
            message = f"traversed excluded directory {path}"
            raise AssertionError(message)
        return original(path)

    monkeypatch.setattr(os, "scandir", guarded)
    sources = flake_layout.source_paths(root)
    if Path("example/default.nix") not in sources:
        raise AssertionError(sources)
    if any(path.is_relative_to("example/assets") for path in sources):
        raise AssertionError(sources)
    flake_layout.validate_flake_source(root)


@pytest.mark.parametrize(
    ("filename", "source", "diagnostic"),
    [
        ("__init__.py", "", "reserved"),
        (
            "main.py",
            "def main(*, required): pass",
            "must accept a call without arguments",
        ),
        ("main.py", "main = None", "must be callable"),
        ("main.py", "def main(", "could not parse Python source"),
        ("main.py", "def test_misplaced(): pass", "move test definitions"),
        ("test_main.py", "def test_broken(", "could not parse Python source"),
    ],
)
def test_layout_check_should_identify_invalid_python_files(
    root: Path, filename: str, source: str, diagnostic: str
) -> None:
    """Identify the offending tracked file and explain how it violates the layout."""
    file = root / "example" / filename
    file.write_text(source)
    flake_layout.git(root, "add", "--", str(file))
    with pytest.raises(
        ValueError, match=rf"example/{re.escape(filename)}: .*{diagnostic}"
    ):
        flake_layout.validate_flake_source(root)


@pytest.mark.parametrize("filename", ["main.py", "test_main.py"])
def test_layout_check_should_reject_symlinks_before_parsing_their_targets(
    root: Path, filename: str
) -> None:
    """A linked file must be diagnosed even when its target has invalid syntax."""
    target = root / "invalid.py"
    target.write_text("invalid syntax")
    link = root / "example" / filename
    link.unlink(missing_ok=True)
    link.symlink_to(target)
    flake_layout.git(root, "add", "example")
    with pytest.raises(
        ValueError, match=rf"example/{re.escape(filename)}: .*regular file"
    ):
        flake_layout.validate_flake_source(root)


@pytest.mark.parametrize("relative", ["flake.nix", "flake.lock", "example/main.py"])
def test_layout_check_should_report_untracked_required_files(
    root: Path, relative: str
) -> None:
    """Untracked files exist on disk but are absent from Git's flake source."""
    flake_layout.git(root, "rm", "--cached", relative)
    (root / relative).write_text("invalid (")
    with pytest.raises(ValueError, match=rf"{re.escape(relative)}: missing required"):
        flake_layout.validate_flake_source(root)


def test_layout_check_should_report_a_deleted_package(root: Path) -> None:
    """An unstaged directory deletion must not hide a tracked declaration."""
    shutil.rmtree(root / "example")
    with pytest.raises(ValueError, match=r"example/default\.nix: missing required"):
        flake_layout.validate_flake_source(root)


def test_layout_check_should_parse_an_untracked_suite_only_after_export(
    root: Path,
) -> None:
    """Only a checkout has a Git index to filter out local tests."""
    (root / "example/test_main.py").write_text("invalid (")
    flake_layout.validate_flake_source(root)
    shutil.rmtree(root / ".git")
    with pytest.raises(ValueError, match=r"example/test_main\.py: could not parse"):
        flake_layout.validate_flake_source(root)


def test_layout_check_should_reject_conflicting_python_module_names(root: Path) -> None:
    """Package names with dashes and underscores can install the same module."""
    for name in ("my-package", "my_package"):
        shutil.copytree(root / "example", root / name)
    flake_layout.git(root, "add", "my-package", "my_package")
    with pytest.raises(
        ValueError, match="installed Python module names collide: my_package"
    ):
        flake_layout.validate_flake_source(root)


@pytest.mark.parametrize(
    "relative",
    ["flake.nix", "example/default.nix", "example/main.nix", "example/test_main.nix"],
)
def test_layout_check_should_identify_the_file_with_invalid_nix_syntax(
    root: Path, relative: str
) -> None:
    """Report syntax errors in tracked flake, package, source, and test files."""
    (root / "example/default.nix").write_text("{ pkgs, ... }: pkgs.writeTextFile {}")
    (root / relative).write_text("{ inputs, pkgs, ... }: (\n")
    flake_layout.git(root, "add", "--", relative)
    with pytest.raises(
        nix_syntax.NixSyntaxError, match=rf"{re.escape(relative)}:\d+:\d+: parse error"
    ):
        flake_layout.validate_flake_source(root)


def test_metadata_should_read_package_records_without_evaluation(
    tmp_path: Path,
) -> None:
    """Recognize literal tables, dotted fields, aliases and empty output lists."""
    (tmp_path / "flake.nix").write_text("""
    { outputs = inputs: let local = { role = "cli"; }; in inputs.lib.mkFlake {
        artifacts.roles.legacy = "job";
        artifacts.externalEffects = { legacy = "Updates data."; };
        artifacts.packages = {
            archive = [ "archive.zip" ];
            serve = { role = "server"; externalEffects = "Stores files."; };
            task = local;
            dynamic.files = [];
            report = { files = ["report.pdf"]; recovery = "generate"; };
            data.files = [ "result" ];
            data.externalEffects = "Writes data.";
            opaque = throw "do not execute";
        };
    }; }
    """)
    metadata = flake_metadata(tmp_path)[1]
    if metadata != {
        "legacy": {"role": "job", "external_effects": "Updates data."},
        "archive": {"role": "artifact", "artifacts": ["archive.zip"]},
        "serve": {"role": "server", "external_effects": "Stores files."},
        "task": {"role": "cli"},
        "dynamic": {"role": "artifact", "artifacts": []},
        "report": {
            "role": "artifact",
            "artifacts": ["report.pdf"],
            "recovery": "generate",
        },
        "data": {
            "role": "artifact",
            "artifacts": ["result"],
            "external_effects": "Writes data.",
        },
    }:
        raise AssertionError(metadata)
