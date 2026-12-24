{ pkgs, ... }:
{
  description = "Compile LaTeX manuscripts alongside generated assets";
  postPatch = ''
    substituteInPlace main.py --replace-fail 'LATEXMK = "latexmk"' 'LATEXMK = "${pkgs.texliveFull}/bin/latexmk"'
  '';
}
