{
  inputs,
  packageDrv,
  pkgs,
  pname,
  system,
}:
{
  testPackageShouldKeepItsDeclaredName = {
    expected = "nix-library";
    expr = packageDrv.name;
  };
  testSuiteShouldReceiveTheConsumersPackage = {
    expected = inputs.self.packages.${system}.${pname}.drvPath;
    expr = packageDrv.drvPath;
  };
  testSuiteShouldTargetTheHostSystem = {
    expected = pkgs.stdenv.hostPlatform.system;
    expr = system;
  };
}
