{ pkgs, pname, ... }:
let
  inherit (pkgs.stdenv) hostPlatform;
  hashes = {
    aarch64-darwin = "sha256-0JiBPi1zY50Ui8G/r08Z+vlGLSNEICJQw3ctFEClREY=";
    aarch64-linux = "sha256-usbKkukS81JvYiqvEJRySWgU9TZYOHCyTJuzrRVkqIY=";
    x86_64-linux = "sha256-A2LWDA2bqju2hUe+r6ksQ11q/uN+bYpXP/xXgk5ORAc=";
  };
in
pkgs.stdenv.mkDerivation rec {
  inherit pname;
  buildInputs = pkgs.lib.optionals hostPlatform.isLinux [ pkgs.libgcc ];
  installPhase = ''
    runHook preInstall
    install -Dm755 "$pname" "$out/bin/$pname"
    runHook postInstall
  '';
  meta = {
    description = "Remove comments from source code";
    homepage = "https://github.com/polylint/uncomment";
    mainProgram = pname;
    platforms = builtins.attrNames hashes;
  };
  nativeBuildInputs = pkgs.lib.optionals hostPlatform.isLinux [ pkgs.autoPatchelfHook ];
  sourceRoot = ".";
  src = pkgs.fetchurl {
    hash = hashes.${hostPlatform.system};
    url = "https://github.com/polylint/${pname}/releases/download/v${version}/${pname}-${hostPlatform.rust.rustcTarget}.tar.gz";
  };
  strictDeps = true;
  version = "3.12.3";
}
