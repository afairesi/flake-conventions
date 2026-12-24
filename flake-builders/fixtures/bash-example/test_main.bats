@test "runtime and test dependencies should be available to tests" {
  [[ "$(test-tool)" == ready ]]
  [[ "$(hello --greeting=ready)" == ready ]]
}

@test "installed command should preserve argument boundaries when invoked by name or path" {
  for executable in bash-example "$PACKAGE_E2E_EXECUTABLE"; do
    run "$executable" 'first arg' --flag
    [[ "$status" -eq 0 ]]
    [[ "$output" == $'two words\nfirst arg\n--flag' ]]
  done
}
