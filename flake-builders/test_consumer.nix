{
  inputs,
  pkgs,
  system,
  testFixtures,
}:
let
  inherit (consumer.packages.${system}) example;
  inherit (testFixtures)
    consumer
    htmlPackage
    pythonLibrary
    overridden
    sampleFlake
    ;
  artifactConsumer = sampleFlake {
    artifacts = {
      inherit repository;
      packages = {
        bash-example = {
          files = [
            "result.txt"
            "directory.txt"
          ];
          recovery = "generate";
        };
        example.files = [ ];
      };
    };
    files = [
      ./fixtures/bash-example
      ./fixtures/example
    ];
  };
  bashArtifact = artifactConsumer.packages.${system}.bash-example;
  compactChecks = testFixtures.compact.checks.${system};
  customCheckArtifact = import ./artifact.nix {
    inherit pkgs repository;
    files = [ "result.txt" ];
    name = "bash-example";
    package = consumer.packages.${system}.bash-example.overrideAttrs {
      checkPhase = ''touch "$out/custom-checked"'';
    };
  };
  download = import ./artifact.nix {
    inherit pkgs repository;
    files = [ "result.txt" ];
    name = "bash-example";
    package = consumer.packages.${system}.bash-example;
    recovery = "pull";
  };
  emptyBats = pkgs.testers.testBuildFailure' {
    drv = consumer.checks.${system}.bash-example.overrideAttrs {
      src = pkgs.writeTextDir "test_main.bats" "# no tests";
    };
    expectedBuilderLogEntries = [ "No Bats tests found in bash-example/test_main.bats" ];
    name = "empty-bats-suite";
  };
  failedCheck = pkgs.testers.testBuildFailure' {
    drv = overriddenCheck.overrideAttrs (previous: {
      nativeBuildInputs = previous.nativeBuildInputs ++ [ pkgs.python3Packages.pytest-asyncio ];
      src = pkgs.writeTextDir "test_main.py" ''
        import subprocess
        import colorama
        from hypothesis import given, settings, strategies as st

        @given(st.just(0))
        def test_generated_value_should_be_nonzero(pytestconfig, value):
            assert colorama.Fore.RED
            assert subprocess.check_output(["hello", "--greeting=ready"]) == b"ready\n"
            assert pytestconfig.pluginmanager.hasplugin("asyncio")
            assert pytestconfig.pluginmanager.hasplugin("hypothesispytest")
            assert settings.default.max_examples == 100
            assert settings.default.derandomize
            assert value != 0, "generated assertion failed"
      '';
    });
    expectedBuilderLogEntries = [
      "FAILED"
      "test_generated_value_should_be_nonzero"
      "AssertionError: generated assertion failed"
    ];
    name = "hypothesis-failure";
  };
  failedNixCheck = pkgs.testers.testBuildFailure' {
    drv = overridden.checks.${system}.nix-library;
    expectedBuilderLogEntries = [ "testPackageShouldKeepItsDeclaredName" ];
    name = "named-nix-test-failure";
  };
  failedTreeCheck =
    name: expectedBuilderLogEntries:
    pkgs.testers.testBuildFailure' {
      inherit expectedBuilderLogEntries;
      drv = inputs.self.checks.${system}.${name}.overrideAttrs {
        src = pkgs.runCommand "invalid-source-tree" { } ''
          mkdir -p "$out/nested"
          printf '{ }\n' > "$out/flake.nix"
          touch "$out/flake.lock"
          cp ${./fixtures/example/default.nix} "$out/nested/default.nix"
          printf 'async def main() -> None:\n    pass\n' > "$out/nested/main.py"
          printf '*.py\n' > "$out/.gitignore"
          printf 'import os\n\nvalue=  1\n' > "$out/nested/extra.py"
        '';
      };
      name = "tree-${name}-failure";
    };
  failedTyCheck = pkgs.testers.testBuildFailure' {
    drv = consumer.checks.${system}.ty-example.overrideAttrs {
      src = pkgs.linkFarm "invalid-python-test" {
        "main.py" = ./fixtures/example/main.py;
        "support.py" = pkgs.writeText "support.py" "helper: str = 42";
        "test_main.py" = pkgs.writeText "test_main.py" ''value: int = "wrong"'';
      };
    };
    expectedBuilderLogEntries = [
      "test_main.py"
      "support.py"
      "[invalid-assignment]"
    ];
    name = "python-test-type-error";
  };
  latexArtifact = import ./artifact.nix {
    inherit pkgs repository;
    files = [ "ms.pdf" ];
    name = "paper";
    package = (import ./builders.nix).latex {
      inherit pkgs;
      nativeBuildInputs = [ (pkgs.texliveBasic.withPackages (ps: [ ps.latexmk ])) ];
      postInstall = ''touch "$out/installed"'';
      src = ./fixtures/example;
    };
    recovery = "generate";
  };
  layout = consumer.checks.${system}.layout.overrideAttrs {
    src = pkgs.runCommand "consumer-source" { } ''
      cp -R ${consumer.outPath} "$out"
      chmod u+w "$out" "$out/orphan"
      rm "$out/orphan/test_main.nix"
      printf '{ outputs = inputs: inputs.lib.mkFlake { artifacts.packages = { example.role = "cli"; bash-example.role = "job"; }; }; }\n' > "$out/flake.nix"
      touch "$out/flake.lock"
    '';
  };
  lintTool = (import ./main.nix inputs).lint {
    inherit pkgs;
    self = consumer;
  };
  overriddenCheck = overridden.checks.${system}.example;
  repository = "example.invalid/team/project";
  summary = testFixtures.compact.packages.${system}.summary;
in
pkgs.runCommand "afairesi-consumer-contract"
  {
    nativeBuildInputs = [
      emptyBats
      failedCheck
      failedNixCheck
      (failedTreeCheck "formatter" [
        "nested/extra.py"
        "+value = 1"
      ])
      (failedTreeCheck "layout" [ "nested/main.py: main must be synchronous" ])
      (failedTreeCheck "lint" [
        "nested/extra.py"
        "F401"
      ])
      failedTyCheck
      (overridden.devShells.${system}.example-test.overrideAttrs {
        buildPhase = ''
          test "$(hello --greeting=ready)" = ready
          python -c 'import colorama, example, hypothesis, pytest'
          touch "$out"
        '';
      })
      layout
      (compactChecks.layout.overrideAttrs {
        src = pkgs.runCommand "sample-flake" { } ''
          cp -R ${./samples} "$out"
          chmod u+w "$out"
          touch "$out/flake.lock"
        '';
      })
      artifactConsumer.checks.${system}.pkgs-bash-example-artifact
      consumer.checks.${system}.smoke-example
      consumer.checks.${system}.bash-example
      consumer.checks.${system}.pkgs-python_native-contract
      consumer.checks.${system}.nix-library
      consumer.checks.${system}.nix-tests
      consumer.checks.${system}.ty-example
      consumer.formatter.${system}
      pkgs.git
    ];
    sampleChecks = builtins.attrValues (builtins.removeAttrs compactChecks [ "layout" ]);
  }
  ''
    (
      export HOME="$PWD/home"
      checkout="$PWD/artifact checkout"
      mkdir -p "$checkout/subdirectory"
      cd "$checkout/subdirectory"
      git init -q "$checkout"
      git -C "$checkout" remote add origin "https://${repository}.git"
      test -f ${customCheckArtifact}/custom-checked
      ${pkgs.lib.getExe customCheckArtifact}
      result="$checkout/bash-example/tmp/result.txt"
      directory="$checkout/bash-example/tmp/directory.txt"
      test "$(cat "$result")" = 'two words'
      rm "$directory"
      test -f ${bashArtifact}/checked
      if SKIP_RESULT=1 ${pkgs.lib.getExe bashArtifact} 2>missing.log; then exit 1; fi
      grep -F "$directory" missing.log
      : > "$result"
      if SKIP_RESULT=1 ${pkgs.lib.getExe bashArtifact} 2>empty.log; then exit 1; fi
      grep -F "$result" empty.log
      test "$(${pkgs.lib.getExe bashArtifact} 'first arg' --flag)" = "$(printf '%s\n' 'two words' 'first arg' --flag)"
      ${pkgs.lib.getExe bashArtifact}
      test "$(cat "$result")" = 'two words'
      test "$(cat "$directory")" = "$PWD"

      extra="$checkout/bash-example/tmp/keep"
      printf keep > "$extra"
      printf edited > "$directory"
      if ${pkgs.lib.getExe bashArtifact} --clean; then exit 1; fi
      test "$(cat "$directory")" = edited
      test "$(cat "$result")" = 'two words'
      if SKIP_RESULT=1 ${pkgs.lib.getExe bashArtifact} --clean; then exit 1; fi
      if ${pkgs.lib.getExe customCheckArtifact} --clean; then exit 1; fi
      test -f "$result"
      ${pkgs.lib.getExe bashArtifact}
      if TOUCH_ORIGINAL=1 ${pkgs.lib.getExe bashArtifact} --clean; then exit 1; fi
      test -s "$result"
      test -s "$directory"
      ${pkgs.lib.getExe bashArtifact} --clean
      test ! -e "$result"
      test ! -e "$directory"
      test "$(cat "$extra")" = keep
      rm "$extra"
      ${pkgs.lib.getExe download} pull
      test "$(cat "$result")" = downloaded
      ${pkgs.lib.getExe download} --clean
      test ! -e "$result"
      ${pkgs.lib.getExe bashArtifact} --clean
      ${pkgs.lib.getExe bashArtifact}

      outside="$PWD/outside"
      mkdir "$outside"
      printf untouched > "$outside/result.txt"
      refuse_unsafe() {
        if ${pkgs.lib.getExe bashArtifact} 2>unsafe.log; then exit 1; fi
        grep -F 'Refusing' unsafe.log
        test "$(cat "$outside/result.txt")" = untouched
        test ! -e "$outside/directory.txt"
      }
      rm "$result"
      ln -s "$outside/result.txt" "$result"
      if ${pkgs.lib.getExe bashArtifact} --clean; then exit 1; fi
      refuse_unsafe
      rm "$result"
      ln "$outside/result.txt" "$result"
      refuse_unsafe
      rm "$result"
      LINK_RESULT="$outside/result.txt" refuse_unsafe
      rm "$result" "$directory"
      rmdir "$checkout/bash-example/tmp"
      ln -s "$outside" "$checkout/bash-example/tmp"
      refuse_unsafe
      rm "$checkout/bash-example/tmp"
      rmdir "$checkout/bash-example"
      ln -s "$outside" "$checkout/bash-example"
      refuse_unsafe
      test ! -e "$outside/tmp"

      git remote set-url origin git@example.invalid:team/project.git
      ${artifactConsumer.apps.${system}.example.program} 'two words' --flag > app-output
      printf '%s\n' loaded "['two words', '--flag']" | cmp - app-output
      test -d "$checkout/example/tmp"

      git remote set-url origin https://example.invalid/another/project
      mkdir -p "$HOME"
      ln -s "$outside" "$HOME/example.invalid"
      refuse_unsafe
      test ! -e "$outside/team"
      rm "$HOME/example.invalid"
      destination="$HOME/${repository}/paper/tmp/ms.pdf"
      mkdir -p "$(dirname "$destination")"
      printf stale > "$destination"
      if ${pkgs.lib.getExe latexArtifact} unexpected; then exit 1; fi
      test "$(cat "$destination")" = stale
      test "$(${pkgs.lib.getExe latexArtifact})" = "$destination"
      head -c 5 "$destination" | grep -F '%PDF-'
      cmp ${latexArtifact}/ms.pdf "$destination"
      ${pkgs.lib.getExe latexArtifact} --clean
      test ! -e "$destination"
      test ! -e "$checkout/paper"
    )
    test ! -e ${consumer.checks.${system}.bash-example.src}/default.nix
    test ! -e ${example.src}/default.nix
    test ! -e ${overriddenCheck.src}/default.nix
    test ! -e ${example.src}/test_main.py
    test -f ${overriddenCheck.src}/test_main.py
    test -s ${overriddenCheck}/html/index.html
    for file in command_test.py test_directory.py conftest.py; do
      test -f "${compactChecks.summary.src}/$file"
      test -f "${compactChecks.layout.src}/summary/$file"
      test ! -e "${summary.src}/$file"
      test ! -e "${summary}/${pkgs.python3.sitePackages}/summary/$file"
    done
    ${pkgs.python3}/bin/python - <<'PY'
    import json
    import runpy
    import sys
    from pathlib import Path

    # A spawned Python worker loads the entry point without invoking the CLI.
    launcher, = (path for path in Path("${example}/bin").iterdir()
                 if path.read_bytes().startswith(b"#!${pkgs.python3.interpreter}"))
    runpy.run_path(str(launcher), run_name="__mp_main__")
    assert "example" not in sys.modules

    sample = json.loads(Path("${compactChecks.summary}/coverage.json").read_text())["files"]
    assert set(sample) == {"${compactChecks.summary.src}/main.py"}, sample.keys()
    contexts = next(iter(sample.values()))["contexts"]
    suites = {context.rsplit("/", 1)[-1].split("::")[0]
              for line in contexts.values() for context in line if "::" in context}
    assert suites == {"test_directory.py", "command_test.py"}, suites

    source = Path("${overriddenCheck.src}/main.py")
    files = json.loads(Path("${overriddenCheck}/coverage.json").read_text())["files"]
    assert set(files) == {str(source), str(source.with_name("support.py"))}, files.keys()
    measured = files[str(source)]
    lines = [line.strip() for line in source.read_text().splitlines()]
    assert measured["missing_lines"] == [lines.index("main()") + 1]
    assert measured["functions"]["main"]["summary"]["covered_branches"] == 2

    def contexts_at(statement):
        line = str(lines.index(statement) + 1)
        return {context.rsplit("/", 1)[-1] for context in measured["contexts"][line]}

    test_id = "test_main.py::test_executable_should_report_the_inherited_runtime_hook_setting"
    unset = f"{test_id}[unset]"
    assert contexts_at('hook = "unloaded"') == {unset}
    assert contexts_at("if hook is None:") == {unset, f"{test_id}[set]"}
    PY
    test -f ${latexArtifact}/installed
    ${overridden.apps.${system}.nix-library.program} > published
    printf '%s\n' nix-library ${pkgs.writeText "different-name" ""} | cmp - published
    test ! -e ${pythonLibrary}/bin
    test "$(cat ${pythonLibrary}/install-hooks)" = prepost
    PYTHONPATH=${pythonLibrary}/${pkgs.python3.sitePackages} ${pkgs.python3}/bin/python -c 'from example import main; assert callable(main)'
    ${pkgs.python3}/bin/python - <<'PY'
    import os
    import subprocess
    from pathlib import Path

    def launch(display="", wayland="", args=()):
        argv = subprocess.check_output(
            ["${pkgs.lib.getExe htmlPackage}", *args],
            env={**os.environ, "DISPLAY": display, "WAYLAND_DISPLAY": wayland},
        ).decode().split("\0")
        assert argv.pop() == ""
        return Path(argv[0]), argv[1:]

    site, options = launch()
    assert options == []
    assert (site / "index.html").read_text() == '<a href="src/main.rs">Source</a>\n'
    assert (site / "src/main.rs").read_bytes() == Path("${./fixtures/rust-native/src/main.rs}").read_bytes()
    assert launch(display=":0")[1] == launch(wayland="wayland-0")[1] == ["-o", "/"]
    assert launch(display=":0", args=["--no-open", "-p", "8761", "two words"])[1] == ["-p", "8761", "two words"]
    assert launch(display=":0", args=["-o", "/source"])[1] == ["-o", "/source"]
    PY
    cmp ${./fixtures/example/ms.tex} ${example}/${example.pythonModule.sitePackages}/example/ms.tex
    test "$(cat ${consumer.packages.${system}.nix-library})" = 42
    test "$(cat ${consumer.packages.${system}.nix-tests})" = 'tested without main.nix'
    test "$(${pkgs.lib.getExe consumer.packages.${system}.rust-native})" = 42
    unset AFAIRESI_CONSUMER_HOOK
    expected=$(printf '%s\n' unloaded "['two words', '--flag']")
    actual=$(${pkgs.lib.getExe example} 'two words' --flag)
    test "$actual" = "$expected"
    status=0
    AFAIRESI_CONSUMER_FAIL=1 ${consumer.apps.${system}.example.program} > failed-output || status=$?
    test "$status" = 23
    test ! -s failed-output
    cp -R ${layout.src} formatted
    chmod -R u+w formatted
    cd formatted
    (cd example && ${lintTool}/bin/treefmt --no-cache --on-unmatched=fatal --formatters ty-example main.py)
    printf '\nvalue: int = "wrong"  # ty: ignore[invalid-assignment]\n' >> example/main.py
    treefmt --no-cache --formatters uncomment example/main.py
    grep -F '# ty: ignore[invalid-assignment]' example/main.py
    ${lintTool}/bin/treefmt --no-cache --formatters ty-example example/main.py
    printf '\ndef unparameterized() -> list:\n    return []\n' >> example/main.py
    if ${lintTool}/bin/treefmt --no-cache --formatters ty-example example/main.py > strict.log 2>&1; then exit 1; fi
    grep -F '[missing-type-argument]' strict.log
    cp ${example.src}/main.py example/main.py
    printf '\nimport missing_consumer_dependency\n' >> example/main.py
    if ${lintTool}/bin/treefmt --no-cache --formatters ty-example example/main.py > ty.log 2>&1; then exit 1; fi
    grep -F 'missing_consumer_dependency' ty.log | grep -F '[import-not-found]'
    cp ${example.src}/main.py example/main.py
    for name in orphan unavailable python_native; do
      if ${lintTool}/bin/treefmt --formatters "ty-$name" flake.nix > selection.log 2>&1; then exit 1; fi
      grep -F "formatter ty-$name not found in config" selection.log
    done
    mkdir -p supporting fixtures
    echo 'class Hello{int value=1;}' > supporting/Hello.java
    treefmt --no-cache --on-unmatched=fatal supporting/Hello.java
    grep -Fx '    int value = 1;' supporting/Hello.java
    treefmt --no-cache --fail-on-change supporting/Hello.java
    printf '%s\n' 'locals { value="hello" }' > supporting/main.tf
    if treefmt --no-cache --fail-on-change supporting/main.tf; then exit 1; fi
    grep -Fx 'locals { value = "hello" }' supporting/main.tf
    cat > pyproject.toml <<'TOML'
    [tool.ruff.lint]
    ignore = ["ALL"]
    TOML
    printf '%s\n' '{"rules":{"no-empty-function":"off"}}' > .oxlintrc.json
    printf '%s\n' 'supporting/' > .eslintignore
    printf '%s\n' '# Keep this explanation' 'import os' 'value=  1' > fixtures/extra.py
    cp fixtures/extra.py expected-extra.py
    if ${lintTool}/bin/treefmt --no-cache fixtures/extra.py > lint-failure.log 2>&1; then
      exit 1
    fi
    grep -F F401 lint-failure.log
    printf '%s\n' 'export const empty = () => {};' > supporting/empty.js
    if ${lintTool}/bin/treefmt --no-cache supporting/empty.js > js-lint.log 2>&1; then
      exit 1
    fi
    grep -F no-empty-function js-lint.log
    cmp expected-extra.py fixtures/extra.py
    cp fixtures/extra.py fixtures/source.py.txt
    cat > supporting/ordered.nix <<'NIX'
    # ordinary explanation
    {
      z = 2;
      a = 1;
    }
    NIX
    printf '%s\n' '{label="second";}' > fixtures/ordered.nix
    printf '%s\n' '*' '!*/' > .gitignore
    printf '%s\n' '{' '"value": "first\nsecond",' '"items": [1, 2]' '}' > supporting/data.json
    cp supporting/data.json flake.lock
    cp flake.lock expected-lock
    git init --quiet
    git add --force .gitignore flake.lock flake.nix
    treefmt --no-cache supporting/{ordered.nix,data.json} fixtures/{ordered.nix,extra.py,source.py.txt} flake.lock
    grep -Fx '{ label = "second"; }' fixtures/ordered.nix
    if grep -F '# Keep this explanation' fixtures/extra.py; then exit 1; fi
    grep -Fx 'import os' fixtures/extra.py
    grep -Fx 'value = 1' fixtures/extra.py
    cmp expected-extra.py fixtures/source.py.txt
    touch -d @1 supporting/data.json supporting/ordered.nix
    treefmt --no-cache --fail-on-change supporting/{ordered.nix,data.json,main.tf} flake.lock
    mkdir -p site/assets site/helpers paper
    printf '%s\n' '// ordinary explanation' 'export const value = () => { return "hello"; };' \
      'export const lines = `first' "" 'second`;' > site/script.js
    cp site/script.js site/assets/app.js
    printf '%s\n' '/* ordinary explanation */' 'body{color:red}' > site/style.css
    cp site/style.css site/assets/theme.css
    printf '%s\n' '<!doctype html><html><body><pre>first' "" 'second</pre></body></html>' > site/index.html
    printf '%s\n' '# ordinary explanation' 'import os' 'def message(): return value' 'value=  "hello"' > site/helpers/extra.py
    printf '%s\n' '\documentclass{article}' '% ordinary explanation' '\begin{document}' 'Hello.' '\end{document}' > paper/ms.tex
    sources=(flake.nix site/{script.js,style.css,index.html,assets/app.js,assets/theme.css,helpers/extra.py} paper/ms.tex)
    git add --force -- "''${sources[@]}"
    cp expected-extra.py site/local.py
    index=$(git write-tree)
    treefmt --no-cache
    treefmt --no-cache --fail-on-change
    test "$(git write-tree)" = "$index"
    cmp expected-extra.py site/local.py
    cmp site/script.js site/assets/app.js
    cmp site/style.css site/assets/theme.css
    if grep -F 'ordinary explanation' "''${sources[@]}"; then exit 1; fi
    grep -Fx 'import os' site/helpers/extra.py
    git diff --binary -- "''${sources[@]}" > expected-format.diff

    printf '%s\n' '[tool.ruff.format]' 'quote-style = "single"' >> pyproject.toml
    printf '%s\n' '{"singleQuote":true,"semi":false}' > .oxfmtrc.json
    cp .oxfmtrc.json site/.oxfmtrc.json
    printf '%s\n' 'preserve_patterns = ["ordinary explanation"]' > .uncomment.toml
    printf '%s\n' 'wraplen = 10' > tex-fmt.toml
    printf '%s\n' 'root = true' '[*]' 'indent_style = tab' 'indent_size = 8' 'end_of_line = crlf' \
      'insert_final_newline = false' 'max_line_length = 20' > .editorconfig
    for config_state in local tracked; do
      if [[ $config_state == tracked ]]; then
        git add --force -- pyproject.toml .oxfmtrc.json site/.oxfmtrc.json .uncomment.toml tex-fmt.toml .editorconfig
      fi
      git restore --worktree -- "''${sources[@]}"
      treefmt --no-cache
      git diff --binary -- "''${sources[@]}" | cmp expected-format.diff -
    done
    ${pkgs.python3}/bin/python - <<'PY'
    from pathlib import Path
    import json
    source = Path("supporting/ordered.nix").read_text()
    assert "ordinary explanation" not in source
    assert source.index("a = 1;") < source.index("z = 2;")
    python_source = Path("site/helpers/extra.py").read_text()
    assert python_source.index('value = "hello"') < python_source.index("def message():")
    assert "`first\n\nsecond`" in Path("site/script.js").read_text()
    assert "first\n\nsecond" in Path("site/index.html").read_text()
    assert Path("supporting/data.json").stat().st_mtime == 1
    assert Path("supporting/ordered.nix").stat().st_mtime == 1
    text = Path("supporting/data.json").read_text()
    assert text.endswith("\n")
    assert json.loads(text) == {"value": "first\nsecond", "items": [1, 2]}
    PY
    cmp expected-lock flake.lock
    cat > supporting/parse.js <<'JS'
    /* oxlint-disable eslint/no-empty */
    export const parse = (input) => {
      try { return JSON.parse(input); } catch {
        // ordinary explanation
      } finally {
        JSON.stringify(input);
      }
      return false;
    };
    JS
    treefmt --no-cache supporting/parse.js
    ${lintTool}/bin/treefmt --no-cache supporting/parse.js
    printf '%s\n' '{label="valid";}' > fixtures/broken.nix
    cp fixtures/broken.nix expected-valid.nix
    printf '%s\n' '{ broken = ; } # ordinary explanation' > supporting/broken.nix
    cp supporting/broken.nix expected-broken.nix
    if treefmt --no-cache fixtures/broken.nix supporting/broken.nix > broken-format.log 2>&1; then
      exit 1
    fi
    grep -F 'supporting/broken.nix:1:' broken-format.log
    cmp expected-valid.nix fixtures/broken.nix
    cmp expected-broken.nix supporting/broken.nix
    mkdir -p $out
  ''
