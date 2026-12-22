{ inputs, pkgs, ... }:
inputs.self.lib.mkPythonPackage {
  inherit pkgs;
  executable = false;
  meta.description = "Compile LaTeX manuscripts alongside generated assets and verify PDF baselines";
  postPatch = ''
    substituteInPlace main.py --replace-fail 'LATEXMK = "latexmk"' 'LATEXMK = "${pkgs.texliveFull}/bin/latexmk"'
  '';
  src = ./.;
}
