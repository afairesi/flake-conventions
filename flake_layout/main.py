# Copyright (c) 2026- Paschalis Bizopoulos
"""Discover package declarations and check the layout of a flake source tree."""

import ast
import fnmatch
import json
import keyword
import stat
import subprocess
from dataclasses import dataclass, field
from pathlib import Path
from typing import cast

import nix_syntax
from flake_layout.metadata import (
    flake_metadata,
    invalid_artifacts,
    is_artifact_component,
    package_builder,
)

LAYOUT = Path(__file__).resolve().parents[1] / "flake-builders/layout.json"
_layout = cast(
    "dict[str, dict[str, str]]", json.loads(LAYOUT.read_text(encoding="utf-8"))
)
PACKAGE_MAIN_FILES = _layout["entries"]
PACKAGE_TEST_FILES = _layout["tests"]
PYTEST = _layout["pytest"]
ROOT_FILES = ("flake.lock", "flake.nix")
GIT = "git"


@dataclass(frozen=True)
class Package:
    """A repository package and its parsed declaration."""

    root: Path
    kind: str
    declaration: nix_syntax.Document


def is_python_test(name: str) -> bool:
    """Match a package-level pytest module by filename."""
    return fnmatch.fnmatchcase(name, PYTEST["prefix"]) or fnmatch.fnmatchcase(
        name, PYTEST["suffix"]
    )


def git_bytes(root: Path, *arguments: str, stdin: bytes | None = None) -> bytes:
    """Run Git with optional binary input and preserve its output byte for byte."""
    completed = subprocess.run(  # noqa: S603 - The package pins Git and passes arguments without a shell.
        [GIT, "--no-optional-locks", "-C", str(root), *arguments],
        input=stdin,
        capture_output=True,
        check=False,
        timeout=30,
    )
    if completed.returncode:
        raise ValueError(completed.stderr.decode(errors="replace").strip())
    return completed.stdout


def git(root: Path, *arguments: str) -> str:
    """Read Git's text output without optional writes to the index."""
    return git_bytes(root, *arguments).decode()


def read_regular(path: Path) -> bytes | None:
    """Read an optional regular file, rejecting other filesystem entries."""
    try:
        mode = path.lstat().st_mode
    except FileNotFoundError:
        return None
    if not stat.S_ISREG(mode):
        msg = f"{path}: must be a regular file"
        raise ValueError(msg)
    return path.read_bytes()


def source_paths(root: Path) -> set[Path]:
    """Select root files and files directly inside top-level directories."""
    if (root / ".git").exists():
        entries = git(root, "ls-files", "-z", "--", ":(glob)*", ":(glob)*/*")
        return {Path(item) for item in entries.split("\0") if item}
    paths: set[Path] = set()
    for directory, directories, filenames in root.walk():
        if directory != root:
            directories.clear()
        relative = directory.relative_to(root)
        paths.update(relative / name for name in filenames)
    return paths


def _package_kind(
    document: nix_syntax.Document, directory: Path, paths: set[Path], *, enrolled: bool
) -> str:
    """Infer a registered record from the same entry points as mkFlake."""
    builder = package_builder(document)
    if builder is None or builder == "wheel":
        return "generic"
    if builder:
        if builder not in PACKAGE_MAIN_FILES:
            msg = f"{directory}/default.nix: unknown builder {builder!r}"
            raise ValueError(msg)
        return builder
    if not enrolled:
        return "generic"
    kinds = [
        kind
        for kind, marker in PACKAGE_MAIN_FILES.items()
        if directory / marker in paths
    ]
    if len(kinds) != 1:
        msg = f"{directory}/default.nix: set builder explicitly for {kinds}"
        raise ValueError(msg)
    return kinds[0]


def _declarations(paths: set[Path], filename: str) -> list[Path]:
    """Find declarations in the source inventory, including deleted worktree files."""
    return sorted(
        path for path in paths if len(path.parent.parts) == 1 and path.name == filename
    )


def detect_packages(
    root: Path, paths: set[Path], *, enrolled: set[str] | None = None
) -> tuple[list[Package], list[Path]]:
    """Read package declarations and identify tracked declarations missing on disk."""
    if enrolled is None:
        enrolled = set(flake_metadata(root)[1]) if Path("flake.nix") in paths else set()
    result = []
    missing = []
    for relative in _declarations(paths, "default.nix"):
        path = root / relative
        source = (
            None
            if path.parent.is_symlink() or not path.parent.is_dir()
            else read_regular(path)
        )
        if source is None:
            missing.append(relative)
            continue
        document = nix_syntax.parse(source, str(relative))
        result.append(
            Package(
                path.parent,
                _package_kind(
                    document,
                    relative.parent,
                    paths,
                    enrolled=relative.parent.name in enrolled,
                ),
                document,
            )
        )
    return result, missing


def validate_python_package_names(packages: list[Package]) -> None:
    """Reject invalid or conflicting installed Python module names."""
    modules: dict[str, str] = {}
    for package in packages:
        if package.kind != "python":
            continue
        name = package.root.name
        module = name.replace("-", "_")
        if (
            not module.isascii()
            or not module.isidentifier()
            or keyword.iskeyword(module)
        ):
            msg = (
                f"{name}: installed Python module must be "
                "a valid non-keyword ASCII identifier"
            )
            raise ValueError(msg)
        if module in modules:
            msg = (
                f"{name} and {modules[module]}: "
                f"installed Python module names collide: {module}"
            )
            raise ValueError(msg)
        modules[module] = name


def _python_class_mro(
    classes: dict[str, ast.ClassDef],
    name: str,
    seen: set[str],
) -> list[str]:
    """Compute Python's class precedence without executing base declarations."""
    if name in seen:
        msg = f"cyclic class inheritance: {name}"
        raise ValueError(msg)
    if name not in classes:
        return [name]
    bases = [ast.unparse(base) for base in classes[name].bases]
    sequences: list[list[str]] = [
        _python_class_mro(classes, base, seen | {name}) for base in bases
    ] + [
        bases.copy(),
    ]
    result: list[str] = [name]
    while sequences := [sequence for sequence in sequences if sequence]:
        candidate = next(
            (
                sequence[0]
                for sequence in sequences
                if all(sequence[0] not in other[1:] for other in sequences)
            ),
            None,
        )
        if candidate is None:
            msg = f"inconsistent class inheritance: {name}"
            raise ValueError(msg)
        result.append(candidate)
        for sequence in sequences:
            if sequence[0] == candidate:
                sequence.pop(0)
    return result


type _Bindings = dict[str, ast.stmt | ast.expr]


def _bindings(body: list[ast.stmt]) -> _Bindings:
    """Track the final direct bindings in a module or class without executing it."""
    bindings: _Bindings = {}
    for node in body:
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            bindings[node.name] = node
        elif isinstance(node, ast.Delete):
            for target in node.targets:
                if isinstance(target, ast.Name):
                    bindings.pop(target.id, None)
        elif isinstance(node, (ast.Import, ast.ImportFrom)):
            for alias in node.names:
                bindings[alias.asname or alias.name.split(".")[0]] = node
        elif isinstance(node, (ast.Assign, ast.AnnAssign)) and node.value is not None:
            targets = node.targets if isinstance(node, ast.Assign) else [node.target]
            bindings.update(
                {
                    target.id: node.value
                    for target in targets
                    if isinstance(target, ast.Name)
                }
            )
    return bindings


def _disabled_tests(bindings: _Bindings) -> bool:
    """Read the effective literal __test__ override."""
    value = bindings.get("__test__")
    return isinstance(value, ast.Constant) and value.value is False


def _unittest_classes(module: ast.Module) -> set[str]:
    """Track unittest aliases and their subclasses in declaration order."""
    bases: set[str] = set()
    case_types = {"TestCase", "IsolatedAsyncioTestCase"}
    for node in module.body:
        if isinstance(node, ast.Import):
            bases.update(
                (alias.asname or alias.name) + "." + case
                for alias in node.names
                if alias.name == "unittest"
                for case in case_types
            )
        elif isinstance(node, ast.ImportFrom) and node.module == "unittest":
            bases.update(
                alias.asname or alias.name
                for alias in node.names
                if alias.name in case_types
            )
        elif isinstance(node, ast.ClassDef) and any(
            ast.unparse(base) in bases for base in node.bases
        ):
            bases.add(node.name)
    return bases


def _test_functions(bindings: _Bindings) -> set[str]:
    return {
        name
        for name, value in bindings.items()
        if name.startswith("test")
        and isinstance(value, (ast.FunctionDef, ast.AsyncFunctionDef))
    }


def _test_names_from_ast(module: ast.Module, bindings: _Bindings) -> set[str]:
    """Collect pytest identifiers, including methods inherited from local bases."""
    if _disabled_tests(bindings):
        return set()
    classes = {
        name: node for name, node in bindings.items() if isinstance(node, ast.ClassDef)
    }
    case_classes = _unittest_classes(module)
    names = _test_functions(bindings)
    for name in classes:
        if not name.startswith("Test") and name not in case_classes:
            continue
        members: _Bindings = {}
        for ancestor in reversed(_python_class_mro(classes, name, set())):
            if ancestor in classes:
                members.update(_bindings(classes[ancestor].body))
        if not _disabled_tests(members):
            names.update(f"{name}::{method}" for method in _test_functions(members))
    return names


def _source(path: Path) -> ast.Module:
    """Parse source without importing it or executing its declarations."""
    try:
        return ast.parse(path.read_bytes(), filename=str(path))
    except (OSError, SyntaxError, UnicodeError) as error:
        message = f"{path}: could not parse Python source: {error}"
        raise ValueError(message) from error


def _python_source_issues(package: Package, main: Path, role: str | None) -> list[str]:
    """Check the installed module without executing its declarations."""
    module = _source(main)
    bindings = _bindings(module.body)
    prefix = f"{package.root.name}/{main.name}: "
    issues = []
    if _test_names_from_ast(module, bindings):
        issues.append(prefix + "move test definitions to test_main.py")
    if role == "library":
        return issues
    entrypoint = bindings.get("main")
    if entrypoint is None and role is not None:
        issues.append(prefix + "executable must define or import main")
    elif isinstance(entrypoint, ast.AsyncFunctionDef):
        issues.append(prefix + "main must be synchronous; the executable calls main()")
    elif isinstance(entrypoint, (ast.FunctionDef, ast.Lambda)) and (
        len(entrypoint.args.posonlyargs) + len(entrypoint.args.args)
        > len(entrypoint.args.defaults)
        or any(default is None for default in entrypoint.args.kw_defaults)
    ):
        issues.append(prefix + "main must accept a call without arguments")
    elif isinstance(entrypoint, (ast.Constant, ast.List, ast.Tuple, ast.Set, ast.Dict)):
        issues.append(prefix + "main must be callable; the executable calls main()")
    return issues


@dataclass
class _Layout:
    root: Path
    paths: set[Path]
    issues: list[str] = field(default_factory=list)

    def select(self, relative: Path, *, required: bool = False) -> Path | None:
        """Only open regular files included in the flake source."""
        path = self.root / relative
        if relative in self.paths:
            if path.is_symlink():
                self.issues.append(
                    f"{relative}: expected regular file, found symbolic link"
                )
                return None
            if path.is_file():
                return path
        if required:
            self.issues.append(f"{relative}: missing required tracked regular file")
        return None

    def check_package(self, package: Package, role: str | None) -> None:
        """Check the files that belong to this package's builder."""
        directory = package.root.relative_to(self.root)
        main = self.select(
            directory / PACKAGE_MAIN_FILES.get(package.kind, "main.nix"),
            required=package.kind != "generic",
        )
        if package.kind == "python":
            if directory / "__init__.py" in self.paths:
                self.issues.append(
                    f"{directory}/__init__.py: reserved for the installed main.py; "
                    "move initialization into main.py"
                )
            if main is not None:
                self.issues.extend(_python_source_issues(package, main, role))
        elif package.kind == "generic" and main is not None:
            nix_syntax.parse(main.read_bytes(), str(main.relative_to(self.root)))

    def check_artifacts(self, name: str, files: list[str] | None) -> None:
        """Validate literal output declarations using the launcher's path rules."""
        if files is None:
            return
        if not is_artifact_component(name):
            self.issues.append(f"flake.nix: invalid artifact package name {name!r}")
        if invalid := invalid_artifacts(files):
            self.issues.append(
                f"flake.nix: {name}: unsafe or conflicting outputs {sorted(invalid)!r}"
            )

    def check_suite(self, path: Path, kind: str | None) -> None:
        """Check candidate files in a single pass over the source inventory."""
        if kind == "python" and (
            is_python_test(path.name) or path.name == PYTEST["fixtures"]
        ):
            if source := self.select(path, required=True):
                _source(source)
        elif path.name in PACKAGE_TEST_FILES.values():
            if kind is None or PACKAGE_TEST_FILES.get(kind) != path.name:
                self.issues.append(
                    f"{path}: test suite is not discovered by this package layout"
                )
            elif (source := self.select(path, required=True)) and kind == "generic":
                nix_syntax.parse(source.read_bytes(), str(path))


def validate_flake_source(root: Path) -> None:
    """Check the flake layout in a Git checkout or an exported source tree."""
    layout = _Layout(root, source_paths(root))
    declarations = flake_metadata(root)[1] if Path("flake.nix") in layout.paths else {}
    packages, missing = detect_packages(root, layout.paths, enrolled=set(declarations))
    validate_python_package_names(packages)
    for name, entry in declarations.items():
        layout.check_artifacts(name, entry.get("artifacts"))
    for filename in ROOT_FILES:
        path = layout.select(Path(filename), required=True)
        if path is not None and filename == "flake.nix":
            nix_syntax.parse(path.read_bytes(), filename)
    for config in _declarations(layout.paths, "configuration.nix"):
        if not (root / config.parent).is_symlink() and layout.select(config):
            layout.select(config.with_name("hardware-configuration.nix"))
    kinds = {package.root.name: package.kind for package in packages}
    for package in packages:
        layout.check_package(
            package, declarations.get(package.root.name, {}).get("role")
        )
    for path in sorted(layout.paths):
        if len(path.parent.parts) == 1:
            layout.check_suite(path, kinds.get(path.parent.name))
    layout.issues.extend(
        f"{path}: missing required tracked regular file" for path in missing
    )
    if layout.issues:
        formatted_issues = "\n".join(f"  - {issue}" for issue in layout.issues)
        msg = f"repository layout validation failed:\n{formatted_issues}"
        raise ValueError(msg)


def python_test_names(path: Path) -> set[str]:
    """Read the pytest identifiers declared in a suite."""
    module = _source(path)
    return _test_names_from_ast(module, _bindings(module.body))
