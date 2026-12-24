{ packages, pkgs, ... }:
{
  dependencies = [ packages.nix_syntax ];
  description = "Canonicalize ordering and nesting in Nix expressions";
  testInputs = [ (pkgs.lib.getBin pkgs.nix) ];
}
