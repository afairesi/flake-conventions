# Artifact packages

Declare each package that generates files for the user in its repository's `mkFlake` call. Supply the repository location relative to the user's home directory and the files expected after a successful default run.

```nix
artifacts = {
  repository = "github.com/owner/project";
  otherPackages = [ "webapp" ];
  packages.film = [ "film.mp4" ];
};
```

Once a flake declares `artifacts`, evaluation requires every discovered package to appear exactly once. List services, libraries and other commands in `otherPackages`. Adding a package without classifying it fails evaluation.

The packaged executable sets `FLAKE_ARTIFACT_DIR` to `<checkout>/<package>/tmp` and creates the directory. Read this environment variable when choosing output paths, including optional exports. Running from a Git checkout with the matching origin uses that checkout. Running elsewhere uses the declared location under the home directory. Relative input arguments still resolve from the caller's current directory.

A successful no-argument run must leave each declared file present and nonempty. Use an empty list for commands whose output filenames depend on input data. Pure LaTeX packages automatically publish the built manuscript as `ms.pdf`. Add a no-argument generator test in a clean checkout when the job has self-contained inputs. Tests for jobs that need credentials, external datasets or GPUs can exercise their existing reduced workloads.

This contract checks the declared products. A generator that writes an additional absolute path must handle that path in its own code.
