afairesiInputs:
let
  formatter =
    { pkgs, self }:
    let
      inherit (pkgs.stdenv.hostPlatform) system;
      inherit (afairesiInputs.self.packages.${system}) normalize-nix-bindings uncomment;
      uncommentOptions = [
        "--config"
        "${pkgs.writeText "uncomment.toml" ""}"
        "--no-gitignore"
      ];
    in
    mkTreefmtTool {
      inherit pkgs self;
      module = {
        enableDefaultExcludes = false;
        programs = {
          oxfmt = {
            enable = true;
            priority = 5;
          };
          ruff-format = {
            enable = true;
            priority = 5;
          };
          shfmt = {
            enable = true;
            indent_size = 2;
          };
          terraform = {
            enable = true;
            includes = [ "*.tf" ];
          };
          texfmt = {
            enable = true;
            priority = 5;
          };
        };
        settings.formatter = {
          format-nix = {
            command = pkgs.writeShellApplication {
              name = "format-nix";
              runtimeInputs = [
                normalize-nix-bindings
                uncomment
                pkgs.coreutils
                pkgs.diffutils
                pkgs.nixfmt
              ];
              text = ''
                workspace=$(mktemp -d)
                trap 'rm -rf "$workspace"' EXIT
                sources=()
                temporaries=()
                validation=()
                for source in "$@"; do
                  if [ -L "$source" ]; then
                    continue
                  fi
                  relative="''${#sources[@]}/''${source##*/}"
                  install -Dm644 -- "$source" "$workspace/input/$relative"
                  sources+=("$source")
                  temporaries+=("$workspace/input/$relative")
                  validation+=("$workspace/check/$relative")
                done
                if (( ''${#sources[@]} == 0 )); then
                  exit 0
                fi
                cp -R "$workspace/input" "$workspace/check"
                if ! nixfmt "''${validation[@]}" 2>/dev/null; then
                  for index in "''${!sources[@]}"; do
                    nixfmt --filename="''${sources[index]}" - < "''${temporaries[index]}" > /dev/null
                  done
                fi
                uncomment ${pkgs.lib.escapeShellArgs uncommentOptions} "''${temporaries[@]}"
                normalize-nix-bindings "''${temporaries[@]}"
                nixfmt "''${temporaries[@]}"
                for index in "''${!sources[@]}"; do
                  source="''${sources[index]}"
                  temporary="''${temporaries[index]}"
                  if ! cmp -s -- "$source" "$temporary"; then
                    cat "$temporary" > "$source"
                  fi
                done
              '';
            };
            includes = [ "*.nix" ];
            priority = 5;
          };
          google-java-format = {
            command = pkgs.google-java-format;
            includes = [ "*.java" ];
            options = [
              "--aosp"
              "--replace"
            ];
          };
          oxfmt.options = [
            "--config"
            "${pkgs.writeText "oxfmt.json" (
              builtins.toJSON {
                endOfLine = "lf";
                insertFinalNewline = true;
                printWidth = 100;
                singleQuote = false;
                tabWidth = 2;
                useTabs = false;
              }
            )}"
            "--disable-nested-config"
            "--ignore-path"
            "/dev/null"
          ];
          ruff-format.options = [
            "--isolated"
            (ruffTarget pkgs)
          ];
          ssort = {
            command = pkgs.python314Packages.ssort;
            includes = [ "*.py" ];
            priority = 3;
          };
          texfmt.options = [ "--noconfig" ];
          uncomment = {
            command = uncomment;
            includes = [
              "*.py"
              "*.pyi"
              "*.html"
              "*.js"
              "*.jsx"
              "*.mjs"
              "*.cjs"
              "*.ts"
              "*.tsx"
              "*.css"
              "*.scss"
              "*.vue"
              "*.yaml"
              "*.yml"
              "*.jsonc"
              "*.json5"
              "*.tex"
              "*.sty"
              "*.cls"
            ];
            options = uncommentOptions ++ [
              "--ignore"
              "ty: ignore"
            ];
            priority = 1;
          };
        };
      };
    };
  layout = import ./layout.nix afairesiInputs.nixpkgs.lib;
  layoutCheck =
    { pkgs, src }:
    let
      python = pkgs.python3.withPackages (_: [
        afairesiInputs.self.packages.${pkgs.stdenv.hostPlatform.system}.flake_layout
      ]);
    in
    pkgs.runCommand "afairesi-layout-check"
      {
        src =
          (import ./check-sources.nix {
            inherit (pkgs) lib;
            inherit src;
          }).layout;
      }
      ''
        ${python}/bin/python - "$src" <<'PY'
        import sys
        from pathlib import Path
        from flake_layout import validate_flake_source

        try:
            validate_flake_source(Path(sys.argv[1]).resolve())
        except (OSError, SyntaxError, ValueError) as error:
            sys.exit(f"error: {error}")
        PY
        touch "$out"
      '';
  lint =
    {
      pkgs,
      pythonPackageNames ?
        (packageNamesByKind self.packages.${pkgs.stdenv.hostPlatform.system}).python or [ ],
      self,
      withTy ? true,
    }:
    let
      inherit (pkgs.stdenv.hostPlatform) system;
      tflintConfig = pkgs.writeText "tflint.hcl" ''
        plugin "terraform" {
          enabled = true
          preset  = "all"
        }
      '';
    in
    mkTreefmtTool {
      inherit pkgs self;
      module = {
        programs = {
          shellcheck = {
            enable = true;
            package = pkgs.writeShellApplication {
              name = "shellcheck";
              runtimeInputs = [ pkgs.shellcheck ];
              text = ''
                for file in "$@"; do
                  IFS= read -r -n 2 prefix < "$file" || true
                  config=--norc
                  if [[ $prefix != '#!' ]]; then
                    config=--rcfile=${pkgs.writeText "shellcheckrc" "shell=bash\n"}
                  fi
                  shellcheck "$config" -- "$file"
                done
              '';
            };
          };
          yamllint = {
            enable = true;
            settings.extends = "default";
          };
        };
        settings.formatter = {
          deadnix = {
            command = pkgs.deadnix;
            includes = [ "*.nix" ];
            options = [ "--fail" ];
          };
          oxlint = {
            command = pkgs.oxlint;
            includes = [
              "*.js"
              "*.jsx"
              "*.mjs"
              "*.cjs"
              "*.ts"
              "*.tsx"
            ];
            options = [
              "--config"
              "${pkgs.writeText "oxlint.json" "{}"}"
              "--disable-nested-config"
              "--no-ignore"
              "-D"
              "all"
              "-A"
              "unicorn/empty-brace-spaces"
            ];
          };
          ruff-check = {
            command = pkgs.ruff;
            includes = [
              "*.py"
              "*.pyi"
            ];
            options = [
              "check"
              "--isolated"
              (ruffTarget pkgs)
              "--config=namespace-packages=${builtins.toJSON pythonPackageNames}"
              "--no-fix"
              "--extend-select=ALL"
              "--extend-ignore=W191,D203,D206,D300,Q000,Q001,Q002,Q003,Q004,COM812,COM819"
              "--per-file-ignores=${
                pkgs.lib.concatMapStringsSep "," (pattern: "${pattern}:INP001") layout.pythonTestPatterns
              }"
            ];
          };
          statix = {
            command = pkgs.writeShellApplication {
              name = "statix-check";
              runtimeInputs = [ pkgs.statix ];
              text = ''
                for file in "$@"; do
                  statix check --config ${pkgs.writeText "statix.toml" ""} --unrestricted "$file"
                done
              '';
            };
            includes = [ "*.nix" ];
          };
          tflint = {
            command = pkgs.writeShellApplication {
              name = "tflint-check";
              runtimeInputs = [
                pkgs.coreutils
                pkgs.tflint
              ];
              text = ''
                declare -A checked
                for file in "$@"; do
                  directory=$(dirname -- "$file")
                  if [[ ! -v 'checked[$directory]' ]]; then
                    tflint --chdir="$directory" --config=${tflintConfig} --minimum-failure-severity=notice
                    checked[$directory]=1
                  fi
                done
              '';
            };
            includes = [ "*.tf" ];
          };
        }
        // pkgs.lib.genAttrs' (pkgs.lib.optionals withTy pythonPackageNames) (
          name:
          let
            environment = mkTestEnvironment {
              inherit pkgs;
              packageDrv = self.packages.${system}.${name};
            };
          in
          {
            name = "ty-${name}";
            value = {
              command = pkgs.writeShellApplication {
                name = "ty-${name}";
                text = ''
                  cd -- ${pkgs.lib.escapeShellArg name}
                  ${environment.tyCommand}
                '';
              };
              includes = [
                "${name}/*.py"
                "${name}/*.pyi"
              ];
            };
          }
        );
      };
      readOnly = true;
    };
  mkFlake =
    {
      artifacts ? { },
      inputs,
      nixpkgs ? { },
      systems ? [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ],
    }:
    let
      inherit (repositoryInputs) self;
      buildPackage =
        system: pname: entry:
        let
          artifactPath = "${artifacts.repository}/${pname}/tmp";
          canRun = !(entry ? externalEffects) && (package.runtimeHook or "") == "";
          check = package.artifactCheck or (canRun && (kind == "latex" || recovery == "generate"));
          definition = import (directory + "/default.nix");
          directory = /. + builtins.unsafeDiscardStringContext (toString source) + "/${pname}";
          isArtifact = entry ? files;
          kind = package.afairesiKind or "generic";
          package =
            if lib.isDerivation record then
              record
            else
              import ./package.nix {
                inherit (scope system pname) conventions;
                inherit
                  artifactPath
                  directory
                  pkgs
                  pname
                  record
                  role
                  ;
              };
          pkgs = packageSets.${system};
          record =
            if lib.isFunction definition then
              definition (builtins.intersectAttrs (lib.functionArgs definition) (scope system pname))
            else
              definition;
          recovery = entry.recovery or null;
          result =
            if isArtifact then
              import ./artifact.nix {
                inherit package pkgs;
                inherit (artifacts) repository;
                inherit recovery;
                inherit (entry) files;
                name = pname;
              }
            else
              package;
          role = entry.role or "artifact";
          runnable = kind == "latex" || package ? meta.mainProgram;
          verify = isArtifact && check != false && !(package ? passthru.tests.artifact);
        in
        assert lib.assertMsg (
          runnable == (role != "library")
          && (kind != "html" || role == "server")
          && (kind != "latex" || isArtifact)
        ) "Package ${pname} cannot have role ${role} with its ${kind} builder and executable setting";
        assert lib.assertMsg
          (
            !(package ? artifactCheck)
            || (
              isArtifact
              && !(package ? passthru.tests.artifact)
              && (check == false || (canRun && (check == true || builtins.isString check)))
            )
          )
          "${pname}: artifactCheck needs a generator without external effects, runtime hooks or another artifact test";
        result.overrideAttrs (previous: {
          passthru =
            (previous.passthru or { })
            // {
              afairesiExternalEffects = entry.externalEffects or null;
              afairesiRecovery = recovery;
              afairesiRole = role;
            }
            // lib.optionalAttrs isArtifact {
              afairesiArtifactPath = artifactPath;
            }
            // lib.optionalAttrs verify {
              tests = (previous.passthru.tests or { }) // {
                artifact =
                  (import ./checks.nix {
                    inherit pkgs;
                    name = pname;
                    package = result;
                  }).artifact
                    {
                      inherit artifactPath check recovery;
                      inherit (entry) files;
                    };
              };
            };
        });
      config = nixpkgs.config or { };
      customNixpkgs = config != { } || overlays != [ ];
      declarations =
        let
          entries = artifacts.packages or { };
          names = builtins.attrNames entries;
          validate =
            name: entry:
            assert lib.assertMsg (
              builtins.isAttrs entry
              &&
                builtins.removeAttrs entry [
                  "role"
                  "files"
                  "recovery"
                  "externalEffects"
                ] == { }
              && (entry ? role) != (entry ? files)
            ) "${name}: declare either role or files in artifacts.packages";
            assert lib.assertMsg (
              if entry ? role then
                builtins.elem entry.role [
                  "server"
                  "cli"
                  "job"
                  "library"
                ]
              else
                builtins.isList entry.files
            ) "${name}: use server, cli, job or library for role, or a list of files for generators";
            assert lib.assertMsg (
              !(entry ? externalEffects)
              || (
                builtins.isString entry.externalEffects
                && builtins.match ".*[^[:space:]].*" entry.externalEffects != null
                && builtins.match "[^[:cntrl:]]*" entry.externalEffects != null
              )
            ) "${name}: externalEffects requires a nonempty single-line description";
            assert lib.assertMsg (
              !(entry ? recovery)
              || (
                entry ? files
                && entry.files != [ ]
                && builtins.elem entry.recovery [
                  "generate"
                  "pull"
                ]
                && !(entry ? externalEffects)
              )
            ) "Recovery for ${name} requires fixed outputs, no external effects and generate or pull";
            entry;
        in
        assert lib.assertMsg (
          builtins.removeAttrs artifacts [
            "repository"
            "packages"
          ] == { }
        ) "Use only repository and packages in artifacts";
        assert lib.assertMsg (names == packageNames) (
          "Classify each package in artifacts.packages. "
          + "Missing: ${builtins.toJSON (builtins.attrNames (builtins.removeAttrs packageDirectories names))}; "
          + "unknown: ${builtins.toJSON (builtins.attrNames (builtins.removeAttrs entries packageNames))}."
        );
        builtins.mapAttrs validate entries;
      discover =
        marker:
        lib.filterAttrs (
          name: type: type == "directory" && builtins.pathExists (source + "/${name}/${marker}")
        ) (builtins.readDir source);
      environments = lib.genAttrs systems (
        system:
        lib.genAttrs
          (builtins.concatMap (kind: namesByKind.${system}.${kind} or [ ]) [
            "bash"
            "python"
          ])
          (
            name:
            mkTestEnvironment {
              packageDrv = self.packages.${system}.${name};
              pkgs = packageSets.${system};
            }
          )
      );
      hostsFor =
        system:
        lib.filterAttrs (_: configuration: configuration.pkgs.stdenv.hostPlatform.system == system) (
          self.nixosConfigurations or { }
        );
      lib = repositoryInputs.nixpkgs.lib;
      mergeChecks =
        groups:
        let
          duplicates = lib.filterAttrs (_: values: builtins.length values > 1) (
            builtins.groupBy (entry: entry.name) entries
          );
          entries = builtins.concatMap (lib.mapAttrsToList lib.nameValuePair) groups;
          merged = builtins.listToAttrs entries;
        in
        assert lib.assertMsg (
          builtins.length entries == builtins.length (builtins.attrNames merged)
        ) "Generated check names collide: ${builtins.toJSON (builtins.attrNames duplicates)}";
        merged;
      namesByKind = builtins.mapAttrs (_: packageNamesByKind) registered;
      overlays = nixpkgs.overlays or [ ];
      packageDirectories = discover "default.nix";
      packageNames = builtins.attrNames packageDirectories;
      packageSets = lib.genAttrs systems (
        system:
        if customNixpkgs then
          import repositoryInputs.nixpkgs {
            inherit config overlays;
            localSystem.system = system;
          }
        else
          repositoryInputs.nixpkgs.legacyPackages.${system}
      );
      pythonTests = lib.genAttrs packageNames (
        name: layout.pythonTests (builtins.readDir (source + "/${name}"))
      );
      registered = lib.genAttrs systems (
        system: builtins.intersectAttrs declarations self.packages.${system}
      );
      repositoryInputs = {
        inherit (afairesiInputs) nixpkgs;
      }
      // inputs;
      scope = system: pname: {
        inherit system pname;
        conventions = afairesiInputs.self.packages.${system};
        inputs = repositoryInputs;
        packages = self.packages.${system};
        pkgs = packageSets.${system};
        pythonPackages = packageSets.${system}.python3.pkgs;
      };
      source = self.outPath;
      supported =
        system: lib.filterAttrs (_: lib.meta.availableOn packageSets.${system}.stdenv.hostPlatform);
      testedNames =
        system: kind:
        builtins.filter (name: builtins.pathExists (source + "/${name}/${layout.tests.${kind}}")) (
          namesByKind.${system}.${kind} or [ ]
        );
    in
    {
      apps = lib.genAttrs systems (
        system:
        lib.mapAttrs
          (name: package: {
            meta = {
              description = "Run ${name}";
            }
            // (package.meta or { });
            program = toString (
              packageSets.${system}.writeShellScript "${name}-run" ''
                set -e
                ${package.runtimeHook}
                exec ${lib.getExe package} "$@"
              ''
            );
            type = "app";
          })
          (
            lib.filterAttrs (
              _: package: package ? runtimeHook && package.runtimeHook != ""
            ) self.packages.${system}
          )
        // lib.mapAttrs (mkPublishApp packageSets.${system}) (
          lib.filterAttrs (_: package: package ? publishScript) self.packages.${system}
        )
      );
      checks = lib.genAttrs systems (
        system:
        let
          packages = registered.${system};
          pkgs = packageSets.${system};
          testEnvironments = environments.${system};
        in
        mergeChecks (
          [
            (lib.genAttrs (testedNames system "bash") (
              name:
              pkgs.runCommand name
                (
                  testEnvironments.${name}.environment
                  // {
                    src = packages.${name}.afairesiTestSrc;
                  }
                )
                ''
                  cp -R "$src" source
                  chmod -R u+w source
                  cd source
                  count=$(bats --count ${layout.tests.bash})
                  if [[ "$count" == 0 ]]; then
                    echo "No Bats tests found in ${name}/${layout.tests.bash}" >&2
                    exit 1
                  fi
                  bats ${layout.tests.bash}
                  touch "$out"
                ''
            ))
            (lib.genAttrs (testedNames system "generic") (
              name:
              let
                args = (scope system name) // {
                  inherit lib;
                  packageDrv = package;
                };
                package = packages.${name};
                suite = import (source + "/${name}/${layout.tests.generic}");
              in
              (import ./checks.nix { inherit name package pkgs; }).nix (
                if lib.isFunction suite then
                  suite (builtins.intersectAttrs (lib.functionArgs suite) args)
                else
                  suite
              )
            ))
            (lib.genAttrs
              (builtins.filter (name: pythonTests.${name} != [ ]) (namesByKind.${system}.python or [ ]))
              (
                name:
                pythonCheck {
                  inherit name pkgs;
                  packageDrv = packages.${name};
                  testEnvironment = testEnvironments.${name};
                  tests = pythonTests.${name};
                }
              )
            )
            (lib.genAttrs' (namesByKind.${system}.python or [ ]) (
              name:
              let
                check = "ty-${name}";
                environment = testEnvironments.${name};
              in
              lib.nameValuePair check (
                pkgs.runCommandLocal check { inherit (environment) src; } ''
                  cd "$src"
                  ${environment.tyCommand}
                  touch "$out"
                ''
              )
            ))
            (lib.mapAttrs' (name: shell: lib.nameValuePair "devshell-${name}" shell) self.devShells.${system})
            {
              formatter = self.formatter.${system}.passthru.tests.check;
              layout = layoutCheck {
                inherit pkgs;
                src = source;
              };
              lint =
                (lint {
                  inherit pkgs self;
                  pythonPackageNames = namesByKind.${system}.python or [ ];
                  withTy = false;
                }).passthru.tests.check;
            }
          ]
          ++ lib.mapAttrsToList (host: configuration: {
            "${host}Vm" = mkHostCheck {
              inherit host configuration pkgs;
            };
            "nixos-${host}" = configuration.config.system.build.toplevel;
          }) (hostsFor system)
          ++ lib.concatLists (
            lib.mapAttrsToList (name: package: [
              { "pkgs-${name}" = package; }
              (import ./checks.nix { inherit name pkgs package; }).smoke
              (lib.mapAttrs' (testName: test: lib.nameValuePair "pkgs-${name}-${testName}" test) (
                supported system (package.passthru.tests or { })
              ))
            ]) packages
          )
        )
      );
      devShells = lib.genAttrs systems (
        system:
        lib.mapAttrs' (name: environment: {
          name = "${name}-test";
          value = environment.shell;
        }) environments.${system}
      );
      formatter = lib.genAttrs systems (
        system:
        formatter {
          inherit self;
          pkgs = packageSets.${system};
        }
      );
      nixosConfigurations = lib.genAttrs (builtins.attrNames (discover "configuration.nix")) (
        hostName:
        repositoryInputs.nixpkgs.lib.nixosSystem {
          modules = [
            (source + "/${hostName}/configuration.nix")
            (
              { config, lib, ... }:
              lib.optionalAttrs customNixpkgs {
                nixpkgs.pkgs = lib.mkDefault packageSets.${config.nixpkgs.hostPlatform.system};
              }
            )
          ];
          specialArgs = {
            inherit hostName;
            inputs = repositoryInputs;
          };
        }
      );
      packages = lib.genAttrs systems (
        system:
        let
          moduleNames = map (name: builtins.replaceStrings [ "-" ] [ "_" ] name) (
            builtins.attrNames (
              lib.filterAttrs (_: package: (package.afairesiKind or "generic") == "python") packages
            )
          );
          packages = supported system (builtins.mapAttrs (buildPackage system) declarations);
        in
        assert lib.assertMsg (
          builtins.length (builtins.attrNames (builtins.groupBy lib.id moduleNames))
          == builtins.length moduleNames
        ) "Afairesi Python packages have colliding installed module names";
        packages
      );
    };
  mkHostCheck =
    {
      configuration,
      host,
      pkgs,
    }:
    let
      inherit (pkgs) lib;
      hasDisko = builtins.attrNames (configuration.config.disko.devices or { }) != [ ];
      instrumented = configuration.extendModules {
        modules = [
          (
            if hasDisko then
              {
                virtualisation.vmVariantWithDisko.virtualisation.graphics = lib.mkForce false;
              }
            else
              {
                virtualisation.vmVariant.virtualisation.graphics = lib.mkForce false;
              }
          )
          ({ modulesPath, ... }: {
            imports = [ (modulesPath + "/testing/test-instrumentation.nix") ];
            users.users.root.initialHashedPassword = lib.mkForce null;
          })
        ];
      };
      name = "${host}Vm";
      startScript = pkgs.writeShellScript "start-${name}" (
        if hasDisko then
          ''
            set -e
            ${pkgs.util-linux}/bin/setsid ${vm}/bin/disko-vm "$@" &
            vm_pid=$!
            trap 'kill -- -"$vm_pid" 2>/dev/null || true; wait "$vm_pid" 2>/dev/null || true' EXIT
            trap 'exit 130' INT
            trap 'exit 143' TERM
            wait "$vm_pid"
          ''
        else
          ''
            exec ${vm}/bin/run-*-vm "$@"
          ''
      );
      vm = if hasDisko then vmConfig.system.build.vmWithDisko else vmConfig.system.build.vm;
      vmConfig =
        if hasDisko then
          instrumented.config.virtualisation.vmVariantWithDisko
        else
          instrumented.config.virtualisation.vmVariant;
    in
    pkgs.testers.runNixOSTest {
      inherit name;
      globalTimeout = 600;
      nodes = { };
      requiredFeatures.kvm = pkgs.stdenv.hostPlatform.isLinux;
      testScript = ''
        machine = create_machine(start_command="${startScript}", name="machine")
        driver.machines_qemu.append(machine)
        machine.start()
        machine.wait_for_unit("local-fs.target")
        machine.wait_for_unit("multi-user.target")
        machine.shutdown()
      '';
    };
  mkPublishApp = pkgs: name: package: {
    inherit (package) meta;
    program = pkgs.lib.getExe (
      pkgs.writeShellApplication {
        inherit name;
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gitMinimal
          pkgs.nix
        ];
        text = "exec ${pkgs.runtimeShell} ${package.publishScript} ${pkgs.lib.escapeShellArg name} ${package}";
      }
    );
    type = "app";
  };
  mkTestEnvironment =
    { packageDrv, pkgs }:
    let
      dependencies =
        packageDrv.testInputs
        ++ pkgs.lib.concatMap (name: packageDrv.${name} or [ ]) [
          "buildInputs"
          "nativeBuildInputs"
          "propagatedBuildInputs"
          "propagatedNativeBuildInputs"
        ];
      fixturePlugin = pkgs.writeTextDir "_afairesi_fixtures.py" ''
        import os
        import pytest
        from hypothesis import settings

        ${pytestFixtures}


        @pytest.hookimpl(tryfirst=True)
        def pytest_load_initial_conftests() -> None:
            """Set reproducible Hypothesis defaults before loading package tests."""
            settings.register_profile("afairesi", max_examples=100, derandomize=True)
            settings.load_profile("afairesi")
      '';
      python = packageDrv.pythonModule.withPackages (
        ps:
        dependencies
        ++ [
          packageDrv
          ps.hypothesis
          ps.pytest
        ]
      );
      testVariables =
        pkgs.lib.optionalAttrs (packageDrv ? afairesiArtifactPath) {
          FLAKE_TEST_ARTIFACT_PATH = packageDrv.afairesiArtifactPath;
        }
        // pkgs.lib.optionalAttrs (packageDrv.meta ? mainProgram) {
          PACKAGE_E2E_EXECUTABLE = pkgs.lib.getExe packageDrv;
        };
    in
    {
      bash =
        let
          environment = {
            PACKAGE_E2E_EXECUTABLE = pkgs.lib.getExe packageDrv;
            nativeBuildInputs =
              dependencies
              ++ packageDrv.runtimeInputs
              ++ [
                packageDrv
                pkgs.bash
                pkgs.bats
              ];
          };
        in
        {
          inherit environment;
          shell = pkgs.mkShell environment;
        };
      python = {
        inherit fixturePlugin python testVariables;
        nativeBuildInputs = dependencies ++ [ python ] ++ packageDrv.runtimeInputs;
        shell = pkgs.mkShell (
          testVariables
          // {
            inputsFrom = [ packageDrv ];
            packages = [ python ] ++ packageDrv.testInputs ++ packageDrv.runtimeInputs;
            shellHook = ''
              export PYTHONPATH="${fixturePlugin}''${PYTHONPATH:+:$PYTHONPATH}"
              export PYTEST_PLUGINS="_afairesi_fixtures''${PYTEST_PLUGINS:+,$PYTEST_PLUGINS}"
            '';
          }
        );
        src = packageDrv.afairesiTestSrc;
        tyCommand = mkTyCommand {
          inherit pkgs python;
          inherit (packageDrv) afairesiPythonSources;
        };
      };
    }
    .${packageDrv.afairesiKind};
  mkTreefmtTool =
    {
      module,
      pkgs,
      readOnly ? false,
      self,
    }:
    let
      inherit
        (afairesiInputs.treefmt-nix.lib.evalModule pkgs {
          imports = [ module ];
          settings.excludes = [
            ".git/**"
            "**/.git/**"
          ];
        })
        config
        ;
      checkCommand = "${pkgs.lib.getExe tool} --no-cache --walk filesystem";
      tool = pkgs.writeShellApplication {
        name = "treefmt";
        passthru.tests.check =
          pkgs.runCommandLocal "treefmt-check"
            {
              meta.description = "Check the flake source tree with treefmt";
              src =
                (import ./check-sources.nix {
                  inherit (pkgs) lib;
                  src = self.outPath;
                }).treefmt
                  config.settings.formatter;
            }
            ''
              export HOME="$TMPDIR"
              export RUFF_CACHE_DIR="$TMPDIR/ruff-cache"
              export LC_ALL=${if pkgs.stdenv.hostPlatform.isDarwin then "en_US.UTF-8" else "C.UTF-8"}
              ${
                if readOnly then
                  ''
                    ${checkCommand} --working-dir "$src"
                  ''
                else
                  ''
                    cp -R "$src" project
                    chmod -R u+w project
                    ${checkCommand} --working-dir project
                    ${pkgs.lib.getExe pkgs.git} diff --no-index --exit-code -- "$src" project
                  ''
              }
              touch "$out"
            '';
        runtimeInputs = [ pkgs.git ];
        text = ''
          exec ${pkgs.lib.getExe config.package} --config-file=${config.build.configFile} \
            --tree-root-file=flake.nix --walk git "$@"
        '';
      };
    in
    tool;
  mkTyCommand =
    {
      afairesiPythonSources,
      pkgs,
      python,
    }:
    let
      tyConfig = pkgs.writeText "ty.toml" ''
        [rules]
        all = "error"

        [analysis]
        strict-equality-semantics = true
        strict-generic-narrowing = true
        return-type-inference = "always"
        respect-type-ignore-comments = false

        [terminal]
        error-on-warning = true
      '';
    in
    ''
      export PYTHONPATH=
      export XDG_CONFIG_HOME=${pkgs.emptyDirectory}
      ${pkgs.lib.getExe pkgs.ty} check \
        --config-file=${tyConfig} --project . --python ${python}/bin/python \
        ${pkgs.lib.escapeShellArgs (map (file: "./${file}") afairesiPythonSources)}
    '';
  packageNamesByKind =
    packages:
    builtins.groupBy (name: packages.${name}.afairesiKind or "generic") (builtins.attrNames packages);
  pytestFixtures = ''
    from pathlib import Path


    @pytest.fixture
    def flake_home(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
        """Give a test a disposable home and working directory."""
        monkeypatch.setenv("HOME", str(tmp_path))
        monkeypatch.chdir(tmp_path)
        return tmp_path


    @pytest.fixture
    def artifact_dir(flake_home: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
        """Use the declared output location, including for direct Python calls."""
        root = flake_home / os.environ.get("FLAKE_TEST_ARTIFACT_PATH", "tmp")
        root.mkdir(parents=True, exist_ok=True)
        monkeypatch.setenv("FLAKE_ARTIFACT_DIR", str(root))
        return root
  '';
  pythonCheck =
    {
      name,
      packageDrv,
      pkgs,
      testEnvironment,
      tests,
    }:
    let
      inherit (packageDrv) pythonModule;
      installedModule = "${packageDrv}/${pythonModule.sitePackages}/${packageDrv.pname}";
      pytestPlugin = pkgs.writeTextDir "_afairesi_coverage_support.py" ''
        import os
        from collections.abc import Generator

        import coverage
        import pytest


        @pytest.hookimpl(wrapper=True)
        def pytest_runtest_protocol(item: pytest.Item) -> Generator[None, object, object]:
            """Attribute test setup, execution, teardown, and children to their test."""
            previous = os.environ.get("AFAIRESI_TEST_CONTEXT", "")
            os.environ["AFAIRESI_TEST_CONTEXT"] = item.nodeid
            tracer = coverage.Coverage.current()
            if tracer is not None:
                tracer.switch_context(item.nodeid)
            try:
                return (yield)
            finally:
                os.environ["AFAIRESI_TEST_CONTEXT"] = previous
                if tracer is not None:
                    tracer.switch_context(previous)
      '';
      startup = pkgs.writeTextDir "sitecustomize.py" ''
        import coverage
        coverage.process_startup()
      '';
    in
    pkgs.runCommand "${name}-coverage"
      (
        {
          inherit (testEnvironment) src nativeBuildInputs;
        }
        // testEnvironment.testVariables
      )
      ''
        mkdir -p "$out"
        export COVERAGE_PROCESS_START="$TMPDIR/coverage.ini"
        unset AFAIRESI_TEST_CONTEXT
        cat > "$COVERAGE_PROCESS_START" <<EOF
        [run]
        core = ctrace
        context = \$AFAIRESI_TEST_CONTEXT
        parallel = true
        branch = true
        data_file = $TMPDIR/.coverage
        source =
            $src
            ${installedModule}
        omit =
            ${pkgs.lib.concatMapStringsSep "\n    " (pattern: "$src/${pattern}") layout.pythonTestPatterns}
        EOF
        export PYTHONPATH="${startup}:${pytestPlugin}:${testEnvironment.fixturePlugin}:${pythonModule.pkgs.coverage}/${pythonModule.sitePackages}:$PYTHONPATH"
        export HOME="$(mktemp -d)"
        cd "$out"
        ${pythonModule.interpreter} -m pytest \
          -p _afairesi_fixtures -p _afairesi_coverage_support -p no:cacheprovider \
          --import-mode=importlib --durations=10 --maxfail=1 ${
            pkgs.lib.concatMapStringsSep " " (file: ''"$src"/${pkgs.lib.escapeShellArg file}'') tests
          }
        export COVERAGE_RCFILE="$COVERAGE_PROCESS_START"
        unset COVERAGE_PROCESS_START
        ${pythonModule.interpreter} - <<'PY'
        import os

        import coverage

        from pathlib import Path

        def source_path(path):
            installed = Path("${installedModule}")
            if not Path(path).is_relative_to(installed):
                return path
            relative = Path(path).relative_to(installed)
            source = Path(os.environ["src"]) / ("${layout.entries.python}" if str(relative) == "__init__.py" else relative)
            return str(source) if source.is_file() else path

        combined = coverage.Coverage()
        combined.combine(strict=True)
        report = coverage.Coverage(data_file=".coverage")
        report.get_data().update(
            combined.get_data(),
            map_path=source_path,
        )
        report.save()
        report.html_report(directory="html", show_contexts=True)
        report.json_report(outfile="coverage.json", show_contexts=True)
        PY
      '';
  ruffTarget =
    pkgs: "--target-version=py${builtins.replaceStrings [ "." ] [ "" ] pkgs.python3.pythonVersion}";
in
{
  inherit lint;
  lib = {
    inherit mkFlake;
    mkPythonWheel = (import ./builders.nix).wheel;
  };
}
