#!/usr/bin/env bats
#
# The shared agent skills under skills/. The format: https://agentskills.io/specification

bats_require_minimum_version 1.5.0

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  SKILLS="$(cd "$BATS_TEST_DIRNAME/../../skills" && pwd)"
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
    run field "$skill" description
    assert_output --partial 'Use when '
    assert [ "${#output}" -le 1024 ]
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
