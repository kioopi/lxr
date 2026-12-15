# Tests for the checks mise-tasks/lxr/_default (mise run lxr) makes before it
# installs or generates anything. The full run is covered by
# `mise run e2e --variant bootstrap`.

setup() {
  root="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  script="$root/mise-tasks/lxr/_default"
  parent="$BATS_TEST_TMPDIR/projects"
}

@test "rejects a name that is not snake_case" {
  run env usage_name="My-App" usage_dir="$parent" "$script"
  [ "$status" -eq 1 ]
  [[ "$output" == *"'My-App' is not a valid app name"* ]]
  [ ! -e "$parent/My-App" ]
}

@test "rejects a name starting with a digit" {
  run env usage_name="1app" usage_dir="$parent" "$script"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not a valid app name"* ]]
}

@test "refuses to overwrite an existing project" {
  mkdir -p "$parent/my_app/my_app"
  touch "$parent/my_app/my_app/keep"
  run env usage_name="my_app" usage_dir="$parent" "$script"
  [ "$status" -eq 1 ]
  [[ "$output" == *"already exists"* ]]
  [ -e "$parent/my_app/my_app/keep" ]
}
