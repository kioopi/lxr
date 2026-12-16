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
