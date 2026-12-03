{ inputs, pkgs, ... }:
inputs.self.lib.mkPythonPackage {
  inherit pkgs;
  dependencies = [ pkgs.python3Packages.tree-sitter-language-pack ];
  executable = false;
  meta.description = "Shared Nix parsing and rewriting helpers";
  src = ./.;
}
