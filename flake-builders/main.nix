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
  layoutCheck =
    { pkgs, src }:
    let
      python = pkgs.python3.withPackages (_: [
        afairesiInputs.self.packages.${pkgs.stdenv.hostPlatform.system}.flake_layout
      ]);
    in
    pkgs.runCommand "afairesi-layout-check" { inherit src; } ''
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
      self,
      withTy ? true,
    }:
    let
      inherit (pkgs.stdenv.hostPlatform) system;
      pythonPackageNames = (packageNamesByKind self system).python or [ ];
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
              "--per-file-ignores=test_main.py:INP001"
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
              includes = [ "${name}/*.py" ];
            };
          }
        );
      };
      readOnly = true;
    };
  mkBashPackage =
    arguments@{ pkgs, src, ... }:
    pkgs.writeShellApplication (
      builtins.removeAttrs arguments [
        "pkgs"
        "src"
      ]
      // {
        name = baseNameOf src;
        passthru = (arguments.passthru or { }) // {
          afairesiKind = "bash";
          runtimeInputs = arguments.runtimeInputs or [ ];
        };
        text = builtins.readFile (src + "/main.sh");
      }
    );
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
      artifactPackages = builtins.mapAttrs (_: entry: entry.files) (
        lib.filterAttrs (_: entry: entry ? files) declarations
      );
      buildPackage =
        system: pname:
        let
          isArtifact = builtins.hasAttr pname artifactPackages;
          kind = package.afairesiKind or "generic";
          package = lib.callPackageWith {
            inherit system pname pkgs;
            inputs = repositoryInputs;
          } (source + "/${pname}/default.nix") { };
          pkgs = packageSets.${system};
          result =
            if isArtifact then
              import ./artifact.nix {
                inherit package pkgs;
                inherit (artifacts) repository;
                files = artifactPackages.${pname};
                name = pname;
                recovery = declarations.${pname}.recovery or null;
              }
            else
              package;
          role = if isArtifact then "artifact" else roles.${pname};
          runnable = kind == "latex" || package ? meta.mainProgram;
        in
        assert lib.assertMsg (
          runnable == (role != "library")
          && (kind != "html" || role == "server")
          && (kind != "latex" || isArtifact)
        ) "Package ${pname} cannot have role ${role} with its ${kind} builder and executable setting";
        assert lib.assertMsg (
          !(package ? artifactCheck) || (isArtifact && !(package ? passthru.tests.artifact))
        ) "Only artifact generators without an existing artifact test can set passthru.artifactCheck";
        result.overrideAttrs (previous: {
          passthru =
            (previous.passthru or { })
            // {
              afairesiExternalEffects = externalEffects.${pname} or null;
              afairesiRecovery = declarations.${pname}.recovery or null;
              afairesiRole = role;
            }
            // lib.optionalAttrs (package ? artifactCheck) {
              tests = (previous.passthru.tests or { }) // {
                artifact = pkgs.runCommand "${pname}-artifact" { package = result; } ''
                  export HOME="$TMPDIR"
                  directory="$HOME"/${lib.escapeShellArg "${artifacts.repository}/${pname}/tmp"}
                  ${lib.getExe result}
                  ${package.artifactCheck}
                  touch "$out"
                '';
              };
            };
        });
      classified = builtins.attrNames artifactPackages ++ builtins.attrNames roles;
      config = nixpkgs.config or { };
      customNixpkgs = config != { } || overlays != [ ];
      declarations = builtins.mapAttrs (
        name: value:
        let
          entry = if builtins.isList value then { files = value; } else value;
        in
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
          && (!(entry ? files) || builtins.isList entry.files)
        ) "Declare either role or files, and optionally externalEffects, for ${name}";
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
            && !builtins.hasAttr name (artifacts.externalEffects or { })
          )
        ) "Recovery for ${name} requires fixed outputs, no external effects and generate or pull";
        entry
      ) (artifacts.packages or { });
      declaredEffects = builtins.mapAttrs (_: entry: entry.externalEffects) (
        lib.filterAttrs (_: entry: entry ? externalEffects) declarations
      );
      discover =
        marker:
        builtins.attrNames (
          lib.filterAttrs (
            name: type: type == "directory" && builtins.pathExists (source + "/${name}/${marker}")
          ) (builtins.readDir source)
        );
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
      externalEffects = declaredEffects // (artifacts.externalEffects or { });
      hostsFor =
        system:
        lib.filterAttrs (_: configuration: configuration.pkgs.stdenv.hostPlatform.system == system) (
          self.nixosConfigurations or { }
        );
      invalidEffects = lib.filterAttrs (
        name: effect:
        !(builtins.elem name packageNames)
        || !builtins.isString effect
        || builtins.match ".*[^[:space:]].*" effect == null
        || builtins.match "[^[:cntrl:]]*" effect == null
      ) externalEffects;
      invalidRoles = lib.filterAttrs (
        _: role:
        !(builtins.elem role [
          "server"
          "cli"
          "job"
          "library"
        ])
      ) roles;
      lib = repositoryInputs.nixpkgs.lib;
      mergeChecks =
        groups:
        builtins.foldl' (
          result: group:
          assert lib.assertMsg (
            builtins.intersectAttrs result group == { }
          ) "Afairesi generated check names collide";
          result // group
        ) { } groups;
      namesByKind = lib.genAttrs systems (packageNamesByKind self);
      overlays = nixpkgs.overlays or [ ];
      packageNames = discover "default.nix";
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
      repositoryInputs = {
        inherit (afairesiInputs) nixpkgs;
      }
      // inputs;
      roles =
        (artifacts.roles or { })
        // builtins.mapAttrs (_: entry: entry.role) (lib.filterAttrs (_: entry: entry ? role) declarations);
      source = self.outPath;
      supported =
        system: lib.filterAttrs (_: lib.meta.availableOn packageSets.${system}.stdenv.hostPlatform);
      testedNames =
        system: kind: filename:
        builtins.filter (name: builtins.pathExists (source + "/${name}/${filename}")) (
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
          packages = self.packages.${system};
          pkgs = packageSets.${system};
          testEnvironments = environments.${system};
        in
        mergeChecks (
          [
            (lib.genAttrs (testedNames system "bash" "test_main.bats") (
              name:
              let
                src = builtins.path {
                  inherit name;
                  path = source + "/${name}";
                };
              in
              pkgs.runCommand name testEnvironments.${name}.environment ''
                cp -R ${src} source
                chmod -R u+w source
                cd source
                bats test_main.bats
                touch "$out"
              ''
            ))
            (lib.genAttrs (testedNames system "generic" "test_main.nix") (
              pname:
              let
                suite = import (source + "/${pname}/test_main.nix");
                tests =
                  if lib.isFunction suite then
                    lib.callPackageWith {
                      inherit
                        lib
                        pkgs
                        system
                        pname
                        ;
                      inputs = repositoryInputs;
                      packageDrv = packages.${pname};
                    } suite { }
                  else
                    suite;
              in
              assert lib.assertMsg (
                builtins.isAttrs tests && !lib.isDerivation tests
              ) "${pname}/test_main.nix must return a set of named test cases";
              pkgs.runCommand pname
                { failures = builtins.toJSON (map (failure: failure.name) (lib.debug.runTests tests)); }
                ''
                  if [[ "$failures" != '[]' ]]; then
                    echo "Failed Nix tests: $failures" >&2
                    exit 1
                  fi
                  touch "$out"
                ''
            ))
            (lib.genAttrs (testedNames system "python" "test_main.py") (
              name:
              pythonCheck {
                inherit name pkgs;
                packageDrv = packages.${name};
                testEnvironment = testEnvironments.${name};
              }
            ))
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
          ++ lib.mapAttrsToList (
            name: package:
            {
              "pkgs-${name}" = package;
            }
            // lib.mapAttrs' (testName: test: lib.nameValuePair "pkgs-${name}-${testName}" test) (
              supported system (package.passthru.tests or { })
            )
          ) (builtins.intersectAttrs (lib.genAttrs packageNames (_: null)) packages)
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
      nixosConfigurations = lib.genAttrs (discover "configuration.nix") (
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
          packages = supported system (lib.genAttrs packageNames (buildPackage system));
        in
        assert lib.assertMsg (
          builtins.removeAttrs artifacts [
            "repository"
            "packages"
            "roles"
            "externalEffects"
          ] == { }
        ) "Use only repository, packages, roles and externalEffects in artifacts";
        assert lib.assertMsg (
          builtins.intersectAttrs declarations (artifacts.roles or { }) == { }
          && builtins.intersectAttrs declaredEffects (artifacts.externalEffects or { }) == { }
        ) "Package roles and external effects must be declared only once";
        assert lib.assertMsg (invalidRoles == { })
          "Use server, cli, job or library for role. Declare files for generators. Invalid roles for ${builtins.toJSON (builtins.attrNames invalidRoles)}";
        assert lib.assertMsg (invalidEffects == { })
          "artifacts.externalEffects requires a nonempty description for a known package. Invalid entries: ${builtins.toJSON (builtins.attrNames invalidEffects)}";
        assert lib.assertMsg (lib.sort builtins.lessThan classified == packageNames) (
          "Classify each package once in artifacts.packages or artifacts.roles. "
          + "Missing: ${builtins.toJSON (lib.subtractLists classified packageNames)}; "
          + "unknown: ${builtins.toJSON (lib.subtractLists packageNames classified)}; "
          + "duplicates: ${
            builtins.toJSON (lib.filter (n: lib.count (v: v == n) classified > 1) (lib.unique classified))
          }."
        );
        assert lib.assertMsg (
          builtins.length (lib.unique moduleNames) == builtins.length moduleNames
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
  mkHtmlPackage =
    arguments@{ pkgs, src, ... }:
    let
      pname = baseNameOf src;
      site =
        pkgs.runCommand "${pname}-site"
          {
            postInstall = arguments.postInstall or "";
          }
          ''
            mkdir -p "$out"
            for asset in ${pkgs.lib.escapeShellArgs (builtins.attrNames (builtins.readDir src))}; do
              case "$asset" in
                default.nix|test_main.*|.gitignore|.git) continue ;;
              esac
              cp -R "${src}/$asset" "$out/$asset"
            done
            chmod -R u+w "$out"
            runHook postInstall
          '';
    in
    pkgs.writeShellApplication (
      {
        runtimeInputs = [
          pkgs.http-server
        ]
        ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.xdg-utils ];
      }
      // builtins.removeAttrs arguments [
        "pkgs"
        "src"
        "postInstall"
      ]
      // {
        name = pname;
        passthru = (arguments.passthru or { }) // {
          afairesiKind = "html";
        };
        text = ''
          open_args=()
          if [[ -n "''${DISPLAY:-}" || -n "''${WAYLAND_DISPLAY:-}" ]]; then
            open_args=(-o /)
          fi
          server_args=()
          for argument in "$@"; do
            case "$argument" in
              --no-open)
                open_args=()
                continue
                ;;
              -o)
                open_args=()
                ;;
              -h|--help)
                printf '%s\n' 'Desktop runs open the browser; --no-open disables this.'
                ;;
            esac
            server_args+=("$argument")
          done
          exec http-server ${site} "''${open_args[@]}" "''${server_args[@]}"
        '';
      }
    );
  mkLatexPackage =
    arguments@{ pkgs, src, ... }:
    pkgs.stdenv.mkDerivation (
      {
        nativeBuildInputs = [ pkgs.texliveFull ];
        version = "0.0.0";
      }
      // builtins.removeAttrs arguments [ "pkgs" ]
      // {
        buildPhase = ''
          runHook preBuild
          latexmk -pdf ms.tex
          runHook postBuild
        '';
        installPhase = ''
          runHook preInstall
          install -Dm644 ms.pdf "$out/ms.pdf"
          runHook postInstall
        '';
        passthru = (arguments.passthru or { }) // {
          afairesiKind = "latex";
        };
        pname = baseNameOf src;
        strictDeps = true;
      }
    );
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
  mkPythonPackage =
    arguments@{
      executable,
      pkgs,
      src,
      ...
    }:
    let
      assets = builtins.removeAttrs (builtins.readDir src) [
        ".git"
        ".gitignore"
        "default.nix"
        "main.py"
        "test_main.py"
      ];
      cliName = builtins.unsafeDiscardStringContext (baseNameOf src);
      pname = builtins.replaceStrings [ "-" ] [ "_" ] cliName;
      python = pkgs.python3;
    in
    assert
      !(builtins.pathExists (src + "/__init__.py"))
      || throw "mkPythonPackage reserves __init__.py for main.py; move initialization into main.py";
    assert
      (
        builtins.match "[a-zA-Z_][a-zA-Z0-9_]*" pname != null
        && !(builtins.elem pname [
          "False"
          "None"
          "True"
          "and"
          "as"
          "assert"
          "async"
          "await"
          "break"
          "class"
          "continue"
          "def"
          "del"
          "elif"
          "else"
          "except"
          "finally"
          "for"
          "from"
          "global"
          "if"
          "import"
          "in"
          "is"
          "lambda"
          "nonlocal"
          "not"
          "or"
          "pass"
          "raise"
          "return"
          "try"
          "while"
          "with"
          "yield"
        ])
      )
      || throw "mkPythonPackage requires a valid non-keyword Python module name: ${pname}";
    assert
      !(arguments ? runtimeHook) || executable || throw "runtimeHook requires an executable package";
    python.pkgs.buildPythonPackage (
      {
        version = "0.0.0";
      }
      // builtins.removeAttrs arguments [
        "pkgs"
        "executable"
        "runtimeHook"
      ]
      // {
        inherit pname;
        installPhase = ''
          runHook preInstall
          install -Dm644 main.py "$out/${python.sitePackages}/$pname/__init__.py"
          ${pkgs.lib.optionalString executable ''
            mkdir -p "$out/bin"
            printf '%s\n' '#!${python.interpreter}' "from $pname import main" 'main()' > "$out/bin/${cliName}"
            chmod 755 "$out/bin/${cliName}"
          ''}
          for asset in ${pkgs.lib.escapeShellArgs (builtins.attrNames assets)}; do
            cp -R "$asset" "$out/${python.sitePackages}/$pname/"
          done
          ${python.interpreter} -m compileall -q --invalidation-mode unchecked-hash \
            "$out/${python.sitePackages}/$pname/__init__.py"
          runHook postInstall
        '';
        meta =
          builtins.removeAttrs (arguments.meta or { }) [ "mainProgram" ]
          // pkgs.lib.optionalAttrs executable { mainProgram = cliName; };
        passthru =
          (arguments.passthru or { })
          // {
            afairesiKind = "python";
            afairesiTestSrc = src;
          }
          // pkgs.lib.optionalAttrs (arguments ? runtimeHook) { inherit (arguments) runtimeHook; };
        pyproject = false;
        src = pkgs.lib.cleanSourceWith {
          inherit src;
          filter = path: _: path != toString (src + "/test_main.py");
          name = cliName;
        };
      }
    );
  mkTestEnvironment =
    { packageDrv, pkgs }:
    let
      dependencies = pkgs.lib.concatMap (name: packageDrv.${name} or [ ]) [
        "buildInputs"
        "nativeBuildInputs"
        "propagatedBuildInputs"
        "propagatedNativeBuildInputs"
      ];
      python = packageDrv.pythonModule.withPackages (
        ps:
        dependencies
        ++ [
          packageDrv
          ps.hypothesis
          ps.pytest
        ]
      );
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
        inherit dependencies python;
        shell = pkgs.mkShell {
          inputsFrom = [ packageDrv ];
          packages = [ python ];
        };
        src = packageDrv.afairesiTestSrc or packageDrv.src;
        tyCommand = mkTyCommand { inherit pkgs python; };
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
              src = self.outPath;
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
    { pkgs, python }:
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
      sources=(main.py)
      if [[ -f test_main.py ]]; then sources+=(test_main.py); fi
      ${pkgs.lib.getExe pkgs.ty} check \
        --config-file=${tyConfig} --project . --python ${python}/bin/python \
        "''${sources[@]}"
    '';
  packageNamesByKind =
    self: system:
    let
      packages = self.packages.${system};
    in
    builtins.groupBy (name: packages.${name}.afairesiKind or "generic") (
      builtins.filter (name: builtins.pathExists (self.outPath + "/${name}/default.nix")) (
        builtins.attrNames packages
      )
    );
  pythonCheck =
    {
      name,
      packageDrv,
      pkgs,
      testEnvironment,
    }:
    let
      inherit (packageDrv) pythonModule;
      installedModule = "${packageDrv}/${pythonModule.sitePackages}/${packageDrv.pname}";
      pytestPlugin = pkgs.writeTextDir "_afairesi_coverage_support.py" ''
        import os
        from collections.abc import Generator

        import coverage
        import pytest
        from hypothesis import settings


        @pytest.hookimpl(tryfirst=True)
        def pytest_load_initial_conftests() -> None:
            """Set reproducible Hypothesis defaults before loading package tests."""
            settings.register_profile("afairesi", max_examples=100, derandomize=True)
            settings.load_profile("afairesi")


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
          inherit (testEnvironment) src;
          nativeBuildInputs = testEnvironment.dependencies ++ [ testEnvironment.python ];
        }
        // pkgs.lib.optionalAttrs (packageDrv.meta ? mainProgram) {
          PACKAGE_E2E_EXECUTABLE = pkgs.lib.getExe packageDrv;
        }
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
            */test_main.py
        EOF
        export PYTHONPATH="${startup}:${pytestPlugin}:${pythonModule.pkgs.coverage}/${pythonModule.sitePackages}:$PYTHONPATH"
        export HOME="$(mktemp -d)"
        cd "$out"
        ${pythonModule.interpreter} -c '
        import sys
        from importlib.metadata import entry_points

        import pytest

        args = sys.argv[1:]
        plugins = [ep.name for ep in entry_points(group="pytest11")]
        if pytest.version_tuple >= (8, 4) and plugins == ["hypothesispytest"]:
            args.extend(["--disable-plugin-autoload", "-p", "hypothesispytest"])
        raise SystemExit(pytest.main(args))
        ' -p _afairesi_coverage_support -p no:cacheprovider \
          --import-mode=importlib --durations=10 --maxfail=1 "$src/test_main.py"
        export COVERAGE_RCFILE="$COVERAGE_PROCESS_START"
        unset COVERAGE_PROCESS_START
        ${pythonModule.interpreter} - <<'PY'
        import os

        import coverage

        combined = coverage.Coverage()
        combined.combine(strict=True)
        report = coverage.Coverage(data_file=".coverage")
        report.get_data().update(
            combined.get_data(),
            map_path=lambda path: (
                os.environ["src"] + "/main.py"
                if path == "${installedModule}/__init__.py"
                else path
            ),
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
    inherit
      mkBashPackage
      mkFlake
      mkHtmlPackage
      mkLatexPackage
      mkPythonPackage
      ;
  };
}
