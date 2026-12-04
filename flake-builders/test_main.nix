{
  inputs,
  pkgs,
  system,
}:
let
  inherit (import ./test_fixtures.nix { inherit inputs pkgs system; })
    consumer
    htmlPackage
    overridden
    pythonLibrary
    ;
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
  classify =
    otherPackages:
    let
      sample = inputs.self.lib.mkFlake {
        artifacts = {
          inherit otherPackages;
          repository = "example.invalid/team/project";
        };
        inputs = {
          flake-conventions = inputs.self;
          self = sample // {
            inherit (consumer) outPath;
          };
        };
        systems = [ system ];
      };
    in
    (builtins.tryEval (builtins.attrNames sample.packages.${system})).success;
  empty = inputs.self.lib.mkFlake {
    inputs.self = empty // {
      outPath = consumer.outPath + "/unavailable";
    };
    systems = [ system ];
  };
  packages = consumer.packages.${system};
in
{
  testAppsExposePackagesWithRuntimeHooksAndTheirMetadata = check true (
    builtins.attrNames apps == [ "example" ]
    && apps.example.type == "app"
    && apps.example.meta == packages.example.meta
    && apps.example.meta.description == "Afairesi consumer contract example"
  );
  testAppsWithoutADescriptionUseRunFollowedByThePackageName =
    check "Run example"
      overridden.apps.${system}.example.meta.description;
  testArtifactDeclarationsRequireEveryPackageExactlyOnce =
    let
      names = builtins.filter (n: builtins.pathExists (consumer.outPath + "/${n}/default.nix")) (
        builtins.attrNames (builtins.readDir consumer.outPath)
      );
    in
    check
      [ true false false false ]
      [
        (classify names)
        (classify (builtins.tail names))
        (classify (names ++ [ "absent" ]))
        (classify (names ++ names))
      ];
  testBuildersDeclareTheirPackageKind =
    check
      [ "python" "bash" "html" ]
      [
        packages.example.afairesiKind
        packages.bash-example.afairesiKind
        htmlPackage.afairesiKind
      ];
  testChecksIncludeTheFormatterAndAllPackages = check true (
    checks.formatter == consumer.formatter.${system}.passthru.tests.check
    && pkgs.lib.all (name: checks."pkgs-${name}" == packages.${name}) (builtins.attrNames packages)
  );
  testEmptyRepositoriesExposeOnlyRepositoryChecksAndAFormatter =
    check
      {
        apps = { };
        checks = [
          "formatter"
          "layout"
          "lint"
        ];
        formatter = [ system ];
        hosts = { };
        packages = { };
        shells = { };
      }
      {
        apps = empty.apps.${system};
        checks = builtins.attrNames empty.checks.${system};
        formatter = builtins.attrNames empty.formatter;
        hosts = empty.nixosConfigurations;
        packages = empty.packages.${system};
        shells = empty.devShells.${system};
      };
  testEveryPackageSystemHasAFormatter = check (builtins.attrNames consumer.packages) (
    builtins.attrNames consumer.formatter
  );
  testHostAndVmChecksUseTheHostPlatform =
    check
      [
        (system == "x86_64-linux")
        (system == "x86_64-linux")
      ]
      [
        (checks ? nixos-example)
        (checks ? exampleVm)
      ];
  testHostsReceiveConsumerConfigurationAndOverlays =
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
  testHtmlPackagesPreserveTheSuppliedDescription = check "Source listing" htmlPackage.meta.description;
  testNativePackagesHaveNoFrameworkKind =
    check
      [ false false ]
      [
        (packages.python_native ? afairesiKind)
        (packages.rust-native ? afairesiKind)
      ];
  testPackageBuildersReceiveConsumerConfigurationAndOverlays = check {
    afairesiContract = true;
    allowUnfree = true;
    cudaSupport = true;
  } packages.example.consumerConfig;
  testPackageChecksExposeSupportedPassthruTestsAndOmitUnavailableOnes = check true (
    checks.pkgs-python_native-contract == packages.python_native.passthru.tests.contract
    && !(overridden.checks.${system} ? pkgs-example-unavailable)
  );
  testPackagesWithTestEnvironmentsExposeShellsAndMatchingChecks = check (pkgs.lib.genAttrs [
    "bash-example-test"
    "example-test"
  ] (name: checks."devshell-${name}")) consumer.devShells.${system};
  testPythonBuilderRequiresImportableModuleNames = check false (
    pkgs.lib.any (src: acceptsPythonPackage { inherit src; }) [
      "/invalid/123"
      "/invalid/class"
    ]
  );
  testPythonBuilderReservesThePackageInitializer = check false (acceptsPythonPackage {
    src = ./fixtures/python_native;
  });
  testPythonCheckDependenciesAreAvailableToChecksAndShells = check true (
    pkgs.lib.all
      (
        input:
        builtins.elem input overridden.checks.${system}.example.nativeBuildInputs
        && builtins.elem input overridden.devShells.${system}.example-test.nativeBuildInputs
      )
      [
        pkgs.hello
        pkgs.python3Packages.colorama
      ]
  );
  testPythonExecutableUsesItsPackageNameAsTheMainProgram = check "example" packages.example.meta.mainProgram;
  testPythonLibraryCheckOmitsTheExecutablePath = check false (
    inputs.self.checks.${system}.nix_syntax ? PACKAGE_E2E_EXECUTABLE
  );
  testPythonLibraryHasNoMainProgram = check false (pythonLibrary.meta ? mainProgram);
  testPythonLibraryRejectsRuntimeHooks = check false (acceptsPythonPackage {
    executable = false;
    runtimeHook = "echo invalid";
    src = ./fixtures/example;
  });
  testRuntimeHooksStayOutsideThePackageBuild = check false (packages.example.drvAttrs ? runtimeHook);
  testSuiteChecksRequireAPackageWithAMatchingSuite =
    check
      [ true false false false ]
      [
        (checks ? example)
        (checks ? orphan)
        (checks ? rust-native)
        (checks ? python_native)
      ];
  testUnsupportedPackagesAreAbsentFromBothPackagesAndChecks =
    check
      [ false false false ]
      [
        (packages ? unavailable)
        (checks ? unavailable)
        (checks ? pkgs-unavailable)
      ];
}
