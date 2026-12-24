{ pkgs, pythonPackages, ... }:
{
  builder = "python";
  meta.description = "Afairesi consumer contract example";
  passthru.consumerConfig = {
    inherit (pkgs) afairesiContract;
    inherit (pkgs.config) allowUnfree cudaSupport;
  };
  runtimeHook = ''
    if [ "''${AFAIRESI_CONSUMER_FAIL:-}" = 1 ]; then
      exit 23
    fi
    export AFAIRESI_CONSUMER_HOOK=loaded
  '';
  testInputs = [
    pkgs.hello
    pythonPackages.colorama
  ];
}
