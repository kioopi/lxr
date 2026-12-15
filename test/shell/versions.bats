# Tests for mise-tasks/lxr/versions (mise run lxr:versions).

setup() {
  root="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  script="$root/mise-tasks/lxr/versions"
  export LXR_ERLANG_VERSIONS_FILE="$BATS_TEST_DIRNAME/fixtures/erlang-versions.txt"
  export LXR_ELIXIR_VERSIONS_FILE="$BATS_TEST_DIRNAME/fixtures/elixir-versions.txt"
}

# Runs the script the way mise would, with usage_* variables for the flags.
versions() {
  run env usage_elixir="$1" usage_erlang="$2" "$script"
}

@test "latest picks the newest stable Erlang and a matching Elixir" {
  versions latest latest
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'elixir=1.20.5-otp-29\nerlang=29.2')" ]
}

@test "an Erlang prefix picks the newest release in that series" {
  versions latest 28
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'elixir=1.20.5-otp-28\nerlang=28.3.2')" ]
}

@test "an Elixir version without OTP suffix gets the Erlang major" {
  versions 1.20.3 latest
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'elixir=1.20.3-otp-29\nerlang=29.2')" ]
}

@test "a prefix does not match a longer number (1.2 is not 1.20)" {
  versions 1.2 latest
  [ "$status" -eq 1 ]
}

@test "an explicit OTP suffix must match the Erlang major" {
  versions 1.20.4-otp-28 latest
  [ "$status" -eq 1 ]
  [[ "$output" == *"otp-28"*"29.2"* ]]
}

@test "an explicit OTP suffix that matches is accepted" {
  versions 1.20.4-otp-28 28
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'elixir=1.20.4-otp-28\nerlang=28.3.2')" ]
}

@test "release candidates are only picked when asked for" {
  versions 1.21.0-rc.0 latest
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'elixir=1.21.0-rc.0-otp-29\nerlang=29.2')" ]
}

@test "an unknown version fails with a message naming it" {
  versions 9.9 latest
  [ "$status" -eq 1 ]
  [[ "$output" == *"9.9"* ]]
}

@test "an Erlang major without Elixir builds fails with a message" {
  versions latest 30.0-rc1
  [ "$status" -eq 1 ]
  [[ "$output" == *"OTP 30"* ]]
}
