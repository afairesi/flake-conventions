{ inputs, pkgs, ... }:
inputs.flake-conventions.lib.mkBashPackage {
  inherit pkgs;
  derivationArgs.postCheck = ''touch "$out/checked"'';
  runtimeEnv.GREETING = "two words";
  runtimeInputs = [ pkgs.hello ];
  src = ./.;
}
