# Package roles and artifacts

Classify every top-level package exactly once in the repository's `mkFlake` call. Choose the primary role by what someone runs the package to do. A package can offer additional modes.

| Role       | Declaration                           | Purpose                                                                                             |
| ---------- | ------------------------------------- | --------------------------------------------------------------------------------------------------- |
| `artifact` | `artifacts.packages.<name>`           | Produce files for the user in the package's `tmp/` directory.                                       |
| `server`   | `artifacts.roles.<name> = "server";`  | Serve requests, including a dashboard or a health endpoint.                                         |
| `cli`      | `artifacts.roles.<name> = "cli";`     | Provide a terminal tool, subcommands or an interactive interface.                                   |
| `job`      | `artifacts.roles.<name> = "job";`     | Perform a bounded operation such as synchronizing a database, deploying a host or sending a report. |
| `library`  | `artifacts.roles.<name> = "library";` | Provide a dependency without a runnable entry point.                                                |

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

The keys of `packages` imply the `artifact` role. Put all other packages in `roles`. The builder rejects missing, duplicate and unknown package names, invalid roles and incompatible builder settings. A Python package with `executable = false` is a library. An HTML package is a server. A LaTeX package is an artifact. For native packages with an executable, declare `meta.mainProgram`.

## External effects

Describe operations that can change shared or persistent state, send data to a service, contact recipients, or affect a host or device. Say which effects occur on a default run and which require a flag, subcommand or request. Include these descriptions independently of the role. Ordinary artifact files, disposable caches and read-only input downloads do not need an entry. Each entry must name a package and have a nonempty description.

The builder exposes `afairesiRole` and `afairesiExternalEffects` on each package. An absent description evaluates to `null`. These declarations describe behavior. They do not authorize execution or prevent undeclared effects. Inspect them without running the packages.

```sh
nix eval --json .#packages.x86_64-linux --apply 'builtins.mapAttrs (_: p: { inherit (p) afairesiRole afairesiExternalEffects; })'
```

## Artifact destinations and checks

Set `repository` to the checkout location relative to the user's home directory. The packaged executable creates `<checkout>/<package>/tmp` and sets `FLAKE_ARTIFACT_DIR` to that directory. Read this environment variable when choosing output paths, including optional exports. Running from a Git checkout with the matching origin uses that checkout. Running elsewhere uses the declared location under the home directory. Relative input arguments still resolve from the caller's current directory.

A successful no-argument run must leave each declared file present and nonempty. Pure LaTeX packages automatically publish the built manuscript as `ms.pdf`. Use an empty list for input-dependent filenames. Commands requiring inputs should explain missing inputs. The launcher checks only named products on a no-argument run. It does not check freshness, validate files for argument-driven runs or constrain additional paths.

Add a no-argument generator test in a clean checkout when the job has self-contained inputs. Tests for jobs that need credentials, external datasets or GPUs can exercise their existing reduced workloads.

For a self-contained generator, set `passthru.artifactCheck` on its derivation to a shell snippet. The generated `pkgs-<name>-artifact` check runs the wrapped executable once with a temporary home. The snippet can inspect `$directory` (the output directory) and `$package` (the installed package).

The launcher rejects unsafe path components, symbolic links in output paths and existing named outputs that are special files or have multiple hard links. It checks paths before launching and checks declared results again after a default run. This does not isolate a generator or protect against concurrent changes to the checkout. Run trusted packages in a checkout you control.
