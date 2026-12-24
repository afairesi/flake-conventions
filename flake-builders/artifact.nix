{
  files,
  name,
  package,
  pkgs,
  recovery ? null,
  repository,
}:
let
  inherit (pkgs) lib;
  isLatex = package.afairesiKind or "" == "latex";
  launcher = pkgs.writeShellScript "${name}-artifacts" ''
    set -euo pipefail
    repository=${lib.escapeShellArg repository}
    base="''${HOME:?HOME must name an absolute directory}"
    [[ "$base" = /* ]] || { echo "HOME must be absolute" >&2; exit 1; }
    checkout="$base/$repository"
    if worktree=$(${pkgs.gitMinimal}/bin/git rev-parse --show-toplevel 2>/dev/null) &&
       origin=$(${pkgs.gitMinimal}/bin/git -C "$worktree" remote get-url origin 2>/dev/null); then
      case "''${origin%.git}" in
        "https://$repository"|"ssh://git@$repository"|"git@''${repository%%/*}:''${repository#*/}") base="$worktree"; checkout="$worktree" ;;
      esac
    fi
    export FLAKE_ARTIFACT_DIR="$checkout"/${lib.escapeShellArg name}/tmp
    bin=$(${pkgs.coreutils}/bin/dirname -- "$(${pkgs.coreutils}/bin/realpath -- "$0")")
    check_path() {
      local path=$1
      while [[ "$path" != "$base" ]]; do
        if [[ -L "$path" ]]; then
          printf 'Refusing symbolic link at %s\n' "$path" >&2
          exit 1
        fi
        path=''${path%/*}
      done
    }
    check_file() {
      check_path "$1"
      if [[ -e "$1" ]] && [[ ! -f "$1" || $(${pkgs.coreutils}/bin/stat -c %h -- "$1") != 1 ]]; then
        printf 'Refusing unsafe artifact at %s\n' "$1" >&2
        exit 1
      fi
    }
    original=
    files=(${lib.escapeShellArgs files})
    check_path "$FLAKE_ARTIFACT_DIR"
    for file in "''${files[@]}"; do
      check_file "$FLAKE_ARTIFACT_DIR/$file"
    done
    if [[ ''${1-} == --clean ]]; then
      ${
        if recovery == null then
          ''
            echo "This package has no verified recovery method" >&2
            exit 2
          ''
        else
          ''
            if (( $# != 1 )); then echo "Usage: ${name} --clean" >&2; exit 2; fi
            originals=()
            stamps=()
            for file in "''${files[@]}"; do
              if [[ -f "$FLAKE_ARTIFACT_DIR/$file" ]]; then
                originals+=("$file")
                stamps+=("$(${pkgs.coreutils}/bin/stat -c '%d:%i:%z' -- "$FLAKE_ARTIFACT_DIR/$file")")
              fi
            done
            if (( ''${#originals[@]} == 0 )); then exit 0; fi
            original=$FLAKE_ARTIFACT_DIR
            FLAKE_ARTIFACT_DIR=$(${pkgs.coreutils}/bin/mktemp -d -- "$original/.verify.XXXXXXXX")
            trap '${pkgs.coreutils}/bin/rm -r -- "$FLAKE_ARTIFACT_DIR"' EXIT
            set -- ${lib.optionalString (recovery == "pull") "pull"}
          ''
      }
    fi
    (umask 077; ${pkgs.coreutils}/bin/mkdir -p -- "$FLAKE_ARTIFACT_DIR")
    ${
      if isLatex then
        ''
          if (( $# )); then
            echo "Usage: ${name}" >&2
            exit 2
          fi
          destination="$FLAKE_ARTIFACT_DIR/ms.pdf"
          (
            staged=$(${pkgs.coreutils}/bin/mktemp -- "$destination.XXXXXXXX")
            trap '${pkgs.coreutils}/bin/rm -f -- "$staged"' EXIT
            ${pkgs.coreutils}/bin/install -m644 -- "$bin/../ms.pdf" "$staged"
            ${pkgs.coreutils}/bin/mv -fT -- "$staged" "$destination"
            printf '%s\n' "$destination"
          )
        ''
      else
        ''
          program="$bin"/${lib.escapeShellArg ".${main}-generator"}
          if (( $# )) && [[ -z "$original" ]]; then exec "$program" "$@"; fi
          "$program" "$@"
        ''
    }
    for file in "''${files[@]}"; do
      expected="$FLAKE_ARTIFACT_DIR/$file"
      check_file "$expected"
      if [[ ! -f "$expected" || ! -s "$expected" ]]; then
        printf 'Expected a nonempty artifact at %s\n' "$expected" >&2
        exit 1
      fi
    done
    ${lib.optionalString (recovery != null) ''
      if [[ -n "$original" ]]; then
        for file in "''${originals[@]}"; do
          check_file "$original/$file"
          if ! ${pkgs.diffutils}/bin/cmp -s -- "$original/$file" "$FLAKE_ARTIFACT_DIR/$file"; then
            printf 'Keeping all outputs. Could not reproduce %s\n' "$original/$file" >&2
            exit 1
          fi
        done
        verify_stamp() {
          local i=$1
          local file=''${originals[i]}
          check_file "$original/$file"
          if [[ $(${pkgs.coreutils}/bin/stat -c '%d:%i:%z' -- "$original/$file") != "''${stamps[i]}" ]]; then
            printf 'File changed during verification: %s\n' "$original/$file" >&2
            exit 1
          fi
        }
        for i in "''${!originals[@]}"; do verify_stamp "$i"; done
        for i in "''${!originals[@]}"; do
          verify_stamp "$i"
          file=''${originals[i]}
          ${pkgs.coreutils}/bin/rm -- "$original/$file"
          printf 'Removed %s\n' "$original/$file"
        done
      fi
    ''}
  '';
  main = package.meta.mainProgram or name;
  outputs = lib.genAttrs files (_: true);
  phase = if package.afairesiKind or "" == "bash" then "checkPhase" else "postFixup";
  validComponent =
    value:
    builtins.isString value
    && !(builtins.elem (lib.toLower value) [
      "."
      ".."
      ".git"
    ])
    && builtins.match "[A-Za-z0-9._+-]+" value != null;
  validOutput =
    path:
    let
      parent = dirOf path;
    in
    parent == "." || (!(builtins.hasAttr parent outputs) && validOutput parent);
  validPath = value: builtins.isString value && lib.all validComponent (lib.splitString "/" value);
in
assert lib.assertMsg
  (
    validComponent name
    && validComponent main
    && validPath repository
    && builtins.isList files
    && lib.all validPath files
    && builtins.length files == builtins.length (builtins.attrNames outputs)
    && lib.all validOutput files
    && !(isLatex && recovery == "pull")
  )
  "Artifact names must be safe and output paths must be relative, unique and never directories of other outputs";
package.overrideAttrs (previous: {
  ${phase} =
    (previous.${phase} or "")
    + "\n"
    + ''
      mkdir -p "$out/bin"
      ${lib.optionalString (!isLatex) ''
        test -x "$out/bin/${main}"
        mv "$out/bin/${main}" "$out/bin/.${main}-generator"
      ''}
      install -m755 ${launcher} "$out/bin/${main}"
    '';
  meta = (previous.meta or { }) // {
    mainProgram = main;
  };
})
