{
  inputs,
  packageDrv,
  pkgs,
  system,
}:
let
  inherit (packageDrv.testFixtures)
    consumer
    htmlPackage
    overridden
    pythonLibrary
    sampleFlake
    ;
  acceptsArtifacts =
    declaration:
    let
      sample = sampleFlake {
        artifacts = {
          repository = "example.invalid/team/project";
        }
        // declaration;
        files = [ ./fixtures/bash-example ];
      };
    in
    (builtins.tryEval sample.packages.${system}.bash-example.drvPath).success;
  acceptsPythonPackage =
    attributes:
    (builtins.tryEval (
      inputs.self.lib.mkPythonPackage (
        {
          inherit pkgs;
          executable = true;
        }
        // attributes
      )
    )).success;
  apps = consumer.apps.${system};
  check = expected: expr: { inherit expected expr; };
  checks = consumer.checks.${system};
  empty = sampleFlake { files = [ ]; };
  packages = consumer.packages.${system};
in
{
  testAddingPythonTestsShouldInvalidateOnlyTheAffectedPackageChecks =
    let
      after = checksFor [ ./fixtures/example/test_main.py ];
      before = checksFor [ ];
      checksFor =
        extraFiles:
        (sampleFlake {
          files = [
            ./fixtures/bash-example
            ./fixtures/example/default.nix
            ./fixtures/example/main.py
          ]
          ++ extraFiles;
        }).checks.${system};
    in
    check true (
      !(before ? example)
      && after ? example
      && before.pkgs-example.drvPath == after.pkgs-example.drvPath
      && before.bash-example.drvPath == after.bash-example.drvPath
      && before.ty-example.drvPath != after.ty-example.drvPath
    );
  testAppsShouldExposePackagesWithRuntimeHooksAndTheirMetadata = check true (
    builtins.attrNames apps == [ "example" ]
    && apps.example.type == "app"
    && apps.example.meta == packages.example.meta
    && apps.example.meta.description == "Afairesi consumer contract example"
  );
  testAppsShouldUseRunFollowedByThePackageNameWhenADescriptionIsMissing =
    check "Run example"
      overridden.apps.${system}.example.meta.description;
  testArtifactDeclarationsShouldIncludeEveryPackageExactlyOnce =
    let
      names = [ "bash-example" ];
    in
    check true (
      acceptsArtifacts { otherPackages = names; }
      && !acceptsArtifacts { }
      && !acceptsArtifacts { otherPackages = names ++ [ "absent" ]; }
      && !acceptsArtifacts { otherPackages = names ++ names; }
      && !acceptsArtifacts {
        otherPackages = names;
        packages.bash-example = [ ];
      }
    );
  testArtifactDestinationsShouldStayWithinTheCheckout = check true (
    acceptsArtifacts { packages.bash-example = [ "nested/result.txt" ]; }
    && !acceptsArtifacts { packages.bash-example = [ "../escape" ]; }
    && !acceptsArtifacts {
      packages.bash-example = [ ];
      repository = "/absolute";
    }
  );
  testChecksShouldIncludeTheFormatterAndAllPackages = check true (
    checks.formatter == consumer.formatter.${system}.passthru.tests.check
    && pkgs.lib.all (name: checks."pkgs-${name}" == packages.${name}) (builtins.attrNames packages)
  );
  testConsumerShouldExposeOnlySupportedChecks = check (builtins.sort builtins.lessThan (
    [
      "bash-example"
      "devshell-bash-example-test"
      "devshell-example-test"
      "example"
      "formatter"
      "layout"
      "lint"
      "nix-library"
      "nix-tests"
      "pkgs-bash-example"
      "pkgs-example"
      "pkgs-nix-library"
      "pkgs-nix-tests"
      "pkgs-python_native"
      "pkgs-python_native-contract"
      "pkgs-rust-native"
      "ty-example"
    ]
    ++ pkgs.lib.optionals (system == "x86_64-linux") [
      "exampleVm"
      "nixos-example"
    ]
  )) (builtins.attrNames checks);
  testEmptyRepositoryShouldExposeOnlyRepositoryChecksAndAFormatter = check true (
    builtins.attrNames empty.checks.${system} == [
      "formatter"
      "layout"
      "lint"
    ]
    && builtins.attrNames empty.formatter == [ system ]
    && empty.apps.${system} == { }
    && empty.devShells.${system} == { }
    && empty.nixosConfigurations == { }
    && empty.packages.${system} == { }
  );
  testFormatterShouldBeAvailableOnEveryPackageSystem = check (builtins.attrNames consumer.packages) (
    builtins.attrNames consumer.formatter
  );
  testHTMLPackagesShouldPreserveTheSuppliedDescription = check "Source listing" htmlPackage.meta.description;
  testHostsShouldReceiveConsumerConfigurationAndOverlays =
    let
      host = consumer.nixosConfigurations.example;
    in
    check
      [ true true true "example" ]
      [
        host.pkgs.config.allowUnfree
        host.pkgs.config.cudaSupport
        host.pkgs.afairesiContract
        host.config.networking.hostName
      ];
  testPackageBuildersShouldReceiveConsumerConfigurationAndOverlays = check {
    afairesiContract = true;
    allowUnfree = true;
    cudaSupport = true;
  } packages.example.consumerConfig;
  testPackageChecksShouldExposeOnlySupportedPassthruTests = check true (
    checks.pkgs-python_native-contract == packages.python_native.passthru.tests.contract
    && !(overridden.checks.${system} ? pkgs-example-unavailable)
  );
  testPythonBuilderShouldRequireImportableModuleNames = check false (
    pkgs.lib.any (src: acceptsPythonPackage { inherit src; }) [
      "/invalid/123"
      "/invalid/class"
    ]
  );
  testPythonBuilderShouldReserveThePackageInitializer = check false (acceptsPythonPackage {
    src = ./fixtures/python_native;
  });
  testPythonExecutableShouldUseItsPackageNameAsTheMainProgram = check "example" packages.example.meta.mainProgram;
  testPythonLibraryShouldHaveNoMainProgram = check false (pythonLibrary.meta ? mainProgram);
  testPythonLibraryShouldOmitTheExecutablePathFromItsCheck = check false (
    inputs.self.checks.${system}.nix_syntax ? PACKAGE_E2E_EXECUTABLE
  );
  testPythonLibraryShouldRejectRuntimeHooks = check false (acceptsPythonPackage {
    executable = false;
    runtimeHook = "echo invalid";
    src = ./fixtures/example;
  });
  testRuntimeHooksShouldStayOutsideThePackageBuild = check false (
    packages.example.drvAttrs ? runtimeHook
  );
  testTestEnvironmentsShouldExposeAShellAndMatchingCheckForEachParticipatingPackage = check (
    pkgs.lib.genAttrs
      [
        "bash-example-test"
        "example-test"
      ]
      (name: checks."devshell-${name}")
  ) consumer.devShells.${system};
}
