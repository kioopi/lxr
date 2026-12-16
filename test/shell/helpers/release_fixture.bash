# A throwaway mix project for testing priv/release: a colocated jj repo with
# a release tag, a commit after it, and a local bare repository as origin.
# Nothing touches the real repository, the real jj config or GitHub.

release_setup() {
  root="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  script="$root/priv/release"
  project="$BATS_TEST_TMPDIR/project"
  remote="$BATS_TEST_TMPDIR/remote.git"

  export JJ_CONFIG="$BATS_TEST_TMPDIR/jj.toml"
  cat >"$JJ_CONFIG" <<'EOF'
user.name = "test"
user.email = "test@example.com"
ui.paginate = "never"
EOF
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  # Never the real mise config: projects may define a release:check task.
  export MISE_GLOBAL_CONFIG_FILE="$BATS_TEST_TMPDIR/mise-global.toml"
  export MISE_TRUSTED_CONFIG_PATHS="$project"
}

# make_project [--no-tag]: without a tag, the project has never been
# released (and never pushed).
make_project() {
  mkdir -p "$project/lib"
  cd "$project"
  cat >mix.exs <<'EOF'
defmodule Fixture.MixProject do
  use Mix.Project

  @version "0.1.0"

  def project do
    [
      app: :fixture,
      version: @version,
      aliases: [ci: ["format --check-formatted"]]
    ]
  end
end
EOF
  echo '[inputs: ["{mix,.formatter}.exs", "lib/**/*.ex"]]' >.formatter.exs
  printf '/_build/\n/deps/\n' >.gitignore
  echo 'defmodule Fixture do
end' >lib/fixture.ex

  jj git init --colocate >/dev/null 2>&1
  git init -q --bare "$remote"
  jj git remote add origin "$remote"
  jj commit -m "feat: add a module" >/dev/null 2>&1
  jj bookmark set main -r @- >/dev/null 2>&1
  if [[ ${1:-} != --no-tag ]]; then
    jj tag set v0.1.0 -r main >/dev/null 2>&1
    jj git push --bookmark main >/dev/null 2>&1
  fi
  add_commit "fix: fix it" lib/fixture.ex 'defmodule Fixture do
  @moduledoc "Fixed."
end'
}

# add_commit <message> <file> <content>: a new commit on main.
add_commit() {
  jj new main >/dev/null 2>&1
  printf '%s\n' "$3" >"$2"
  jj commit -m "$1" >/dev/null 2>&1
  jj bookmark move main --to @- >/dev/null 2>&1
}

release() { run "$script" "$@"; }

mix_version() { sed -n 's/^  @version "\(.*\)"$/\1/p' "$project/mix.exs"; }
main_file() { jj file show -r main "$1"; }
op_id() { jj op log -n1 --no-graph -T 'id'; }
remote_refs() { git --git-dir="$remote" show-ref || true; }
tag_target() { jj log -r "tags(exact:\"$1\")" --no-graph -T 'change_id' 2>/dev/null; }

# A new project instead of the one setup made, for tests that need another
# starting point.
remake_project() {
  cd /
  rm -rf "$project" "$remote"
  make_project "$@"
}
