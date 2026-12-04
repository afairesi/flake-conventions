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
        otherPackages = [
          "flake-builders"
          "flake_layout"
          "nix_syntax"
          "normalize-nix-bindings"
          "uncomment"
        ];
        repository = "github.com/afairesi/flake-conventions";
      };
    }
    // {
      inherit lib;
    };
}
