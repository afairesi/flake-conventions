{ pkgs, pname, ... }:
pkgs.rustPlatform.buildRustPackage (finalAttrs: {
  inherit pname;
  cargoHash = "sha256-BuJU06zQHm+VM4w7x0lxFLvT+k7wFvREHIc/SDeKMRw=";
  doInstallCheck = true;
  env = pkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "aarch64-linux") {
    JEMALLOC_SYS_WITH_LG_PAGE = 16;
  };
  meta = {
    description = "Find dead code in Python projects";
    homepage = "https://github.com/Apakottur/unref";
    license = pkgs.lib.licenses.mit;
    mainProgram = pname;
  };
  nativeInstallCheckInputs = [ pkgs.versionCheckHook ];
  src = pkgs.fetchPypi {
    inherit (finalAttrs) pname version;
    hash = "sha256-Vlub0LjHu32kgjftyPuzRILn7fTcPXpd7jXZOLueyJs=";
  };
  version = "0.6.2";
})
