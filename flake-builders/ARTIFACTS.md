# Package roles and artifacts

In `mkFlake`, classify each top-level package once by its primary purpose. List file generators in `packages`. For the rest, use `server` for a service, `cli` for an interactive or command-line tool, `job` for a bounded operation and `library` for a dependency without an executable.

```nix
artifacts = {
  repository = "github.com/owner/project";
  packages = {
    film = [ "film.mp4" ];
    forecast = [ ];
  };
  roles = {
    convert = "cli";
    dashboard = "server";
    publish = "job";
    types = "library";
  };
  externalEffects = {
    film = "Uploads the video when --publish is supplied.";
    publish = "Sends the report to subscribers by email.";
  };
};
```

Set `repository` relative to the user's home directory. For native executables, declare `meta.mainProgram`. See the [builder tests](test_main.nix) for accepted roles and package combinations.

## External effects

Describe changes to persistent or shared state, data sent to services or recipients, and actions on hosts or devices. Say what happens by default and which effects require a flag or request. Omit ordinary artifact writes, disposable caches and read-only input downloads.

Inspect the declarations without running the packages. They describe intended behavior and grant no permissions.

```sh
nix eval --json .#packages.x86_64-linux --apply 'builtins.mapAttrs (_: p: { inherit (p) afairesiRole afairesiExternalEffects; })'
```

## Generator outputs

Write exports under `FLAKE_ARTIFACT_DIR`. The [launcher](artifact.nix) uses `<checkout>/<package>/tmp` when the Git origin matches, otherwise it uses `$HOME/<repository>/<package>/tmp`. Relative inputs resolve from the caller's working directory.

Declare the nonempty files expected after a successful no-argument run. Use `[ ]` for input-dependent filenames. Pure LaTeX generators publish `ms.pdf` automatically. Run trusted generators in a checkout you control. Path checks provide no isolation or guarantee of freshness.

For a self-contained generator, set `passthru.artifactCheck` to a shell snippet that inspects `$directory` and `$package` after a run with a temporary home. For jobs requiring credentials, external data or GPUs, use a reduced test workload. See the [consumer tests](test_consumer.nix) for examples.
