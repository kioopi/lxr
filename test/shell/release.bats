# Tests for priv/release, the shared release script, against a throwaway mix
# project (test/shell/helpers/release_fixture.bash).

load helpers/release_fixture

setup() {
  release_setup
  make_project
}

@test "prints usage without a version" {
  release
  [ "$status" -eq 1 ]
  [[ "$output" == *"Usage"* ]]
}

@test "rejects a version that is not SemVer" {
  release banana
  [ "$status" -eq 1 ]
  [[ "$output" == *"not a SemVer version"* ]]
}

@test "rejects a version that is not newer than mix.exs" {
  release 0.1.0 --dry-run
  [ "$status" -eq 1 ]
  [[ "$output" == *"not newer"* ]]
}

@test "rejects an unknown flag" {
  release 0.2.0 --bogus
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown option: --bogus"* ]]
}

@test "refuses a version whose tag already exists" {
  jj tag set v0.2.0 -r main >/dev/null 2>&1
  release 0.2.0 --dry-run
  [ "$status" -eq 1 ]
  [[ "$output" == *"tag v0.2.0 already exists"* ]]
}

@test "refuses a change without a description" {
  jj new main >/dev/null 2>&1
  echo change >undescribed.txt
  jj new >/dev/null 2>&1
  jj bookmark move main --to @- >/dev/null 2>&1
  undescribed=$(jj log -r main --no-graph -T 'change_id.short()')
  release 0.2.0 --dry-run
  [ "$status" -eq 1 ]
  [[ "$output" == *"no description"* ]]
  [[ "$output" == *"$undescribed"* ]]
}

@test "refuses when main is behind main@origin" {
  jj git push --bookmark main >/dev/null 2>&1
  jj bookmark move main --to main- --allow-backwards >/dev/null 2>&1
  release 0.2.0 --dry-run
  [ "$status" -eq 1 ]
  [[ "$output" == *"behind main@origin"* ]]
}

@test "releases a project that was never pushed" {
  rm -rf "$project" "$remote"
  make_project
  jj git remote remove origin >/dev/null 2>&1
  git init -q --bare "$remote"
  jj git remote add origin "$remote"
  release 0.2.0 --dry-run
  [ "$status" -eq 0 ]
}

@test "dry run prints the changelog section and changes nothing" {
  op_before=$(op_id)
  refs_before=$(remote_refs)
  release 0.2.0 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"## [0.2.0]"* ]]
  [[ "$output" == *"fix: fix it"* ]]
  [ "$(mix_version)" = "0.1.0" ]
  [ ! -e CHANGELOG.md ]
  [ "$(op_id)" = "$op_before" ]
  [ -z "$(tag_target v0.2.0)" ]
  [ "$(remote_refs)" = "$refs_before" ]
}

@test "groups ci commits" {
  add_commit "ci: add a workflow" ci.yml "name: CI"
  release 0.2.0 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"### CI"* ]]
  [[ "$output" == *"Add a workflow"* ]]
}

@test "a failing gate pushes nothing and explains the undo" {
  add_commit "style: add a badly formatted module" lib/bad.ex 'defmodule   Bad do
end'
  op_before=$(jj op log -n1 --no-graph -T 'id.short()')
  refs_before=$(remote_refs)
  release 0.2.0
  [ "$status" -eq 1 ]
  [[ "$output" == *"jj op restore $op_before"* ]]
  [ "$(remote_refs)" = "$refs_before" ]
}

@test "releases" {
  release 0.2.0
  [ "$status" -eq 0 ]
  [[ "$(main_file mix.exs)" == *'@version "0.2.0"'* ]]
  [[ "$(main_file CHANGELOG.md | head -1)" == "## [0.2.0] - $(date +%Y-%m-%d)" ]]
  [ "$(jj log -r main --no-graph -T 'description.first_line()')" = "chore(release): v0.2.0" ]
  [ "$(tag_target v0.2.0)" = "$(jj log -r main --no-graph -T 'change_id')" ]
  [ "$(git --git-dir="$remote" rev-parse refs/heads/main)" = "$(jj log -r main --no-graph -T 'commit_id')" ]
  git --git-dir="$remote" rev-parse -q --verify refs/tags/v0.2.0
  [ "$(jj log -r '@ & empty() & main+' --no-graph -T 'change_id')" = "$(jj log -r @ --no-graph -T 'change_id')" ]
}

@test "first release without a tag covers the whole history" {
  remake_project --no-tag
  release 0.1.0
  [ "$status" -eq 0 ]
  [[ "$(main_file mix.exs)" == *'@version "0.1.0"'* ]]
  changelog=$(main_file CHANGELOG.md)
  [[ "$changelog" == "## [0.1.0]"* ]]
  [[ "$changelog" == *"Add a module"* ]]
  [[ "$changelog" == *"Fix it"* ]]
  [ "$(tag_target v0.1.0)" = "$(jj log -r main --no-graph -T 'change_id')" ]
}

@test "first release may also bump the version" {
  remake_project --no-tag
  release 0.2.0
  [ "$status" -eq 0 ]
  [[ "$(main_file mix.exs)" == *'@version "0.2.0"'* ]]
}

@test "first release refuses an older version" {
  remake_project --no-tag
  release 0.0.9
  [ "$status" -eq 1 ]
  [[ "$output" == *"older than the current version 0.1.0"* ]]
}

@test "dry run says it is the first release" {
  remake_project --no-tag
  release 0.1.0 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"first release"* ]]
  [[ "$output" == *"## [0.1.0]"* ]]
}

@test "a project cliff.toml overrides LXR's" {
  printf '[changelog]\nbody = "PROJECT CLIFF {{ version }}"\n\n[git]\nconventional_commits = true\n' >cliff.toml
  release 0.2.0 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT CLIFF v0.2.0"* ]]
}

@test "runs the project's release:check task first" {
  add_commit "build: add a release check" mise.toml '[tasks."release:check"]
run = "touch checked"'
  release 0.2.0
  [ "$status" -eq 0 ]
  [ -e "$project/checked" ]
}

@test "a failing release:check aborts before tagging" {
  add_commit "build: add a release check" mise.toml '[tasks."release:check"]
run = "exit 3"'
  release 0.2.0
  [ "$status" -eq 1 ]
  [[ "$output" == *"release:check failed"* ]]
  [[ "$output" == *"jj op restore"* ]]
  [ -z "$(tag_target v0.2.0)" ]
}

@test "prints Hex steps only for packages" {
  release 0.2.0
  [ "$status" -eq 0 ]
  [[ "$output" != *"mix hex.publish"* ]]

  remake_project
  jj new main >/dev/null 2>&1
  sed -i 's/^      app: :fixture,$/&\n      package: [licenses: ["MIT"]],/' mix.exs
  jj commit -m "build: describe the package" >/dev/null 2>&1
  jj bookmark move main --to @- >/dev/null 2>&1
  release 0.2.0
  [ "$status" -eq 0 ]
  [[ "$output" == *"mix hex.publish"* ]]
}

@test "runs on the project in the current directory" {
  mkdir -p deps/lxr/priv
  cp "$root/priv/release" "$root/priv/cliff.toml" deps/lxr/priv/
  cd lib
  run "$project/deps/lxr/priv/release" 0.2.0
  [ "$status" -eq 0 ]
  [ "$(tag_target v0.2.0)" = "$(jj log -r main --no-graph -T 'change_id')" ]
}

# jj's working copy is often above main, and git's HEAD with it.
work_above_main() {
  jj new main >/dev/null 2>&1
  echo wip >wip.txt
  jj commit -m "feat: not released yet" >/dev/null 2>&1
}

@test "the dry run leaves out commits above main" {
  work_above_main
  release 0.2.0 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Fix it"* ]]
  [[ "$output" != *"Not released yet"* ]]
}

@test "the first release dry run leaves out commits above main" {
  remake_project --no-tag
  work_above_main
  release 0.1.0 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Add a module"* ]]
  [[ "$output" != *"Not released yet"* ]]
}

# mix new and igniter.new write the version inline, without @version.
inline_version() {
  jj new main >/dev/null 2>&1
  sed -i -e '/^  @version /,+1d' -e 's/version: @version/version: "0.1.0"/' mix.exs
  ! grep -q '@version' mix.exs
  jj commit -m "refactor: write the version inline" >/dev/null 2>&1
  jj bookmark move main --to @- >/dev/null 2>&1
}

@test "releases a project with an inline version in mix.exs" {
  inline_version
  release 0.2.0
  [ "$status" -eq 0 ]
  [[ "$(main_file mix.exs)" == *'version: "0.2.0",'* ]]
}

@test "first release of a new project with an inline version" {
  remake_project --no-tag
  inline_version
  release 0.1.0 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"## [0.1.0]"* ]]
}
