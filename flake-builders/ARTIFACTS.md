# Package roles and artifacts

In `mkFlake`, set `artifacts.repository` relative to the user’s home directory. Follow the [role examples](test_fixtures.nix) for commands, jobs and libraries or the [generator examples](test_consumer.nix) for file outputs. Use `server` for a service. Native executables need `meta.mainProgram`.

Declare each package once. Choose a `role` for a command, job, library or service. For generators, name the output files in `files`. Use an empty list for dynamic filenames. Add `externalEffects` to the same entry when needed.

```nix
artifacts = {
  repository = "example.invalid/team/project";
  packages = {
    example.role = "cli";
    export.files = [ "summary.csv" ];
    publish = {
      externalEffects = "Uploads the selected summary to the configured destination.";
      role = "job";
    };
  };
};
```

The [builder tests](test_main.nix) cover package records, supported roles and recovery requirements. Keep values literal so `flake_layout.metadata` can read them without evaluating the flake.

## External effects

Describe changes to persistent or shared state, data sent to services or recipients, and actions on hosts or devices. Say what happens by default and which effects require a flag or request. Omit ordinary artifact writes, disposable caches and read-only input downloads.

Inspect the declarations without running the packages. They describe intended behavior and grant no permissions.

```sh
nix eval --json .#packages.x86_64-linux --apply 'builtins.mapAttrs (_: p: { inherit (p) afairesiRole afairesiExternalEffects; })'
```

## Generator outputs

Write exports under `FLAKE_ARTIFACT_DIR`. The [launcher](artifact.nix) uses `<checkout>/<package>/tmp` when the Git origin matches, otherwise it uses `$HOME/<repository>/<package>/tmp`. Relative inputs resolve from the caller's working directory.

Declare the nonempty files expected after a successful no-argument run. Each path must be unique and cannot serve as a directory for another output. The launcher rejects symbolic links and files with multiple hard links. Pure LaTeX generators publish `ms.pdf` automatically. Run trusted generators in a checkout you control. Path checks provide no isolation or guarantee of freshness.

The Python builder adds `flake_artifacts` to generators declared with `files`. The launcher selects the output location. Direct imports of the installed package use its recorded home-relative route, and a source checkout falls back to the directory beside `main.py`.

```python
from flake_artifacts import artifact_directory, staged_output

with staged_output(artifact_directory(__file__) / "summary.csv") as staged:
    staged.write_text("column\nvalue\n", encoding="utf-8")
```

`staged_output` verifies a nonempty regular file and atomically replaces a single destination on success. Use `expected=` for a pinned SHA-256 digest or `verify_file(path, digest)` for a separate verification step. In tests, use `verify_file(artifact_dir / "ms.pdf", digest, only=True)` to also reject extra files in the output directory.

For self-contained generators, `nix flake check` runs the following checks under a temporary home.

- LaTeX packages and generators with `recovery = "generate"` get an automatic output check. Set `passthru.artifactCheck = false;` to skip this run when the workload requires more resources than the build sandbox provides.
- Other generators can opt in with `passthru.artifactCheck = true;`. A shell snippet instead of `true` can inspect `$directory` and `$package` after generation. A custom `passthru.tests.artifact` takes precedence over automatic checks.
- With recovery enabled, the check also exercises `--clean`, including byte comparison and removal of the declared outputs in the temporary home. A `pull` declaration alone does not trigger a run.
- Packages with external effects or runtime hooks need separate reduced tests. See the [consumer tests](test_consumer.nix).

## Recovery and cleanup

Leave recovery unset for expensive runs, mutable data, unknown inputs, dynamic filenames and commands with external effects. Never treat a whole `tmp/` directory as disposable. It can contain source data, drafts, credentials and earlier experiments.

Opt in only for fixed, reproducible exports. For example, a paper compiled from pinned sources can declare

```nix
artifacts.packages.paper = {
  files = [ "ms.pdf" ];
  recovery = "generate";
};
```

- `generate` repeats the default invocation, such as `nix run .#paper`.
- `pull` invokes the same package with the argument `pull`. The package must verify a pinned version and checksum and write solely under `FLAKE_ARTIFACT_DIR`. A separate data client can still manage shared inputs independently.

Run `nix run .#paper -- --clean` to recreate the declared outputs in a temporary directory, compare their bytes and remove matching originals. A failed recovery or any mismatch preserves the original set. Unlisted files stay in place. Recovery can use bandwidth and requires enough free space for a second copy. The launcher checks paths and links, but it does not sandbox the package. Run this only for trusted generators while their outputs are idle.
