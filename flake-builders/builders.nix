let
  layout = builtins.fromJSON (builtins.readFile ./layout.json);
  packageSource =
    pkgs: src: name: excluded:
    let
      ignored = pkgs.lib.genAttrs ([ "default.nix" ] ++ excluded) (_: true);
      root = toString src;
    in
    pkgs.lib.cleanSourceWith {
      inherit name src;
      filter = path: _: dirOf path != root || !(builtins.hasAttr (baseNameOf path) ignored);
    };
in
{
  bash =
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
          afairesiTestSrc = packageSource pkgs src "${baseNameOf src}-tests" [ ];
        };
        text = builtins.readFile (src + "/${layout.entries.bash}");
      }
    );
  html =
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
  latex =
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
  python =
    arguments@{
      executable,
      pkgs,
      src,
      ...
    }:
    let
      inherit (import ./layout.nix pkgs.lib) isPythonTestSource;
      assets = builtins.removeAttrs files (
        [
          ".git"
          ".gitignore"
          "default.nix"
          layout.entries.python
        ]
        ++ testSources
      );
      cliName = builtins.unsafeDiscardStringContext (baseNameOf src);
      files = builtins.readDir src;
      pname = builtins.replaceStrings [ "-" ] [ "_" ] cliName;
      python = pkgs.python3;
      testSources = builtins.attrNames (
        pkgs.lib.filterAttrs (name: type: type != "directory" && isPythonTestSource name) files
      );
    in
    assert
      !(builtins.pathExists (src + "/__init__.py"))
      || throw "The Python builder reserves __init__.py for main.py; move initialization into main.py";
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
      || throw "The Python builder requires a valid non-keyword Python module name: ${pname}";
    assert
      !(arguments ? runtimeHook) || executable || throw "runtimeHook requires an executable package";
    assert pkgs.lib.assertMsg (
      executable || !(arguments ? runtimeInputs)
    ) "runtimeInputs requires an executable Python package";
    python.pkgs.buildPythonPackage (
      {
        version = "0.0.0";
      }
      // builtins.removeAttrs arguments [
        "pkgs"
        "executable"
        "runtimeHook"
        "runtimeInputs"
      ]
      // pkgs.lib.optionalAttrs (arguments.runtimeInputs or [ ] != [ ]) {
        makeWrapperArgs = (arguments.makeWrapperArgs or [ ]) ++ [
          "--prefix"
          "PATH"
          ":"
          (pkgs.lib.makeBinPath arguments.runtimeInputs)
        ];
      }
      // {
        inherit pname;
        installPhase = ''
          runHook preInstall
          install -Dm644 ${layout.entries.python} "$out/${python.sitePackages}/$pname/__init__.py"
          ${pkgs.lib.optionalString executable ''
            mkdir -p "$out/bin"
            cat > "$out/bin/${cliName}" <<EOF
            #!${python.interpreter}
            if __name__ == "__main__":
                from $pname import main
                main()
            EOF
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
            afairesiPythonSources = builtins.attrNames (
              pkgs.lib.filterAttrs (
                file: type: type != "directory" && (pkgs.lib.hasSuffix ".py" file || pkgs.lib.hasSuffix ".pyi" file)
              ) files
            );
            afairesiTestSrc = packageSource pkgs src "${cliName}-tests" [ ];
          }
          // pkgs.lib.optionalAttrs (arguments ? runtimeHook) { inherit (arguments) runtimeHook; };
        pyproject = false;
        src = packageSource pkgs src cliName testSources;
      }
    );
  wheel =
    arguments@{
      hash,
      pkgs,
      pythonPackages ? pkgs.python3.pkgs,
      wheel ? { },
      ...
    }:
    let
      format = "wheel";
      wheelSource =
        finalAttrs:
        pkgs.fetchPypi (
          {
            dist = "py3";
            python = "py3";
          }
          // wheel
          // {
            inherit (finalAttrs) pname version;
            inherit format hash;
          }
        );
    in
    pythonPackages.buildPythonPackage (
      finalAttrs:
      builtins.removeAttrs arguments [
        "pkgs"
        "hash"
        "wheel"
        "pythonPackages"
      ]
      // {
        inherit format;
        src = wheelSource finalAttrs;
      }
    );
}
