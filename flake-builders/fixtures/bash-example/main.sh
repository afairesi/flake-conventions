if (($# == 0)) && [[ -v FLAKE_ARTIFACT_DIR ]]; then
  if [[ ! -v SKIP_RESULT ]]; then
    hello --greeting="$GREETING" >"$FLAKE_ARTIFACT_DIR/result.txt"
    printf '%s\n' "$PWD" >"$FLAKE_ARTIFACT_DIR/directory.txt"
  fi
  exit 0
fi
hello --greeting="$GREETING"
printf '%s\n' "$@"
