{ lib, src }:
let
  hasMarker = directory: lib.any isMarker (builtins.attrNames (builtins.readDir directory));
  isMarker = name: builtins.elem name markers || layout.isPythonTestSource name;
  layout = import ./layout.nix lib;
  markers =
    builtins.attrValues layout.entries
    ++ builtins.attrValues layout.tests
    ++ [
      "__init__.py"
      "configuration.nix"
      "default.nix"
      "hardware-configuration.nix"
      "main.nix"
    ];
  root = /. + builtins.unsafeDiscardStringContext (toString src);
in
{
  layout = builtins.path {
    filter =
      path: type:
      if dirOf path == toString root then
        (type == "directory" && hasMarker path)
        || builtins.elem (baseNameOf path) [
          "flake.lock"
          "flake.nix"
        ]
      else
        type != "directory" && isMarker (baseNameOf path);
    name = "layout-source";
    path = root;
  };
  treefmt =
    formatters:
    let
      include =
        file:
        lib.hasPrefix "." file.name || file.name == "flake.nix" || builtins.match regex file.name != null;
      links = lib.fileset.toList (lib.fileset.fileFilter (file: file.type == "symlink") root);
      patterns = lib.unique (builtins.concatMap (rule: rule.includes) (builtins.attrValues formatters));
      regex = layout.globRegex patterns;
      supported = pattern: builtins.match "[*][.][a-zA-Z0-9_-]+([.][*])?" pattern != null;
    in
    if
      formatters != { }
      && lib.all (rule: (rule.includes or [ ]) != [ ]) (builtins.attrValues formatters)
      && lib.all supported patterns
      && links == [ ]
    then
      lib.fileset.toSource {
        inherit root;
        fileset = lib.fileset.fileFilter include root;
      }
    else
      src;
}
