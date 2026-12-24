{
  inputs,
  pkgs,
  pname,
  system,
  ...
}:
let
  inherit (testFixtures) consumer;
  testFixtures = import ./test_fixtures.nix { inherit inputs pkgs system; };
in
pkgs.stdenvNoCC.mkDerivation {
  inherit pname;
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    install -Dm644 -t "$out" *.nix layout.json
    runHook postInstall
  '';
  meta = {
    description = "Nix library for Afairesi packages, checks, formatters, and hosts";
    homepage = "https://github.com/afairesi/flake-conventions";
  };
  passthru = {
    inherit testFixtures;
    tests = {
      consumer = import ./test_consumer.nix {
        inherit
          inputs
          pkgs
          system
          testFixtures
          ;
      };
    }
    // pkgs.lib.optionalAttrs (consumer.checks.${system} ? exampleVm) {
      inherit (consumer.checks.${system}) exampleVm;
    };
  };
  src = pkgs.lib.fileset.toSource {
    fileset = pkgs.lib.fileset.unions [
      ./layout.json
      ./layout.nix
      ./main.nix
      ./builders.nix
      ./artifact.nix
      ./package.nix
      ./checks.nix
      ./check-sources.nix
    ];
    root = ./.;
  };
  version = "0.0.0";
}
