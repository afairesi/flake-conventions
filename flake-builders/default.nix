{
  inputs,
  pkgs,
  pname,
  system,
  ...
}:
let
  inherit (import ./test_fixtures.nix { inherit inputs pkgs system; }) consumer;
in
pkgs.stdenvNoCC.mkDerivation {
  inherit pname;
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    install -Dm644 -t "$out" main.nix artifact.nix
    runHook postInstall
  '';
  meta = {
    description = "Nix library for Afairesi packages, checks, formatters, and hosts";
    homepage = "https://github.com/afairesi/flake-conventions";
  };
  passthru.tests = {
    consumer = import ./test_consumer.nix { inherit inputs pkgs system; };
  }
  // pkgs.lib.optionalAttrs (consumer.checks.${system} ? exampleVm) {
    inherit (consumer.checks.${system}) exampleVm;
  };
  src = pkgs.lib.fileset.toSource {
    fileset = pkgs.lib.fileset.unions [
      ./main.nix
      ./artifact.nix
    ];
    root = ./.;
  };
  version = "0.0.0";
}
