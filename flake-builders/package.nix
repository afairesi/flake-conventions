let
  inherit (builtins.fromJSON (builtins.readFile ./layout.json)) entries;
  builders = import ./builders.nix;
in
{
  artifactPath,
  conventions,
  directory,
  pkgs,
  pname,
  record,
  role,
}:
let
  inherit (pkgs) lib;
  args =
    builtins.removeAttrs record [
      "builder"
      "description"
      "testInputs"
    ]
    // lib.optionalAttrs hasTestEnvironment {
      passthru = (record.passthru or { }) // {
        runtimeInputs = record.runtimeInputs or [ ];
        testInputs = record.testInputs or [ ];
      };
    }
    // lib.optionalAttrs (record ? description) {
      meta = (record.meta or { }) // {
        inherit (record) description;
      };
    };
  build = builders.${builder} or (throw "${pname}: unknown package builder ${builder}");
  builder =
    record.builder or (
      if builtins.length matches == 1 then
        builtins.head matches
      else
        throw "${pname}: set builder explicitly, found entry points for ${builtins.toJSON matches}"
    );
  common = {
    inherit pkgs;
    src = directory;
  }
  // args;
  hasTestEnvironment = builder == "python" || builder == "bash";
  matches = builtins.attrNames (
    lib.filterAttrs (_: marker: builtins.pathExists (directory + "/${marker}")) entries
  );
  pythonArgs =
    common
    // {
      executable = role != "library";
    }
    // lib.optionalAttrs (role == "artifact") {
      dependencies = [ conventions.flake_artifacts ] ++ (args.dependencies or [ ]);
      postInstall =
        (args.postInstall or "")
        + "\n"
        + ''
          printf '%s\n' ${lib.escapeShellArg artifactPath} > "$out/${pkgs.python3.sitePackages}/$pname/.flake-artifact"
        '';
    };
in
assert lib.assertMsg (
  !(record ? testInputs) || (hasTestEnvironment && builtins.isList record.testInputs)
) "${pname}: testInputs must be a list for a Python or Bash package";
assert lib.assertMsg (
  !(record ? description && record ? meta.description)
) "${pname}: declare description only once";
assert lib.assertMsg (
  !(record ? executable || record ? pkgs)
) "${pname}: pkgs and executable are supplied by mkFlake";
build (
  if builder == "python" then
    pythonArgs
  else if builder == "wheel" then
    { inherit pkgs pname; } // args
  else
    common
)
