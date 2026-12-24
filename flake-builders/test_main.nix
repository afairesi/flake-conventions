{
  inputs,
  packageDrv,
  pkgs,
  system,
}:
let
  inherit (packageDrv.testFixtures)
    compact
    consumer
    htmlPackage
    overridden
    pythonLibrary
    sampleFlake
    ;
  acceptsArtifacts = declaration: (builtins.tryEval (packageFor declaration).drvPath).success;
  acceptsPythonPackage =
    attributes:
    (builtins.tryEval (
      (import ./builders.nix).python (
        {
          inherit pkgs;
          executable = true;
        }
        // attributes
      )
    )).success;
  apps = consumer.apps.${system};
  buildExample =
    record:
    import ./package.nix {
      inherit pkgs record;
      artifactPath = null;
      conventions = inputs.self.packages.${system};
      directory = ./fixtures/example;
      pname = "example";
      role = "cli";
    };
  check = expected: expr: { inherit expected expr; };
  checks = consumer.checks.${system};
  empty = sampleFlake {
    artifacts = { };
    files = [ ];
  };
  packageFor =
    declaration:
    (sampleFlake {
      artifacts = {
        repository = "example.invalid/team/project";
      }
      // declaration;
      files = [ ./fixtures/bash-example ];
    }).packages.${system}.bash-example;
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
          artifacts.packages = {
            bash-example.role = "cli";
            example.role = "cli";
          };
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
      && before.smoke-example.drvPath == after.smoke-example.drvPath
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
  testArtifactFilenamesShouldAllowSubdirectoriesButRejectParentTraversal = check true (
    acceptsArtifacts { packages.bash-example.files = [ "nested/result.txt" ]; }
    && !acceptsArtifacts { packages.bash-example.files = [ "../escape" ]; }
  );
  testArtifactFilesCannotAlsoBeDirectories = check true (
    acceptsArtifacts {
      packages.bash-example.files = [
        "data"
        "data-extra/report.txt"
      ];
    }
    && !acceptsArtifacts {
      packages.bash-example.files = [
        "data/nested/report.txt"
        "data"
      ];
    }
  );
  testArtifactPathsShouldStayInsideTheCheckout =
    let
      accepts =
        args:
        (builtins.tryEval
          (import ./artifact.nix (
            {
              inherit pkgs;
              files = [ "nested/result.txt" ];
              name = "bash-example";
              package = packages.bash-example;
              repository = "example.invalid/team/project";
            }
            // args
          )).drvPath
        ).success;
    in
    check true (
      accepts { }
      && !accepts { name = "../other"; }
      && !accepts { name = "unsafe$variable"; }
      && !accepts {
        package = packages.bash-example // {
          meta.mainProgram = "dir/program";
        };
      }
      && !accepts { repository = "team/../other"; }
      && !accepts { files = "result.txt"; }
      && !pkgs.lib.any (file: accepts { files = [ file ]; }) [
        ""
        "/absolute"
        "a//b"
        "a/../b"
        ".git/config"
        "a/"
        "path/."
      ]
    );
  testArtifactRecoveryShouldRequireExplicitFixedOutputsWithoutExternalEffects =
    let
      accepts =
        fields:
        acceptsArtifacts {
          packages.bash-example = {
            files = [ "result.txt" ];
            recovery = "generate";
          }
          // fields;
        };
    in
    check true (
      accepts { }
      && accepts { recovery = "pull"; }
      && !accepts { files = [ ]; }
      && !accepts { recovery = "unknown"; }
      && !accepts { externalEffects = "Publishes results."; }
      && !accepts {
        files = [
          "duplicate"
          "duplicate"
        ];
      }
      && !acceptsArtifacts {
        packages.bash-example = {
          recovery = "generate";
          role = "cli";
        };
      }
    );
  testArtifactRepositoryShouldRejectAnAbsolutePath = check false (acceptsArtifacts {
    packages.bash-example.files = [ ];
    repository = "/absolute";
  });
  testCheckSourcesShouldFollowTheConfiguredTools =
    let
      before = checksFor [ ];
      changed =
        file:
        let
          after = checksFor [ file ];
        in
        builtins.filter (name: before.${name}.drvPath != after.${name}.drvPath) [
          "formatter"
          "layout"
          "lint"
        ];
      checksFor =
        files:
        (sampleFlake {
          artifacts = { };
          files = [
            ./fixtures/example/main.py
            ./fixtures/rust-native/main.nix
          ]
          ++ files;
        }).checks.${system};
    in
    check true (
      changed ./fixtures/rust-native/src/main.rs == [ ]
      &&
        changed ./fixtures/example/support.py == [
          "formatter"
          "lint"
        ]
      &&
        changed ./fixtures/example/ms.tex == [
          "formatter"
          "layout"
        ]
      &&
        changed ./fixtures/example/test_main.py == [
          "formatter"
          "layout"
          "lint"
        ]
      &&
        changed ./fixtures/python_native/src/native_example/__init__.py == [
          "formatter"
          "lint"
        ]
    );
  testCheckSourcesShouldKeepUnknownPatterns =
    let
      inherit
        (import ./check-sources.nix {
          inherit (pkgs) lib;
          src = ./fixtures;
        })
        treefmt
        ;
    in
    check true (
      treefmt { } == ./fixtures
      && treefmt { custom.includes = [ "src/*.py" ]; } == ./fixtures
      && treefmt { custom.includes = [ ]; } == ./fixtures
    );
  testChecksShouldIncludeTheFormatterAndAllPackages = check true (
    checks.formatter == consumer.formatter.${system}.passthru.tests.check
    && pkgs.lib.all (name: checks."pkgs-${name}" == packages.${name}) (builtins.attrNames packages)
  );
  testCompactPackageMetadataAndChecks =
    let
      inherit (compact.packages.${system}) shared summary;
      results = compact.checks.${system};
    in
    check true (
      shared.afairesiKind == "python"
      && !(shared.meta ? mainProgram)
      && shared.meta.description == "Shared data for the example report"
      && summary.meta.mainProgram == "summary"
      && summary.afairesiRecovery == "generate"
      && results ? pkgs-summary-artifact
      && results ? smoke-shared
      && results ? summary
      && !(results ? shared)
    );
  testCompactPackagesRequireOneEntryPointOrAnExplicitBuilder = check true (
    !(builtins.tryEval (buildExample { }).drvPath).success
    && (buildExample { builder = "python"; }).meta.mainProgram == "example"
    && !(builtins.tryEval (buildExample { builder = "incorrect"; }).drvPath).success
    && !(builtins.tryEval
      (buildExample {
        builder = "python";
        testInputs = "incorrect";
      }).drvPath
    ).success
    && !(builtins.tryEval
      (buildExample {
        builder = "latex";
        testInputs = [ ];
      }).drvPath
    ).success
    && !(builtins.tryEval
      (buildExample {
        builder = "python";
        executable = false;
      }).drvPath
    ).success
    && !(builtins.tryEval
      (buildExample {
        builder = "python";
        description = "First";
        meta.description = "Second";
      }).drvPath
    ).success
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
      "smoke-bash-example"
      "smoke-example"
      "smoke-rust-native"
      "ty-example"
    ]
    ++ pkgs.lib.optionals (system == "x86_64-linux") [
      "exampleVm"
      "nixos-example"
    ]
  )) (builtins.attrNames checks);
  testDeclarationsShouldRejectUnknownFieldsAndPackageNames = check true (
    !acceptsArtifacts {
      otherPackages = [ "bash-example" ];
      packages.bash-example.role = "job";
    }
    && !acceptsArtifacts {
      externalEffect.bash-example = "Sends email.";
      packages.bash-example.role = "job";
    }
    && !acceptsArtifacts {
      packages = {
        absent.role = "cli";
        bash-example.role = "cli";
      };
    }
  );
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
  testExecutablesShouldHaveOneValidRoleOrAnOutputList = check true (
    !acceptsArtifacts { }
    && !acceptsArtifacts { packages.bash-example = [ ]; }
    && !acceptsArtifacts { packages.bash-example.role = "artifact"; }
    && !acceptsArtifacts { packages.bash-example.role = "library"; }
    && !acceptsArtifacts { packages.bash-example.role = "unknown"; }
  );
  testExternalEffectsShouldBeSingleLineDescriptions =
    let
      accepts =
        externalEffects:
        acceptsArtifacts {
          packages.bash-example = {
            inherit externalEffects;
            role = "job";
          };
        };
    in
    check true (!accepts " " && !accepts "line\nbreak" && !accepts true);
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
  testNixSuitesShouldNeverPassWithoutRunningSelectedCases =
    let
      accepts = suite: (builtins.tryEval (runner suite).drvPath).success;
      good = check 1 1;
      runner =
        (import ./checks.nix {
          inherit pkgs;
          name = "example";
          package = packages.example;
        }).nix;
    in
    check true (
      accepts { testOne = good; }
      && accepts {
        one = good;
        tests = [ "one" ];
      }
      && !accepts { }
      && !accepts { typo = good; }
      && !accepts { testOne.expr = 1; }
      && !accepts { tests = [ 1 ]; }
      && !accepts {
        testOne = good;
        tests = [ "missing" ];
      }
    );
  testPackageBuildersShouldReceiveConsumerConfigurationAndOverlays = check {
    afairesiContract = true;
    allowUnfree = true;
    cudaSupport = true;
  } packages.example.consumerConfig;
  testPackageChecksShouldExposeOnlySupportedPassthruTests = check true (
    checks.pkgs-python_native-contract == packages.python_native.passthru.tests.contract
    && !(overridden.checks.${system} ? pkgs-example-unavailable)
  );
  testPackageDeclarationsShouldKeepRolesOutputsAndEffectsTogether =
    let
      accepts = entry: acceptsArtifacts { packages.bash-example = entry; };
      command = packageFor {
        packages.bash-example = {
          externalEffects = "Writes files.";
          role = "job";
        };
      };
      generator = packageFor {
        packages.bash-example = {
          externalEffects = "Publishes results.";
          files = [ ];
        };
      };
    in
    check true (
      command.afairesiRole == "job"
      && command.afairesiExternalEffects == "Writes files."
      && generator.afairesiRole == "artifact"
      && generator.afairesiExternalEffects == "Publishes results."
      && !accepts {
        files = [ ];
        role = "job";
      }
      && !accepts { files = "result"; }
      && !accepts {
        effect = "Writes.";
        role = "job";
      }
      && !accepts { externalEffects = "Writes."; }
    );
  testPackageRolesAndEffectsShouldNotChangeBuilds =
    let
      command = packageFor { packages.bash-example.role = "cli"; };
      job = packageFor {
        packages.bash-example = {
          externalEffects = "Sends email.";
          role = "job";
        };
      };
      server = packageFor { packages.bash-example.role = "server"; };
    in
    check true (
      packages.nix-library.afairesiRole == "library"
      && command.afairesiRole == "cli"
      && command.afairesiExternalEffects == null
      && job.afairesiRole == "job"
      && job.afairesiExternalEffects == "Sends email."
      && job.drvPath == command.drvPath
      && server.afairesiRole == "server"
      && server.drvPath == command.drvPath
    );
  testPythonBuilderShouldRequireImportableModuleNames = check false (
    pkgs.lib.any (src: acceptsPythonPackage { inherit src; }) [
      "/invalid/123"
      "/invalid/café"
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
  testPythonTestFilteringShouldSupportFilesetSources =
    let
      example = buildExample {
        builder = "python";
        src =
          (pkgs.lib.fileset.toSource {
            fileset = ./fixtures/example;
            root = ./fixtures;
          })
          + "/example";
      };
      installed = builtins.readDir example.src;
      suite = builtins.readDir example.afairesiTestSrc;
    in
    check true (
      installed ? "support.py"
      && !(installed ? "test_main.py")
      && !(installed ? "default.nix")
      && suite ? "test_main.py"
      && !(suite ? "default.nix")
    );
  testPythonTestInputsShouldOnlyChangeTestEnvironments =
    let
      after = checksFor [ pkgs.python3Packages.colorama ];
      before = checksFor [ ];
      checksFor =
        testInputs:
        (sampleFlake {
          overrides.packages.${system}.example = buildExample {
            inherit testInputs;
            builder = "python";
          };
          artifacts.packages.example.role = "cli";
          files = [ ./fixtures/example ];
        }).checks.${system};
    in
    check true (
      before.pkgs-example.drvPath == after.pkgs-example.drvPath
      && before.smoke-example.drvPath == after.smoke-example.drvPath
      && before.example.drvPath != after.example.drvPath
      && before.ty-example.drvPath != after.ty-example.drvPath
      && before.devshell-example-test.drvPath != after.devshell-example-test.drvPath
    );
  testPythonWheelsShouldDeriveTheSourceFromTheFinalVersion =
    let
      updated = wheel.overridePythonAttrs { version = "2.0"; };
      wheel = inputs.self.lib.mkPythonWheel {
        inherit pkgs;
        hash = pkgs.lib.fakeHash;
        pname = "sample";
        version = "1.0";
      };
    in
    check true (
      wheel.src.name == "sample-1.0-py3-none-any.whl" && updated.src.name == "sample-2.0-py3-none-any.whl"
    );
  testRuntimeHooksShouldStayOutsideThePackageBuild = check false (
    packages.example.drvAttrs ? runtimeHook
  );
  testSmokeArgumentsShouldRequireASafeCommand =
    let
      accepts =
        package:
        (builtins.tryEval
          (import ./checks.nix {
            inherit pkgs package;
            name = "example";
          }).smoke
        ).success;
      command = packages.bash-example // {
        smokeArgs = [ "--help" ];
      };
    in
    check true (
      accepts command
      && !accepts (command // { afairesiExternalEffects = "Writes a report."; })
      && !accepts (command // { runtimeHook = "exit 1"; })
    );
  testSmokeChecksShouldSkipImportsWithExternalEffects =
    let
      library = compact.packages.${system}.shared;
      smoke =
        package:
        (import ./checks.nix {
          inherit package pkgs;
          name = "shared";
        }).smoke;
    in
    check true (
      (smoke library) ? smoke-shared
      && smoke (library // { afairesiExternalEffects = "Writes to a device."; }) == { }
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
