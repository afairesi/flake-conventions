if [[ ${1-} == pull && -v FLAKE_ARTIFACT_DIR ]]; then
  printf downloaded >"$FLAKE_ARTIFACT_DIR/result.txt"
  exit 0
fi
if (($# == 0)) && [[ -v FLAKE_ARTIFACT_DIR ]]; then
  if [[ ! -v SKIP_RESULT ]]; then
    if [[ -v LINK_RESULT ]]; then
      ln -s "$LINK_RESULT" "$FLAKE_ARTIFACT_DIR/result.txt"
    else
      hello --greeting="$GREETING" >"$FLAKE_ARTIFACT_DIR/result.txt"
    fi
    printf '%s\n' "$PWD" >"$FLAKE_ARTIFACT_DIR/directory.txt"
    if [[ -v TOUCH_ORIGINAL ]]; then
      touch "$FLAKE_ARTIFACT_DIR/../directory.txt"
    fi
  fi
  exit 0
fi
hello --greeting="$GREETING"
printf '%s\n' "$@"
