{ pkgs, pname, ... }:
let
  inherit (pkgs.stdenv) hostPlatform;
  hashes = {
    aarch64-darwin = "sha256-N0Li0PLIVT1AM/NA3CuO+qWf2FvD3fdITvz5peetZNo=";
    aarch64-linux = "sha256-5pU6+Iig4oUyD/yPQHZcYiCOIOXaIx1WUI0nyEQI/h4=";
    x86_64-linux = "sha256-e5jf6OrKhasr7xZX/93L5VJVg4JrCHyw94/pARxYzFI=";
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
  version = "3.13.0";
}
