# Tests for mise-tasks/lxr/push (`jj push`). jj and mix are stubs that
# record their arguments; nothing is pushed anywhere.

setup() {
  root="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  push="$root/mise-tasks/lxr/push"
  repo="$BATS_TEST_TMPDIR/repo"
  calls="$BATS_TEST_TMPDIR/calls"
  bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$repo" "$bin"
  : >"$calls"
  export FAKE_ROOT="$repo" CALLS="$calls" MIX_STATUS=0

  cat >"$bin/jj" <<'SH'
#!/usr/bin/env bash
case "$1" in
  root) echo "$FAKE_ROOT" ;;
  log) echo "c0ffee" ;;
  *) echo "jj $*" >>"$CALLS" ;;
esac
SH
  cat >"$bin/mix" <<'SH'
#!/usr/bin/env bash
echo "mix $*" >>"$CALLS"
exit "$MIX_STATUS"
SH
  chmod +x "$bin/jj" "$bin/mix"
  export PATH="$bin:$PATH"
  cd "$repo"
}

@test "in a repo that isn't an LXR project it just pushes, passing the arguments on" {
  run "$push" --bookmark main --allow-new
  [ "$status" -eq 0 ]
  [ "$(cat "$calls")" = "jj git push --bookmark main --allow-new" ]
}

@test "in an LXR project it checks the commits to push, then pushes" {
  mkdir -p "$repo/deps/lxr"
  run "$push" --bookmark main
  [ "$status" -eq 0 ]
  [ "$(sed -n 1p "$calls")" = "mix lxr.commits -- c0ffee --not --remotes" ]
  [ "$(sed -n 2p "$calls")" = "jj git push --bookmark main" ]
}

@test "when the check fails it does not push" {
  mkdir -p "$repo/deps/lxr"
  export MIX_STATUS=1
  run "$push"
  [ "$status" -eq 1 ]
  [[ "$output" == *"jj describe -r"* ]]
  ! grep -q "jj git push" "$calls"
}

@test "it recognises LXR's own checkout" {
  mkdir -p "$repo/lib/mix/tasks"
  touch "$repo/lib/mix/tasks/lxr.commits.ex"
  run "$push"
  [ "$status" -eq 0 ]
  grep -q "mix lxr.commits" "$calls"
}

@test "it runs from the repository root" {
  mkdir -p "$repo/deps/lxr" "$repo/sub"
  cd "$repo/sub"
  run "$push"
  [ "$status" -eq 0 ]
  grep -q "mix lxr.commits" "$calls"
}

@test "it uses the gate's starting point from .check.exs" {
  mkdir -p "$repo/deps/lxr"
  cat >"$repo/.check.exs" <<'EXS'
[tools: [{:commits, "mix lxr.commits --since abc123"}]]
EXS
  run "$push"
  [ "$status" -eq 0 ]
  [ "$(sed -n 1p "$calls")" = "mix lxr.commits --since abc123 -- c0ffee --not --remotes" ]
}
