{ pythonPackages, ... }:
{
  dependencies = [ pythonPackages.tree-sitter-language-pack ];
  description = "Shared Nix parsing and rewriting helpers";
}
