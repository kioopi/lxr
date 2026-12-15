# Tests for bootstrap/install. They only ever edit a temporary config file
# (MISE_GLOBAL_CONFIG_FILE), never the real global mise config.

setup() {
  root="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  install="$root/bootstrap/install"
  export MISE_GLOBAL_CONFIG_FILE="$BATS_TEST_TMPDIR/mise/config.toml"
  git_include="git::https://github.com/kioopi/lxr.git//mise-tasks"
}

includes() { mise config get -f "$MISE_GLOBAL_CONFIG_FILE" task_config.includes; }

@test "creates the config and adds the git include on main, after the global tasks dir" {
  run "$install"
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$git_include?ref=main\"]" ]
}

@test "--ref pins the include to a tag" {
  run "$install" --ref v0.2.0
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$git_include?ref=v0.2.0\"]" ]
}

@test "running again with another ref replaces the old include" {
  "$install" --ref v0.1.0
  run "$install" --ref v0.2.0
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$git_include?ref=v0.2.0\"]" ]
}

@test "running twice with the same ref changes nothing" {
  "$install"
  before="$(cat "$MISE_GLOBAL_CONFIG_FILE")"
  run "$install"
  [ "$status" -eq 0 ]
  [ "$(cat "$MISE_GLOBAL_CONFIG_FILE")" = "$before" ]
}

@test "--path uses a local checkout instead of the git include" {
  "$install"
  run "$install" --path "$root"
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$root/mise-tasks\"]" ]
}

@test "--path refuses a directory that is not an LXR checkout" {
  run "$install" --path "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not"*"LXR checkout"* ]]
}

@test "keeps includes and settings that are not LXR's" {
  mkdir -p "$(dirname "$MISE_GLOBAL_CONFIG_FILE")"
  cat >"$MISE_GLOBAL_CONFIG_FILE" <<TOML
[tools]
elixir = "latest"

[task_config]
includes = ["~/my-tasks"]
TOML
  run "$install"
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/my-tasks\", \"$git_include?ref=main\"]" ]
  grep -qx 'elixir = "latest"' "$MISE_GLOBAL_CONFIG_FILE"
}

@test "warns about an inline lxr task that would shadow the included one" {
  mkdir -p "$(dirname "$MISE_GLOBAL_CONFIG_FILE")"
  printf '[tasks.lxr]\nrun = "echo old"\n' >"$MISE_GLOBAL_CONFIG_FILE"
  run "$install"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[tasks.lxr]"* ]]
}

@test "rejects unknown arguments" {
  run "$install" --frobnicate
  [ "$status" -eq 2 ]
  [ ! -e "$MISE_GLOBAL_CONFIG_FILE" ]
}
