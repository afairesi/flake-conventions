{
  inputs,
  pkgs,
  system,
}:
let
  consumer =
    inputs.self.lib.mkFlake {
      inputs = {
        flake-conventions = inputs.self;
        self = consumer;
      };
      nixpkgs = {
        config = {
          allowUnfree = true;
          cudaSupport = true;
        };
        overlays = [ (_: _: { afairesiContract = true; }) ];
      };
      systems = pkgs.lib.unique [
        system
        "x86_64-linux"
      ];
    }
    // {
      outPath = ./fixtures;
    };
  htmlPackage = inputs.self.lib.mkHtmlPackage {
    inherit pkgs;
    meta.description = "Source listing";
    postInstall = ''
      printf '%s\n' '<a href="src/main.rs">Source</a>' > "$out/index.html"
    '';
    runtimeInputs = [ (pkgs.writeShellScriptBin "http-server" ''printf '%s\0' "$@"'') ];
    src = ./fixtures/rust-native;
  };
  overridden = inputs.self.lib.mkFlake {
    inputs = {
      flake-conventions = inputs.self;
      self = overridden // {
        packages.${system} = {
          example = overriddenPackage;
          nix-library = (pkgs.writeText "different-name" "").overrideAttrs {
            passthru.publishScript = pkgs.writeText "publish.sh" ''printf '%s\n' "$@"'';
          };
        };
        inherit (consumer) outPath;
      };
    };
    systems = [ system ];
  };
  overriddenPackage = consumer.packages.${system}.example.overridePythonAttrs (attributes: {
    checkInputs = [ pkgs.python3Packages.six ];
    meta = (builtins.removeAttrs attributes.meta [ "description" ]) // {
      mainProgram = "renamed";
    };
    nativeCheckInputs = [ pkgs.python3Packages.colorama ];
    passthru = attributes.passthru // {
      tests.unavailable = pkgs.runCommand "excluded-check" {
        meta.badPlatforms = [ system ];
      } "exit 1";
    };
    postInstall = ''mv "$out/bin/example" "$out/bin/renamed"'';
  });
  pythonLibrary = inputs.self.lib.mkPythonPackage {
    inherit pkgs;
    executable = false;
    postInstall = ''
      test -d "$out/lib"
      printf post >> "$out/install-hooks"
    '';
    preInstall = ''
      test ! -e "$out/lib"
      mkdir -p "$out"
      printf pre > "$out/install-hooks"
    '';
    src = ./fixtures/example;
  };
in
{
  inherit
    consumer
    htmlPackage
    overridden
    pythonLibrary
    ;
}
