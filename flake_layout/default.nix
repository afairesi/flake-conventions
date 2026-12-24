{ packages, pkgs, ... }:
{
  dependencies = [ packages.nix_syntax ];
  description = "Discover package declarations and check the layout of a flake source tree.";
  postPatch = ''
    substituteInPlace main.py \
      --replace-fail 'LAYOUT = Path(__file__).resolve().parents[1] / "flake-builders/layout.json"' 'LAYOUT = Path("${../flake-builders/layout.json}")' \
      --replace-fail 'GIT = "git"' 'GIT = "${pkgs.lib.getExe pkgs.git}"'
  '';
}
