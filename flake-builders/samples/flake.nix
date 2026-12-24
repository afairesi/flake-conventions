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
