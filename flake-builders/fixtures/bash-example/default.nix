{ pkgs, ... }:
{
  derivationArgs.postCheck = ''touch "$out/checked"'';
  runtimeEnv.GREETING = "two words";
  runtimeInputs = [ pkgs.hello ];
  testInputs = [ (pkgs.writeShellScriptBin "test-tool" "echo ready") ];
}
