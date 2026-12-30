#!/usr/bin/env bats
#
# The shared agent skills under modules/ai/skills/. The format: https://agentskills.io/specification

bats_require_minimum_version 1.5.0

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  SKILLS="$(cd "$BATS_TEST_DIRNAME/../../modules/ai/skills" && pwd)"
}

# field <skill> <key> -> the value of a one-line field in the skill's header
field() {
  awk -v key="$2: " '
    NR == 1 { if ($0 != "---") exit; next }
    $0 == "---" { exit }
    index($0, key) == 1 { print substr($0, length(key) + 1) }
  ' "$SKILLS/$1/SKILL.md"
}

@test "every skill is named after its directory and says when to use it" {
  names=("$SKILLS"/*/)
  assert [ -d "${names[0]}" ]

  for dir in "${names[@]}"; do
    skill="$(basename "$dir")"
    run field "$skill" name
    assert_output "$skill"
    assert_regex "$skill" '^[a-z0-9]+(-[a-z0-9]+)*$'
    assert [ "${#skill}" -le 64 ]
    run field "$skill" description
    assert_output --partial 'Use when '
    assert [ "${#output}" -le 1024 ]
  done
}

# Claude Code ignores a field it does not know without saying so. Its fields: https://code.claude.com/docs/en/skills
@test "every header field is one that something reads" {
  standard='name|description|license|compatibility|metadata|allowed-tools'
  claude='when_to_use|argument-hint|arguments|disable-model-invocation|user-invocable|disallowed-tools'
  claude+='|model|effort|context|agent|background|hooks|paths|shell'

  for file in "$SKILLS"/*/SKILL.md; do
    # Indented lines and list items belong to the field above them.
    run awk 'NR > 1 && $0 == "---" { exit } NR > 1 && /^[^ #-]/ { sub(/:.*/, ""); print }' "$file"
    assert_line name
    for field in "${lines[@]}"; do
      assert_regex "$field" "^($standard|$claude)$"
    done
  done
}

@test "every file a skill refers to is in the skill" {
  run grep -rhoE --include=SKILL.md '`references/[^` ]+`' "$SKILLS"
  assert_success

  for dir in "$SKILLS"/*/; do
    while read -r file; do
      assert [ -f "$dir/$file" ]
    done < <(grep -oE '`references/[^` ]+`' "$dir/SKILL.md" | tr -d '`')
  done
}

@test "every rule rust-review names is in Microsoft's guidelines" {
  rules="$(grep -oE '\bM-[A-Z]+(-[A-Z]+)*' "$SKILLS/rust-review/SKILL.md" | sort -u)"
  assert [ -n "$rules" ]

  while read -r rule; do
    run grep -cF "{ #$rule }" "$SKILLS/rust-review/references/ms-guidelines.txt"
    assert_output 1
  done <<< "$rules"
}

@test "a command that updates a skill's file writes to the file that is there" {
  run grep -rhoP --include=SKILL.md 'curl .*-o \K\S+' "$SKILLS"
  assert_success

  for file in "${lines[@]}"; do
    assert [ -f "$SKILLS/../../../$file" ]
  done
}
