{
  name,
  package,
  pkgs,
}:
let
  inherit (pkgs) lib;
  args = package.smokeArgs or null;
  pythonLibrary = safe && (package.afairesiKind or "") == "python" && !(package ? meta.mainProgram);
  safe = (package.afairesiExternalEffects or null) == null && (package.runtimeHook or "") == "";
in
{
  artifact =
    {
      artifactPath,
      check,
      files,
      recovery,
    }:
    pkgs.runCommand "${name}-artifact" { inherit package; } ''
      export HOME="$(mktemp -d)"
      directory="$HOME"/${lib.escapeShellArg artifactPath}
      ${lib.getExe package}
      ${lib.optionalString (builtins.isString check) check}
      ${lib.optionalString (recovery != null) ''
        ${lib.getExe package} --clean
        for file in ${lib.escapeShellArgs files}; do
          test ! -e "$directory/$file"
        done
      ''}
      touch "$out"
    '';
  nix =
    suite:
    let
      cases = builtins.removeAttrs suite [ "tests" ];
      failed =
        key:
        let
          test = cases.${key} or { };
        in
        assert lib.assertMsg (
          (selected != [ ] || lib.hasPrefix "test" key)
          && builtins.isAttrs test
          && test ? expr
          && test ? expected
        ) "${name}: expected a named Nix test with expr and expected, got ${key}";
        test.expr != test.expected;
      names = if selected == [ ] then builtins.attrNames cases else selected;
      selected = suite.tests or [ ];
    in
    assert lib.assertMsg (
      builtins.isAttrs suite
      && !lib.isDerivation suite
      && builtins.isList selected
      && lib.all builtins.isString selected
      && names != [ ]
    ) "${name}: expected a nonempty set of Nix tests";
    pkgs.runCommand name { failures = builtins.toJSON (builtins.filter failed names); } ''
      if [[ "$failures" != '[]' ]]; then
        echo "Failed Nix tests: $failures" >&2
        exit 1
      fi
      touch "$out"
    '';
  smoke =
    assert lib.assertMsg (
      args == null
      || (safe && package ? meta.mainProgram && builtins.isList args && lib.all builtins.isString args)
    ) "${name}: smokeArgs needs a runnable program without external effects or runtime hooks";
    lib.optionalAttrs (pythonLibrary || package ? meta.mainProgram) {
      "smoke-${name}" = pkgs.runCommand "${name}-smoke" { } (
        ''
          export HOME="$(mktemp -d)"
        ''
        + (
          if pythonLibrary then
            let
              python = package.pythonModule.withPackages (_: [ package ]);
            in
            ''
              ${python}/bin/python -I - <<'PY'
              from importlib import import_module
              from pathlib import Path

              module = import_module("${package.pname}")
              assert Path(module.__file__).resolve().is_relative_to("${package}")
              PY
            ''
          else
            ''
              program=${lib.escapeShellArg (lib.getExe package)}
              test -f "$program" && test -x "$program" || { echo "Missing executable: $program" >&2; exit 1; }
              ${lib.optionalString (args != null) ''
                ${pkgs.coreutils}/bin/timeout 30 "$program" ${lib.escapeShellArgs args}
              ''}
            ''
        )
        + ''
          touch "$out"
        ''
      );
    };
}
