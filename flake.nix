{
  description = "Turn package directories into Nix flake packages and checks";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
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
        externalEffects = {
          normalize-nix-bindings = "Rewrites selected Nix files in place.";
          uncomment = "Can remove comments from source files in place.";
        };
        repository = "github.com/afairesi/flake-conventions";
        roles = {
          flake-builders = "library";
          flake_layout = "library";
          nix_syntax = "library";
          normalize-nix-bindings = "cli";
          uncomment = "cli";
        };
      };
    }
    // {
      inherit lib;
    };
}
