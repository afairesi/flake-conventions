# flake-conventions

Declare the role of each package in `flake.nix`, put its sources and `default.nix` in a top-level directory, and run `nix flake check`. The [sample flake](flake-builders/samples/flake.nix) builds a library and a generator together. Copy [the sample directory](flake-builders/samples) into a new project to try it.

```nix
{
  inputs.flake-conventions.url = "github:afairesi/flake-conventions";
  outputs =
    inputs:
    inputs.flake-conventions.lib.mkFlake {
      inherit inputs;
      artifacts = {
        packages = {
          shared.role = "library";
          summary = {
            files = [ "nested/report.txt" ];
            recovery = "generate";
          };
        };
        repository = "example.invalid/team/project";
      };
    };
}
```

## Packages

Use one record under `artifacts.packages` for each directory containing `default.nix`. Give the record either `role` or `files`. Keep `externalEffects` and `recovery` on the record they describe.

A package can return an attribute set directly, such as `{ description = "Shared data"; }`, or accept named arguments. For example, [summary/default.nix](flake-builders/samples/summary/default.nix) can request dependencies for its own system.

```nix
{ packages, pkgs, ... }:
{
  dependencies = [ packages.shared ];
  description = "Write the example report";
  runtimeInputs = [ pkgs.hello ];
}
```

| Entry file                 | Builder        | Conventional test        |
| -------------------------- | -------------- | ------------------------ |
| `main.py`                  | `python`       | `test_*.py`, `*_test.py` |
| `main.sh`                  | `bash`         | `test_main.bats`         |
| `index.html`               | `html`         |                          |
| `ms.tex`                   | `latex`        |                          |
| Custom derivation or wheel | Native builder | `test_main.nix`          |

The builder and the layout checker share [the same entry and test filenames](flake-builders/layout.json). If several entry files exist, set `builder` explicitly. A Python program that also ships a manuscript uses `builder = "python";`. A record uses its directory as `src` unless overridden. Keep the directory name when filtering sources. `description` is shorthand for `meta.description`. Other fields pass through to the chosen builder. For a native build, return a Nix derivation directly from `default.nix`. The public library exposes `mkFlake` and `mkPythonWheel`.

- `packages` provides sibling packages, `pythonPackages` provides the consumer's Python package set, and `conventions` provides this flake's packages. They are scoped to the current system. `inputs`, `pkgs`, `pname` and `system` remain available.
- Use `library` for importable Python modules. Other Python roles install a command that calls `main()`. Define or import a synchronous `main` at module scope that accepts a call without arguments. The directory name determines the command name and hyphens become underscores in the imported name.
- Use `dependencies` for Python imports. Python generators declared with `files` receive `flake_artifacts` automatically.
- Use `runtimeInputs` for commands needed at runtime. Python and Bash tests and development shells also get these commands on `PATH`.
- Use `testInputs` for test-only dependencies such as `testInputs = [ pythonPackages.pytest-asyncio pkgs.jq ];`. Changes to this list update the suite and test shell without rebuilding the package. Keep dependencies for build-time hooks on the builder itself.
- Use literal [roles, file declarations and external effects](flake-builders/ARTIFACTS.md) so tools can inspect packages without evaluating their code. Add the source and tests to Git before checking a flake.

For a pinned PyPI wheel set `builder = "wheel";`, `version` and `hash`. The defaults use the directory name and a universal py3 wheel. Override `pname` or specify wheel selectors such as `wheel.platform` when needed. For a nested dependency, call `inputs.flake-conventions.lib.mkPythonWheel` with `pkgs`, `pname`, `version`, `hash` and any dependencies. A custom Python package set can be passed as `pythonPackages`.

## Checks

`nix flake check` builds the checks for the current system. It discovers conventional suites and supported `passthru.tests`, checks layout and formatting, runs lint and Python type checks, and builds packages and test shells. A misplaced `test_main.py`, `test_main.bats` or `test_main.nix` fails the layout check. Unsupported packages are skipped on the affected platform.

- Python packages run every top-level `test_*.py` and `*_test.py` module in one pytest invocation. Start with `test_main.py` or split cases across modules. Share fixtures in `conftest.py`. The [sample](flake-builders/samples/summary) tests the import and command separately. Nested directories and custom derivations keep their own test discovery.
- For Python, `ty-<package>` checks every top-level `.py` and `.pyi` file in the selected package source, including helpers and tests. The editor formatter and `nix flake check` use the same file list. Nested asset directories stay outside that list.
- A `test_main.bats` suite must contain at least one test. Bash and Python suites receive the package source without its top-level `default.nix`.
- Return a nonempty attribute set from `test_main.nix`. Each case has an `expr` and an `expected` value, as in `{ testSum = { expr = 1 + 1; expected = 2; }; }`. Use names starting with `test` or explicitly select cases with `tests = [ "sum" ];`. Missing or malformed selected cases fail the check.

Repository checks use separate source trees. The layout check reads the flake files and top-level package and host markers. Formatting and linting select files from their own treefmt patterns, including matching files in nested directories. They keep dotfiles and fall back to the full tree when it contains symbolic links or a pattern the filter cannot interpret. Package builds and tests still receive their declared assets.

Each package has independent check derivations. The Python builder excludes the top-level `default.nix`, pytest modules and `conftest.py` from the installed package, so editing tests keeps the package and its smoke check cached. Use `nix build .#checks.x86_64-linux.summary` to run one package’s tests. The `coverage.json` and HTML reports omit the test modules and fixtures.

`nix develop .#summary-test` provides the same pytest fixtures and deterministic Hypothesis settings. `flake_home` sets a disposable home and working directory. `artifact_dir` additionally creates the declared output directory and sets `FLAKE_ARTIFACT_DIR`. Both restore the environment after each test.

Smoke checks verify installed executable files. They also import installed Python libraries that declare no external effects or runtime hooks. To exercise a known safe executable, set `passthru.smokeArgs = [ "--help" ];`. This runs the program under a 30-second timeout in a temporary home. Commands with external effects or runtime hooks cannot opt into this invocation. Use explicit tests with reduced workloads for those commands. See [generator verification](flake-builders/ARTIFACTS.md#generator-outputs) for output checks.
