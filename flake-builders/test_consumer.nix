{
  inputs,
  pkgs,
  system,
}:
let
  inherit (consumer.packages.${system}) example;
  inherit (import ./test_fixtures.nix { inherit inputs pkgs system; })
    consumer
    htmlPackage
    pythonLibrary
    overridden
    ;
  artifact = import ./artifact.nix {
    inherit pkgs;
    files = [ "result.txt" ];
    name = "fixture";
    package = pkgs.stdenvNoCC.mkDerivation {
      dontUnpack = true;
      installPhase = ''
        mkdir -p "$out/bin"
        cp ${pkgs.writeShellScript "fixture" ''
          if [[ $# -gt 0 ]]; then printf '%s\n' "$@"; exit; fi
          if [[ ! -v SKIP_RESULT ]]; then printf '%s\n' recorded > "$FLAKE_ARTIFACT_DIR/result.txt"; fi
        ''} "$out/bin/fixture"
      '';
      meta.mainProgram = "fixture";
      name = "fixture";
    };
    repository = "example.invalid/team/project";
  };
  bashArtifact = import ./artifact.nix {
    inherit pkgs;
    files = [ "result.txt" ];
    name = "bash-example";
    package = inputs.self.lib.mkBashPackage {
      inherit pkgs;
      derivationArgs.postCheck = ''touch "$out/checked"'';
      runtimeEnv.GREETING = "two words";
      runtimeInputs = [ pkgs.hello ];
      src = ./fixtures/bash-example;
    };
    repository = "example.invalid/team/project";
  };
  failedCheck = pkgs.testers.testBuildFailure' {
    drv = overriddenCheck.overrideAttrs {
      src = pkgs.writeTextDir "test_main.py" ''
        from hypothesis import given, settings, strategies as st

        @given(st.just(0))
        def test_generated_value_should_be_nonzero(value):
            assert settings.default.max_examples == 100
            assert settings.default.derandomize
            assert value != 0, "generated assertion failed"
      '';
    };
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
  latexPackage = inputs.self.lib.mkLatexPackage {
    inherit pkgs;
    passthru.manuscript = ./fixtures/example/ms.tex;
    postInstall = ''touch "$out/installed"'';
    src = ./fixtures/example;
  };
  lintTool = (import ./main.nix inputs).lint {
    inherit pkgs;
    self = consumer;
  };
  overriddenCheck = overridden.checks.${system}.example;
in
pkgs.runCommand "afairesi-consumer-contract"
  {
    nativeBuildInputs = [
      failedCheck
      failedNixCheck
      consumer.checks.${system}.bash-example
      consumer.checks.${system}.pkgs-python_native-contract
      consumer.checks.${system}.nix-library
      consumer.checks.${system}.nix-tests
      consumer.formatter.${system}
      pkgs.git
    ];
  }
  ''
    (
      mkdir -p "artifact checkout/fixture"
      cd "artifact checkout"
      git init -q
      git remote add origin https://example.invalid/team/project.git
      test -f ${bashArtifact}/checked
      if SKIP_RESULT=1 ${pkgs.lib.getExe bashArtifact}; then exit 1; fi
      ${pkgs.lib.getExe bashArtifact}
      test "$(cat bash-example/tmp/result.txt)" = 'two words'
      test "$(${pkgs.lib.getExe bashArtifact} 'first arg' --flag)" = "$(printf '%s\n' 'two words' 'first arg' --flag)"
      cd fixture
      if SKIP_RESULT=1 ${pkgs.lib.getExe artifact}; then exit 1; fi
      ${pkgs.lib.getExe artifact}
      test "$(cat tmp/result.txt)" = recorded
      test "$(${pkgs.lib.getExe artifact} 'relative input.md')" = 'relative input.md'
    )
    test -s ${overriddenCheck}/html/index.html
    ${pkgs.python3}/bin/python - <<'PY'
    import json
    from pathlib import Path

    source = Path("${example.src}/main.py")
    files = json.loads(Path("${overriddenCheck}/coverage.json").read_text())["files"]
    assert set(files) == {str(source)}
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
    head -c 5 ${latexPackage}/ms.pdf | grep -F '%PDF-'
    test -f ${latexPackage}/installed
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
    cmp ${latexPackage.manuscript} ${example}/${example.pythonModule.sitePackages}/example/ms.tex
    test "$(cat ${consumer.packages.${system}.nix-library})" = 42
    test "$(cat ${consumer.packages.${system}.nix-tests})" = 'tested without main.nix'
    test "$(${pkgs.lib.getExe consumer.packages.${system}.rust-native})" = 42
    unset AFAIRESI_CONSUMER_HOOK
    expected=$(printf '%s\n' loaded "['two words', '--flag']")
    actual=$(${consumer.apps.${system}.example.program} 'two words' --flag)
    test "$actual" = "$expected"
    expected=$(printf '%s\n' unloaded "['two words', '--flag']")
    actual=$(${pkgs.lib.getExe example} 'two words' --flag)
    test "$actual" = "$expected"
    status=0
    AFAIRESI_CONSUMER_FAIL=1 ${consumer.apps.${system}.example.program} > failed-output || status=$?
    test "$status" = 23
    test ! -s failed-output
    cp -R ${consumer.outPath} formatted
    chmod -R u+w formatted
    cd formatted
    printf '{}\n' > flake.nix
    touch flake.lock
    ${
      (pkgs.python3.withPackages (_: [ inputs.self.packages.${system}.flake_layout ]))
    }/bin/python - <<'PY'
    from pathlib import Path
    from flake_layout import validate_flake_source

    validate_flake_source(Path.cwd())
    PY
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
    printf '%s\n' '*' '!*/' > .gitignore
    printf '%s\n' '{' '"value": "first\nsecond",' '"items": [1, 2]' '}' > supporting/data.json
    cp supporting/data.json flake.lock
    cp flake.lock expected-lock
    git init --quiet
    git add --force .gitignore flake.lock flake.nix
    treefmt --no-cache supporting/{ordered.nix,data.json} fixtures/{extra.py,source.py.txt} flake.lock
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
    printf '%s\n' '{ broken = ; } # ordinary explanation' > supporting/broken.nix
    cp supporting/broken.nix expected-broken.nix
    if treefmt --no-cache supporting/broken.nix > broken-format.log 2>&1; then
      exit 1
    fi
    cmp expected-broken.nix supporting/broken.nix
    mkdir -p $out
  ''
