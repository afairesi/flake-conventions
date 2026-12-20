{
  files,
  name,
  package,
  pkgs,
  repository,
}:
let
  inherit (pkgs) lib;
  hook = if package.afairesiKind or "" == "bash" then "postCheck" else "postFixup";
  isLatex = package.afairesiKind or "" == "latex";
  launcher = pkgs.writeShellScript "${name}-artifacts" ''
    set -euo pipefail
    repository=${lib.escapeShellArg repository}
    checkout="$HOME/$repository"
    if worktree=$(${pkgs.gitMinimal}/bin/git rev-parse --show-toplevel 2>/dev/null) &&
       origin=$(${pkgs.gitMinimal}/bin/git -C "$worktree" remote get-url origin 2>/dev/null); then
      case "''${origin%.git}" in
        "https://$repository"|"ssh://git@$repository"|"git@''${repository%%/*}:''${repository#*/}") checkout="$worktree" ;;
      esac
    fi
    export FLAKE_ARTIFACT_DIR="$checkout"/${lib.escapeShellArg name}/tmp
    bin=$(${pkgs.coreutils}/bin/dirname -- "$(${pkgs.coreutils}/bin/realpath -- "$0")")
    ${pkgs.coreutils}/bin/mkdir -p -- "$FLAKE_ARTIFACT_DIR"
    ${
      if isLatex then
        ''
          if (( $# )); then
            echo "Usage: ${name}" >&2
            exit 2
          fi
          destination="$FLAKE_ARTIFACT_DIR/ms.pdf"
          staged=$(${pkgs.coreutils}/bin/mktemp -- "$destination.XXXXXXXX")
          trap '${pkgs.coreutils}/bin/rm -f -- "$staged"' EXIT
          ${pkgs.coreutils}/bin/install -m644 -- "$bin/../ms.pdf" "$staged"
          ${pkgs.coreutils}/bin/mv -fT -- "$staged" "$destination"
          printf '%s\n' "$destination"
        ''
      else
        ''
          program="$bin"/${lib.escapeShellArg ".${main}-generator"}
          if (( $# )); then exec "$program" "$@"; fi
          "$program"
        ''
    }
    ${lib.concatMapStringsSep "\n" (file: ''
      expected="$FLAKE_ARTIFACT_DIR"/${lib.escapeShellArg file}
      if [[ ! -f "$expected" || ! -s "$expected" ]]; then
        printf 'Expected a nonempty artifact at %s\n' "$expected" >&2
        exit 1
      fi
    '') files}
  '';
  main = package.meta.mainProgram or name;
  validPath =
    value:
    builtins.isString value
    && lib.all (part: part != "." && part != ".." && builtins.match "[A-Za-z0-9._+-]+" part != null) (
      lib.splitString "/" value
    );
in
assert lib.assertMsg (
  validPath repository && lib.all validPath files
) "Artifact repository and file names must be safe relative paths";
package.overrideAttrs (previous: {
  ${hook} =
    (previous.${hook} or "")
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
