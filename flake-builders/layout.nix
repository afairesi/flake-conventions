lib:
let
  globRegex =
    patterns:
    lib.concatMapStringsSep "|" (
      pattern: lib.concatMapStringsSep ".*" lib.escapeRegex (lib.splitString "*" pattern)
    ) patterns;
  isPythonTest = name: builtins.match regex name != null;
  layout = builtins.fromJSON (builtins.readFile ./layout.json);
  patterns = [
    layout.pytest.prefix
    layout.pytest.suffix
  ];
  regex = globRegex patterns;
in
layout
// {
  inherit globRegex;
  isPythonTestSource = name: name == layout.pytest.fixtures || isPythonTest name;
  pythonTestPatterns = patterns ++ [ layout.pytest.fixtures ];
  pythonTests =
    files:
    builtins.attrNames (lib.filterAttrs (name: type: type != "directory" && isPythonTest name) files);
}
