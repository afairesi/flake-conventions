{
  description = "Turn package directories into Nix flake packages and checks";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6";
    treefmt-nix = {
      inputs.nixpkgs.follows = "nixpkgs";
      url = "github:numtide/treefmt-nix";
    };
  };
  outputs =
    inputs:
    let
      inherit (import ./flake-builders/main.nix inputs) lib;
    in
    lib.mkFlake {
      inherit inputs;
      artifacts = {
        packages = {
          flake-builders.role = "library";
          flake_artifacts.role = "library";
          flake_layout.role = "library";
          manuscript.role = "library";
          nix_syntax.role = "library";
          normalize-nix-bindings = {
            externalEffects = "Rewrites selected Nix files in place.";
            role = "cli";
          };
          uncomment = {
            externalEffects = "Can remove comments from source files in place.";
            role = "cli";
          };
        };
        repository = "github.com/afairesi/flake-conventions";
      };
    }
    // {
      inherit lib;
    };
}
