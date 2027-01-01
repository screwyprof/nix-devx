#!/usr/bin/env bats
#
# What a project's shell puts into the home devbox gives it (modules/session). The hook runs here with a home of its own
# and the variable devbox sets; tests that need a real cage are not here.

bats_require_minimum_version 1.5.0

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  PROJECT_HOME="$BATS_TEST_TMPDIR/home"
  mkdir "$PROJECT_HOME"
}

# hook <perSystem config> [<flake modules>] -> the path of a file with the shell hook of a project with this config.
# Small stand-ins for the extensions: the real ones are vscode.bats' business, and a download.
hook() {
  nix build --no-link --print-out-paths --impure --expr "
    let
      f = builtins.getFlake \"git+file://$ROOT\";
      system = builtins.currentSystem;
      out = f.inputs.flake-parts.lib.mkFlake { inputs = f.inputs // { self = f; }; } {
        systems = [ system ];
        imports = with f.flakeModules; [ session ${2-ai-claude editors-vscode languages-go languages-rust} ];
        perSystem = { config, pkgs, lib, ... }: let
          extension = name: pkgs.runCommand name { } ''mkdir -p \$out/share/vscode/extensions/\${name}'' // {
            vscodeExtUniqueId = name; vscodeExtPublisher = \"test\"; version = \"1\";
          };
        in {
          _module.args.pkgs = import f.inputs.nixpkgs { inherit system; config.allowUnfree = true; };
          packages.hook = pkgs.writeText \"hook\" config.session.devShell.shellHook;
          imports = [ ($1) ];
        };
      };
    in out.packages.\${system}.hook"
}

# The smallest editor: no extension that comes by itself.
BARE='editors.vscode.direnv.enable = false; editors.vscode.errorlens.enable = false;'

# start <hook> [<variable=value>...]: what devbox does when it starts the project.
start() {
  local hook=$1
  shift
  env -i HOME="$PROJECT_HOME" PATH=/nowhere "$@" "$BASH" -euc 'DEVBOX_SESSION_START=1; . "$1"; echo "shell goes on"' - "$hook"
}

in_home() { (cd "$PROJECT_HOME" && find . ! -type d | sort); }

@test "the project's extensions, settings, skills and agents are in the home" {
  hook=$(hook "{ $BARE languages.rust.enable = true; ai.claude.enable = true; ai.skills.audit.enable = false;
    editors.vscode.extensions = [ (extension \"test.mine\") ]; }")
  run --separate-stderr start "$hook"
  assert_success
  assert_equal "$stderr" ""

  run in_home
  assert_output "./.claude/agents/reviewer.md
./.claude/skills/glazkov
./.claude/skills/rust-review
./.claude/skills/writing-docs
./.vscode-server/data/Machine/settings.json
./.vscode-server/extensions"
  assert [ -f "$PROJECT_HOME/.claude/skills/rust-review/SKILL.md" ]
  assert [ -d "$PROJECT_HOME/.vscode-server/extensions/test.mine" ]
  assert [ -f "$PROJECT_HOME/.vscode-server/extensions/extensions.json" ]
}

@test "a project overrides one setting of a language and keeps the others" {
  hook=$(hook "{ $BARE languages.rust.enable = true;
    editors.vscode.settings = { \"rust-analyzer.check.command\" = \"check\"; \"editor.fontSize\" = 16; }; }")
  start "$hook"
  run jq -Sc . "$PROJECT_HOME/.vscode-server/data/Machine/settings.json"
  assert_output '{"[rust]":{"editor.defaultFormatter":"rust-lang.rust-analyzer"},"editor.fontSize":16,"rust-analyzer.check.command":"check","rust-analyzer.server.path":"rust-analyzer"}'
}

@test "nothing is placed unless devbox starts the shell" {
  hook=$(hook "{ $BARE ai.claude.enable = true; }")
  run env -i HOME="$PROJECT_HOME" PATH=/nowhere DEVBOX_SESSION=other "$BASH" -euc '. "$1"; echo "shell goes on"' - "$hook"
  assert_success
  assert_output "shell goes on"
  run in_home
  assert_output ""
}

@test "what the project drops leaves the home, and nothing else does" {
  start "$(hook "{ $BARE ai.claude.enable = true; editors.vscode.settings.a = 1;
    processes.one.exec = \"true\"; processes.two.exec = \"true\"; }")"
  ln -s /nix/store/some-other-thing "$PROJECT_HOME/.claude/skills/by-hand"
  mkdir "$PROJECT_HOME/.claude/skills/own" "$PROJECT_HOME/.vscode-server/data/logs"
  echo mine > "$PROJECT_HOME/.claude/skills/own/SKILL.md"

  start "$(hook "{ $BARE ai.claude.enable = true; ai.skills.audit.enable = false; ai.agents.reviewer.enable = false;
    processes.two.exec = \"true\"; }")"
  run in_home
  assert_output "./.claude/skills/by-hand
./.claude/skills/glazkov
./.claude/skills/own/SKILL.md
./.claude/skills/writing-docs
./.config/systemd/user/default.target.wants/two.service
./.config/systemd/user/two.service
./.vscode-server/extensions"
}

@test "a changed project replaces its own links" {
  start "$(hook "{ $BARE editors.vscode.settings.a = 1; }")"
  start "$(hook "{ $BARE editors.vscode.settings.a = 2; }")"
  run cat "$PROJECT_HOME/.vscode-server/data/Machine/settings.json"
  assert_output '{"a":2}'
}

@test "what somebody else put there stays, and the shell says so" {
  mkdir -p "$PROJECT_HOME/.vscode-server/data/Machine" "$PROJECT_HOME/.claude/skills/glazkov" "$PROJECT_HOME/.claude/agents"
  echo '{"mine":true}' > "$PROJECT_HOME/.vscode-server/data/Machine/settings.json"
  ln -s /nowhere "$PROJECT_HOME/.claude/agents/reviewer.md"
  hook=$(hook "{ $BARE ai.claude.enable = true; editors.vscode.settings.a = 1; }")

  run --separate-stderr start "$hook"
  assert_success
  assert_line "shell goes on"
  for kept in .vscode-server/data/Machine/settings.json .claude/skills/glazkov .claude/agents/reviewer.md; do
    [[ "$stderr" == *"$kept is not this project's, so it stays"* ]] || fail "no message for $kept in: $stderr"
  done
  assert_equal "$(cat "$PROJECT_HOME/.vscode-server/data/Machine/settings.json")" '{"mine":true}'
  assert_equal "$(readlink "$PROJECT_HOME/.claude/agents/reviewer.md")" /nowhere
  assert [ ! -L "$PROJECT_HOME/.claude/skills/glazkov" ]
  assert [ -L "$PROJECT_HOME/.claude/skills/audit" ]
}

# A cage keeps ~/.claude, so a skill that home-manager placed is still there when the project starts to bring it itself.
@test "a link from home-manager is replaced" {
  mkdir -p "$PROJECT_HOME/.claude/skills"
  ln -s /nix/store/5nx81j2k7kqhvpksjmz6i3rf7x6dxii4-home-manager-files/.claude/skills/audit "$PROJECT_HOME/.claude/skills/audit"
  run --separate-stderr start "$(hook "{ $BARE ai.claude.enable = true; }")"
  assert_success
  assert_equal "$stderr" ""
  assert [ -f "$PROJECT_HOME/.claude/skills/audit/SKILL.md" ]
}

# VS Code opens several connections at once, and a native project runs the hook in each.
@test "several shells may start at the same moment" {
  old=$(hook "{ $BARE ai.claude.enable = true; editors.vscode.settings.a = 1; }")
  new=$(hook "{ $BARE ai.claude.enable = true; editors.vscode.settings.a = 2; ai.skills.audit.enable = false; }")
  for _ in {1..12}; do
    start "$old" > /dev/null
    for _ in {1..30}; do start "$new" >> "$BATS_TEST_TMPDIR/out" 2>&1 & done
    wait
  done
  run sort -u "$BATS_TEST_TMPDIR/out"
  assert_output "shell goes on"
  run in_home
  assert_output "./.claude/agents/reviewer.md
./.claude/skills/glazkov
./.claude/skills/writing-docs
./.vscode-server/data/Machine/settings.json
./.vscode-server/extensions"
}

@test "a home that cannot be written to does not stop the shell" {
  hook=$(hook "{ $BARE ai.claude.enable = true; }")
  rmdir "$PROJECT_HOME" && touch "$PROJECT_HOME"
  run --separate-stderr start "$hook"
  assert_success
  assert_line "shell goes on"
  [[ "$stderr" == *"session: not everything this project brings is in the home"* ]] || fail "stderr: $stderr"
}

# unit <key> <process>: the values of a key in a process' unit.
unit() { sed -n "s|^$1=||p" "$PROJECT_HOME/.config/systemd/user/$2.service"; }

@test "a process is a service that starts with the cage and restarts after a crash" {
  start "$(hook '{ processes.web = { exec = "echo \"from $(hello)\""; path = [ pkgs.hello ]; }; }' "")"
  run in_home
  assert_output "./.config/systemd/user/default.target.wants/web.service
./.config/systemd/user/web.service"
  assert_equal "$(unit Restart web)" on-failure
  assert_equal "$(unit After web)" ""
  run env -i "$(unit Environment web | tr -d '"')" "$(unit ExecStart web)"
  assert_output "from Hello, world!"
}

@test "a process can wait for another and change how systemd runs it" {
  start "$(hook '{ processes.db.exec = "true"; processes.web = { exec = "true"; after = [ "db" ];
    serviceConfig = { Restart = "always"; ExecStartPre = [ "/a" "/b" ]; }; }; }' "")"
  assert_equal "$(unit After web)" db.service
  assert_equal "$(unit Wants web)" db.service
  assert_equal "$(unit Restart web)" always
  assert_equal "$(unit ExecStartPre web)" "/a
/b"
}

@test "waiting for a process that does not exist is refused" {
  run hook '{ processes.web = { exec = "true"; after = [ "bd" ]; }; }' ""
  assert_failure
  assert_output --partial 'processes.web.after'
}

@test "a native project says that its processes do not start" {
  hook=$(hook '{ processes.web.exec = "true"; }' "")
  run --separate-stderr start "$hook" DEVBOX_SUBSTRATE=native
  assert_success
  assert_equal "$stderr" "session: processes start only in a cage, so this project's do not run: web"
  run in_home
  assert_output ""
}
