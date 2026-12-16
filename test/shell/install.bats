# Tests for bootstrap/install and mise-tasks/lxr/update. They only edit a
# temporary config file (MISE_GLOBAL_CONFIG_FILE) and clone a local fixture
# repository, never the real global mise config or GitHub.

setup() {
  root="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  install="$root/bootstrap/install"
  export MISE_GLOBAL_CONFIG_FILE="$BATS_TEST_TMPDIR/mise/config.toml"
  export LXR_HOME="$BATS_TEST_TMPDIR/lxr-home"
  # Never the real jj config: bootstrap/install adds the `jj push` alias.
  export JJ_CONFIG="$BATS_TEST_TMPDIR/jj/config.toml"
  push_alias='["util", "exec", "--", "mise", "run", "lxr:push", "--"]'
  # No terminal to ask on, unless a test provides answers.
  export LXR_TTY="$BATS_TEST_TMPDIR/no-tty"
  unset MISE_EXPERIMENTAL
  git_include="git::https://github.com/kioopi/lxr.git//mise-tasks"
  # Never GitHub: looking up the newest release tag of the real repo finds
  # nothing (and falls back to main) unless a test provides a source repo.
  export GIT_CONFIG_GLOBAL="$BATS_TEST_TMPDIR/gitconfig" GIT_CONFIG_NOSYSTEM=1
  git config --global url."$BATS_TEST_TMPDIR/no-such-repo".insteadOf https://github.com/kioopi/lxr.git
}

includes() { mise config get -f "$MISE_GLOBAL_CONFIG_FILE" task_config.includes; }
experimental() { mise config get -f "$MISE_GLOBAL_CONFIG_FILE" settings.experimental 2>/dev/null; }

# A local stand-in for the GitHub repo: the real install and update scripts,
# a tag v0.1.0, and one more commit on main.
make_source_repo() {
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
  src="$BATS_TEST_TMPDIR/src"
  mkdir -p "$src/mise-tasks/lxr" "$src/bootstrap"
  cp "$root/bootstrap/install" "$src/bootstrap/"
  cp "$root/mise-tasks/lxr/update" "$src/mise-tasks/lxr/"
  git -C "$src" init --quiet --initial-branch=main
  echo v1 >"$src/VERSION"
  git -C "$src" add -A && git -C "$src" commit --quiet -m v1 && git -C "$src" tag v0.1.0
  echo v2 >"$src/VERSION"
  git -C "$src" commit --quiet -am v2
  export LXR_REPO="$src"
}

@test "with experimental already on, uses the git include without asking" {
  export MISE_EXPERIMENTAL=1
  run "$install"
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$git_include?ref=main\"]" ]
}

@test "--mode git enables experimental in the config and adds the git include" {
  run "$install" --mode git
  [ "$status" -eq 0 ]
  [ "$(experimental)" = "true" ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$git_include?ref=main\"]" ]
}

@test "without experimental, a flag or a terminal, it explains the options and changes nothing" {
  run "$install"
  [ "$status" -eq 1 ]
  [[ "$output" == *"--mode git"* && "$output" == *"--mode clone"* ]]
  [ ! -s "$MISE_GLOBAL_CONFIG_FILE" ]
}

@test "asks on the terminal: answering 1 chooses the git include" {
  echo 1 >"$LXR_TTY"
  run "$install"
  [ "$status" -eq 0 ]
  [ "$(experimental)" = "true" ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$git_include?ref=main\"]" ]
}

@test "asks on the terminal: answering 2 chooses a local clone" {
  make_source_repo
  echo 2 >"$LXR_TTY"
  run "$install"
  [ "$status" -eq 0 ]
  [ -z "$(experimental)" ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$LXR_HOME/mise-tasks\"]" ]
}

@test "--mode clone checks out the ref and includes the clone" {
  make_source_repo
  run "$install" --mode clone --ref v0.1.0
  [ "$status" -eq 0 ]
  [ "$(cat "$LXR_HOME/VERSION")" = v1 ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$LXR_HOME/mise-tasks\"]" ]
}

@test "--mode clone again moves an existing clone to the new ref" {
  make_source_repo
  "$install" --mode clone --ref v0.1.0
  run "$install" --mode clone --ref main
  [ "$status" -eq 0 ]
  [ "$(cat "$LXR_HOME/VERSION")" = v2 ]
}

@test "lxr:update in a clone moves it to the new ref" {
  make_source_repo
  "$install" --mode clone --ref v0.1.0
  run env usage_ref=main "$LXR_HOME/mise-tasks/lxr/update"
  [ "$status" -eq 0 ]
  [ "$(cat "$LXR_HOME/VERSION")" = v2 ]
}

@test "--ref pins the git include to a tag" {
  run "$install" --mode git --ref v0.2.0
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$git_include?ref=v0.2.0\"]" ]
}

@test "running again with another mode or ref replaces the old include" {
  make_source_repo
  "$install" --mode clone
  unset LXR_REPO
  run "$install" --mode git --ref v0.2.0
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$git_include?ref=v0.2.0\"]" ]
}

@test "running twice with the same options changes nothing" {
  "$install" --mode git
  before="$(cat "$MISE_GLOBAL_CONFIG_FILE")"
  run "$install" --mode git
  [ "$status" -eq 0 ]
  [ "$(cat "$MISE_GLOBAL_CONFIG_FILE")" = "$before" ]
}

@test "--path uses a local checkout, needing neither experimental nor a clone" {
  run "$install" --path "$root"
  [ "$status" -eq 0 ]
  [ -z "$(experimental)" ]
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
  run "$install" --mode git
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/my-tasks\", \"$git_include?ref=main\"]" ]
  grep -qx 'elixir = "latest"' "$MISE_GLOBAL_CONFIG_FILE"
}

@test "warns about an inline lxr task that would shadow the included one" {
  mkdir -p "$(dirname "$MISE_GLOBAL_CONFIG_FILE")"
  printf '[tasks.lxr]\nrun = "echo old"\n' >"$MISE_GLOBAL_CONFIG_FILE"
  run "$install" --mode git
  [ "$status" -eq 0 ]
  [[ "$output" == *"[tasks.lxr]"* ]]
}

@test "rejects unknown arguments" {
  run "$install" --frobnicate
  [ "$status" -eq 2 ]
  [ ! -e "$MISE_GLOBAL_CONFIG_FILE" ]
}

@test "rejects an unknown mode" {
  run "$install" --mode ftp
  [ "$status" -eq 2 ]
  [ ! -e "$MISE_GLOBAL_CONFIG_FILE" ]
}

@test "lxr:update leaves a development checkout alone, even a clean detached one" {
  make_source_repo
  dev="$BATS_TEST_TMPDIR/dev"
  git clone --quiet "$src" "$dev"
  git -C "$dev" checkout --quiet --detach v0.1.0
  run env usage_ref=main "$dev/mise-tasks/lxr/update"
  [ "$status" -eq 1 ]
  [[ "$output" == *"development checkout"* ]]
  [ "$(cat "$dev/VERSION")" = v1 ]
}

@test "adds the jj push alias" {
  run "$install" --path "$root"
  [ "$status" -eq 0 ]
  [ "$(jj config get aliases.push)" = "$push_alias" ]
  [[ "$output" == *"jj push"* ]]
}

@test "leaves a different jj push alias alone and warns" {
  mkdir -p "$(dirname "$JJ_CONFIG")"
  jj config set --user aliases.push '["git", "push"]'
  run "$install" --path "$root"
  [ "$status" -eq 0 ]
  [ "$(jj config get aliases.push)" = '["git", "push"]' ]
  [[ "$output" == *"aliases.push"* ]]
}

@test "adding the jj push alias is safe to repeat" {
  "$install" --path "$root" >/dev/null
  run "$install" --path "$root"
  [ "$status" -eq 0 ]
  [ "$(jj config get aliases.push)" = "$push_alias" ]
  [[ "$output" != *"warning"* ]]
}

@test "without jj it skips the alias" {
  export LXR_JJ="$BATS_TEST_TMPDIR/no-such-jj"
  run "$install" --path "$root"
  [ "$status" -eq 0 ]
  [ ! -e "$JJ_CONFIG" ]
}

@test "without --ref, a clone uses the newest release tag, skipping pre-releases" {
  make_source_repo
  git -C "$src" tag v0.9.0
  echo v3 >"$src/VERSION"
  git -C "$src" commit --quiet -am v3
  git -C "$src" tag v0.10.0-rc.1
  run "$install" --mode clone
  [ "$status" -eq 0 ]
  [ "$(git -C "$LXR_HOME" rev-parse HEAD)" = "$(git -C "$src" rev-parse v0.9.0)" ]
}

@test "without --ref, the git include pins the newest release tag" {
  make_source_repo
  run "$install" --mode git
  [ "$status" -eq 0 ]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"git::$src//mise-tasks?ref=v0.1.0\"]" ]
}

@test "without --ref, falls back to main when no release tag can be found" {
  run "$install" --mode git
  [ "$status" -eq 0 ]
  [[ "$output" == *"using main"* ]]
  [ "$(includes)" = "[\"~/.config/mise/tasks\", \"$git_include?ref=main\"]" ]
}

@test "lxr:update without --ref moves a clone to the newest release tag" {
  make_source_repo
  "$install" --mode clone --ref main
  git -C "$src" tag v0.2.0
  echo v3 >"$src/VERSION"
  git -C "$src" commit --quiet -am v3
  run "$LXR_HOME/mise-tasks/lxr/update"
  [ "$status" -eq 0 ]
  [ "$(git -C "$LXR_HOME" describe --tags --exact-match)" = "v0.2.0" ]
}
