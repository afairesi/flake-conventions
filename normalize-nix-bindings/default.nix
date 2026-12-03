{ inputs, pkgs, ... }:
inputs.self.lib.mkPythonPackage {
  inherit pkgs;
  dependencies = [ inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.nix_syntax ];
  executable = true;
  meta.description = "Canonicalize ordering and nesting in Nix expressions";
  nativeCheckInputs = [ (pkgs.lib.getBin pkgs.nix) ];
  src = ./.;
}
