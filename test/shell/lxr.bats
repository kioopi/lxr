# Tests for the checks mise-tasks/lxr/_default (mise run lxr) makes before it
# installs or generates anything. The full run is covered by
# `mise run e2e --variant bootstrap`.

setup() {
  root="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  script="$root/mise-tasks/lxr/_default"
  parent="$BATS_TEST_TMPDIR/projects"
  export LXR_HOME="$BATS_TEST_TMPDIR/lxr-home"
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
}

# A stand-in for the clone bootstrap/install --mode clone makes, tagged
# v0.1.0.
make_clone() {
  mkdir -p "$LXR_HOME/mise-tasks/lxr"
  cp "$script" "$LXR_HOME/mise-tasks/lxr/_default"
  git -C "$LXR_HOME" init --quiet --initial-branch=main
  git -C "$LXR_HOME" add -A && git -C "$LXR_HOME" commit --quiet -m v1 && git -C "$LXR_HOME" tag v0.1.0
}

# Prints the LXR source the task would install, and stops there.
# (--dir points at the test's tmpdir in case it doesn't stop.)
source_of() { run env usage_name=my_app usage_dir="$parent" LXR_PRINT_SOURCE=1 "$@"; }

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

@test "installed from a clone on a release tag, it installs that tag" {
  make_clone
  source_of "$LXR_HOME/mise-tasks/lxr/_default"
  [ "$status" -eq 0 ]
  [ "$output" = "github:kioopi/lxr@v0.1.0" ]
}

@test "installed from a clone between tags, it installs that commit" {
  make_clone
  echo v2 >"$LXR_HOME/VERSION"
  git -C "$LXR_HOME" add -A && git -C "$LXR_HOME" commit --quiet -m v2
  source_of "$LXR_HOME/mise-tasks/lxr/_default"
  [ "$status" -eq 0 ]
  [ "$output" = "github:kioopi/lxr@$(git -C "$LXR_HOME" rev-parse HEAD)" ]
}

@test "run from a development checkout, it installs main and says so" {
  source_of "$script"
  [ "$status" -eq 0 ]
  [[ "$output" == *"development checkout"* ]]
  [ "${lines[-1]}" = "github:kioopi/lxr" ]
}

@test "--lxr and LXR_SOURCE win over the version the task comes from" {
  make_clone
  source_of usage_lxr=path:/src/lxr "$LXR_HOME/mise-tasks/lxr/_default"
  [ "$output" = "path:/src/lxr" ]
  source_of LXR_SOURCE=github:kioopi/lxr@main "$LXR_HOME/mise-tasks/lxr/_default"
  [ "$output" = "github:kioopi/lxr@main" ]
}
