{ inputs, pkgs, ... }:
inputs.flake-conventions.lib.mkBashPackage {
  inherit pkgs;
  runtimeEnv.GREETING = "two words";
  runtimeInputs = [ pkgs.hello ];
  src = ./.;
}
