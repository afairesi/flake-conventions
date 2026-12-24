{ packages, pkgs, ... }:
{
  dependencies = [ packages.shared ];
  description = "Write the example report";
  runtimeInputs = [ pkgs.hello ];
}
