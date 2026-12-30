#!/usr/bin/env bats
#
# The shared agents under modules/ai/agents/. The format: https://code.claude.com/docs/en/sub-agents

bats_require_minimum_version 1.5.0

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
}

# header <file> -> the lines between the two `---`
header() {
  awk 'NR == 1 { if ($0 != "---") exit; next } $0 == "---" { exit } { print }' "$1"
}

@test "every agent is named after its file and says when to use it" {
  files=("$ROOT"/modules/ai/agents/*.md)
  assert [ -f "${files[0]}" ]

  for file in "${files[@]}"; do
    run header "$file"
    assert_line "name: $(basename "$file" .md)"
    assert_line --regexp '^description: .*Use when '
  done
}

# Claude Code ignores a field it does not know without saying so.
@test "every header field is one that Claude Code reads" {
  known='name|description|tools|disallowedTools|model|permissionMode|maxTurns|autoCompactWindow|skills|mcpServers'
  known+='|hooks|memory|background|omitClaudeMd|effort|isolation|color|initialPrompt|experimental'

  for file in "$ROOT"/modules/ai/agents/*.md; do
    run awk 'NR > 1 && $0 == "---" { exit } NR > 1 && /^[^ #-]/ { sub(/:.*/, ""); print }' "$file"
    assert_line name
    for field in "${lines[@]}"; do
      assert_regex "$field" "^($known)$"
    done
  done
}

@test "an agent's memory has a scope that Claude Code knows" {
  run grep -hE '^memory:' "$ROOT"/modules/ai/agents/*.md
  assert_success
  for line in "${lines[@]}"; do
    assert_regex "$line" '^memory: (user|project|local)$'
  done
}

@test "a shared agent or skill names no project" {
  projects=()
  for dir in "$ROOT"/devbox/*/; do
    [ "$(basename "$dir")" = templates ] || projects+=("$(basename "$dir")")
  done
  assert_regex "${projects[*]}" 'devbox'

  run -1 grep -rnwiF "${projects[@]/#/-e}" "$ROOT/modules/ai/agents" "$ROOT/modules/ai/skills" --include='*.md'
}
