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

The [builder tests](test_main.nix) cover both this syntax and older flakes with separate `roles`, output lists and `externalEffects`. Declare a field in one place. Keep values literal so `flake_layout.metadata` can read them without evaluating the flake.

## External effects

Describe changes to persistent or shared state, data sent to services or recipients, and actions on hosts or devices. Say what happens by default and which effects require a flag or request. Omit ordinary artifact writes, disposable caches and read-only input downloads.

Inspect the declarations without running the packages. They describe intended behavior and grant no permissions.

```sh
nix eval --json .#packages.x86_64-linux --apply 'builtins.mapAttrs (_: p: { inherit (p) afairesiRole afairesiExternalEffects; })'
```

## Generator outputs

Write exports under `FLAKE_ARTIFACT_DIR`. The [launcher](artifact.nix) uses `<checkout>/<package>/tmp` when the Git origin matches, otherwise it uses `$HOME/<repository>/<package>/tmp`. Relative inputs resolve from the caller's working directory.

Declare the nonempty files expected after a successful no-argument run. Pure LaTeX generators publish `ms.pdf` automatically. Run trusted generators in a checkout you control. Path checks provide no isolation or guarantee of freshness.

For a self-contained generator, set `passthru.artifactCheck` to a shell snippet that inspects `$directory` and `$package` after a run with a temporary home. For jobs requiring credentials, external data or GPUs, use a reduced test workload. See the [consumer tests](test_consumer.nix) for examples.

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
