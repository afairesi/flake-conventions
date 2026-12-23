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
  acceptsArtifacts = declaration: (builtins.tryEval (packageFor declaration).drvPath).success;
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
          artifacts.roles = {
            bash-example = "cli";
            example = "cli";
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
    acceptsArtifacts { packages.bash-example = [ "nested/result.txt" ]; }
    && !acceptsArtifacts { packages.bash-example = [ "../escape" ]; }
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
    packages.bash-example = [ ];
    repository = "/absolute";
  });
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
  testDeclarationsShouldRejectUnknownFieldsAndPackageNames = check true (
    !acceptsArtifacts {
      otherPackages = [ "bash-example" ];
      roles.bash-example = "job";
    }
    && !acceptsArtifacts {
      externalEffect.bash-example = "Sends email.";
      roles.bash-example = "job";
    }
    && !acceptsArtifacts {
      roles = {
        absent = "cli";
        bash-example = "cli";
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
    && !acceptsArtifacts {
      packages.bash-example = [ ];
      roles.bash-example = "job";
    }
    && !acceptsArtifacts { roles.bash-example = "artifact"; }
    && !acceptsArtifacts { roles.bash-example = "library"; }
    && !acceptsArtifacts { roles.bash-example = "unknown"; }
  );
  testExternalEffectsShouldBeSingleLineDescriptionsOfKnownPackages =
    let
      accepts =
        externalEffects:
        acceptsArtifacts {
          inherit externalEffects;
          roles.bash-example = "job";
        };
    in
    check true (
      !accepts { absent = "Sends email."; }
      && !accepts { bash-example = " "; }
      && !accepts { bash-example = "line\nbreak"; }
      && !accepts { bash-example = true; }
    );
  testFormatterShouldBeAvailableOnEveryPackageSystem = check (builtins.attrNames consumer.packages) (
    builtins.attrNames consumer.formatter
  );
  testGeneratorsWithAnEmptyOutputListShouldRetainTheirDeclaredEffects =
    let
      artifact = packageFor {
        externalEffects.bash-example = "Publishes results.";
        packages.bash-example = [ ];
      };
    in
    check true (
      artifact.afairesiRole == "artifact" && artifact.afairesiExternalEffects == "Publishes results."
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
      && !accepts {
        externalEffects = " ";
        role = "job";
      }
      && !acceptsArtifacts {
        packages.bash-example.role = "cli";
        roles.bash-example = "job";
      }
      && !acceptsArtifacts {
        externalEffects.bash-example = "Writes twice.";
        packages.bash-example = {
          externalEffects = "Writes.";
          files = [ ];
        };
      }
    );
  testPackageRolesAndEffectsShouldNotChangeBuilds =
    let
      command = packageFor { roles.bash-example = "cli"; };
      job = packageFor {
        externalEffects.bash-example = "Sends email.";
        roles.bash-example = "job";
      };
      server = packageFor { roles.bash-example = "server"; };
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
