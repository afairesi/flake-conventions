{
  inputs,
  pkgs,
  system,
}:
let
  consumer = sampleFlake {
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
  overridden = sampleFlake {
    overrides.packages.${system} = {
      example = overriddenPackage;
      nix-library = (pkgs.writeText "different-name" "").overrideAttrs {
        passthru.publishScript = pkgs.writeText "publish.sh" ''printf '%s\n' "$@"'';
      };
    };
  };
  overriddenPackage = consumer.packages.${system}.example.overridePythonAttrs (attributes: {
    checkInputs = [ pkgs.python3Packages.colorama ];
    meta = (builtins.removeAttrs attributes.meta [ "description" ]) // {
      mainProgram = "renamed";
    };
    nativeCheckInputs = [ pkgs.hello ];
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
  sampleFlake =
    {
      artifacts ? {
        packages = {
          bash-example.role = "job";
          example.role = "cli";
          nix-library.role = "library";
          nix-tests.role = "library";
          python_native.role = "library";
          rust-native.role = "cli";
          unavailable.role = "library";
        };
        repository = "example.invalid/team/project";
      },
      files ? null,
      nixpkgs ? { },
      overrides ? { },
      systems ? [ system ],
    }:
    let
      outPath =
        if files == null then
          ./fixtures
        else
          pkgs.lib.fileset.toSource {
            fileset = pkgs.lib.fileset.unions files;
            root = ./fixtures;
          };
      sample =
        inputs.self.lib.mkFlake {
          inherit artifacts nixpkgs systems;
          inputs = {
            flake-conventions = inputs.self;
            self = sample;
          };
        }
        // {
          inherit outPath;
        }
        // overrides;
    in
    sample;
in
{
  inherit
    consumer
    htmlPackage
    overridden
    pythonLibrary
    sampleFlake
    ;
}
