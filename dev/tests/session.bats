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
# SYSTEM: for another system, and then only whether it evaluates.
# Small stand-ins for the extensions: the real ones are vscode.bats' business, and a download.
hook() {
  local do=(build --no-link --print-out-paths)
  if [ -n "${SYSTEM:-}" ]; then do=(eval); fi
  nix "${do[@]}" --impure --expr "
    let
      f = builtins.getFlake \"git+file://$ROOT\";
      system = let other = builtins.getEnv \"SYSTEM\"; in if other == \"\" then builtins.currentSystem else other;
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
# Its input is /dev/null because bash sources a bashrc when that is a socket.
start() {
  local hook=$1
  shift
  env -i HOME="$PROJECT_HOME" PATH=/nowhere "$@" "$BASH" -euc 'DEVBOX_SESSION_START=1; . "$1"; echo "shell goes on"' - "$hook" < /dev/null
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
  run env -i HOME="$PROJECT_HOME" PATH=/nowhere DEVBOX_SESSION=other "$BASH" -euc '. "$1"; echo "shell goes on"' - "$hook" < /dev/null
  assert_success
  assert_output "shell goes on"
  run in_home
  assert_output ""
}

@test "another project's shell, opened inside this one, changes nothing here" {
  mine=$(hook "{ $BARE editors.vscode.settings.a = 1; }")
  other=$(hook "{ $BARE editors.vscode.settings.a = 2; }")
  run env -i HOME="$PROJECT_HOME" PATH=/nowhere DEVBOX_SESSION_START=1 "$BASH" -euc '. "$1"; "$BASH" -euc ". $2"' \
    - "$mine" "$other" < /dev/null
  assert_success
  run cat "$PROJECT_HOME/.vscode-server/data/Machine/settings.json"
  assert_output '{"a":1}'
}

@test "what a killed shell left half done is cleaned up, and a running one's work is not" {
  hook=$(hook "{ $BARE ai.claude.enable = true; }")
  start "$hook"
  true & dead=$!
  wait "$dead"
  for pid in "$dead" "$$"; do
    ln -s "$(readlink "$PROJECT_HOME/.claude/skills/audit")" "$PROJECT_HOME/.claude/skills/.new.$pid"
  done
  echo mine > "$PROJECT_HOME/.claude/skills/.new.notes"
  start "$hook"
  assert [ ! -L "$PROJECT_HOME/.claude/skills/.new.$dead" ]
  assert [ -L "$PROJECT_HOME/.claude/skills/.new.$$" ]
  assert [ -f "$PROJECT_HOME/.claude/skills/.new.notes" ]
}

@test "what the project drops leaves the home, and nothing else does" {
  start "$(hook "{ $BARE ai.claude.enable = true; editors.vscode.settings.a = 1; }")"
  ln -s /nix/store/some-other-thing "$PROJECT_HOME/.claude/skills/by-hand"
  mkdir "$PROJECT_HOME/.claude/skills/own" "$PROJECT_HOME/.vscode-server/data/logs"
  echo mine > "$PROJECT_HOME/.claude/skills/own/SKILL.md"

  start "$(hook "{ $BARE ai.claude.enable = true; ai.skills.audit.enable = false; ai.agents.reviewer.enable = false; }")"
  run in_home
  assert_output "./.claude/skills/by-hand
./.claude/skills/glazkov
./.claude/skills/own/SKILL.md
./.claude/skills/writing-docs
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

@test "a project with neither an editor nor Claude brings nothing, and takes back what it brought" {
  start "$(hook "{ $BARE ai.claude.enable = true; editors.vscode.settings.a = 1; }")"
  run in_home
  assert_line ./.vscode-server/extensions

  run --separate-stderr start "$(hook "{ languages.rust.enable = true; }" languages-rust)"
  assert_success
  assert_equal "$stderr" ""
  run in_home
  assert_output ""
}

# unit <key> <service>: the values of a key in a service's unit.
unit() { sed -n "s|^$1=||p" "$PROJECT_HOME/.config/systemd/user/$2.service"; }

@test "a service starts with the cage and restarts after a crash" {
  start "$(hook '{ session.services.web = { script = "echo \"from $(hello | tr H h)\""; path = [ pkgs.hello ]; }; }' "")"
  run in_home
  assert_output "./.config/systemd/user/default.target.wants/web.service
./.config/systemd/user/web.service"
  assert_equal "$(unit Restart web)" on-failure
  assert_equal "$(unit RestartSec web)" 5
  assert_equal "$(unit WorkingDirectory web)" %h
  run env -i "$(unit Environment web | tr -d '"' | grep ^PATH=)" $(unit ExecStart web)
  assert_output "from hello, world!"
}

# systemd takes the name of a unit from the file a link ends at.
@test "the file behind a service has the service's name" {
  start "$(hook '{ session.services.web.script = "true"; }' "")"
  for link in web.service default.target.wants/web.service; do
    assert_equal "$(basename "$(readlink -f "$PROJECT_HOME/.config/systemd/user/$link")")" web.service
  done
}

@test "a service can change how systemd runs it" {
  start "$(hook '{ session.services.web = { script = "true"; after = [ "db.service" ]; wantedBy = [ "x.target" ];
    serviceConfig = { Restart = "always"; RestartSec = "9s"; WorkingDirectory = "/workspace"; }; }; }' "")"
  assert_equal "$(unit After web)" db.service
  assert_equal "$(unit Restart web)" always
  assert_equal "$(unit RestartSec web)" 9s
  assert_equal "$(unit WorkingDirectory web)" /workspace
  run in_home
  assert_output "./.config/systemd/user/web.service
./.config/systemd/user/x.target.wants/web.service"
}

@test "a service with a schedule is started by its timer and not with the cage" {
  start "$(hook '{ session.services.backup = { script = "true"; startAt = "daily"; }; }' "")"
  run in_home
  assert_output "./.config/systemd/user/backup.service
./.config/systemd/user/backup.timer
./.config/systemd/user/timers.target.wants/backup.timer"
  assert_equal "$(sed -n 's/^OnCalendar=//p' "$PROJECT_HOME/.config/systemd/user/backup.timer")" daily
}

@test "what needs a service, and its other names, come and go with it" {
  start "$(hook '{ session.services.db = { script = "true"; wantedBy = [ ]; requiredBy = [ "web.service" ];
    upheldBy = [ "x.target" ]; aliases = [ "database.service" ]; }; }' "")"
  run in_home
  assert_output "./.config/systemd/user/database.service
./.config/systemd/user/db.service
./.config/systemd/user/web.service.requires/db.service
./.config/systemd/user/x.target.upholds/db.service"
  start "$(hook '{ }' "")"
  run in_home
  assert_output ""
}

@test "a service systemd would refuse is an error when the shell is built" {
  run hook '{ session.services.web = { script = "true"; serviceConfig = { Type = "oneshot"; Restart = "always"; }; }; }' ""
  assert_failure
  assert_output --partial "isn't allowed for Type=oneshot services"
  assert_output --partial "session.services.web: systemd complains about this unit"
  run hook '{ session.services.web = { script = "true"; serviceConfig.Restrt = "always"; }; }' ""
  assert_failure
  assert_output --partial "Unknown key 'Restrt'"
  run hook '{ session.services.web = { script = "true"; startAt = "dayly"; }; }' ""
  assert_failure
  assert_output --partial "dayly"
  run hook '{ session.services.web.serviceConfig.ExecStart = "${pkgs.hello}/bin/helo"; }' ""
  assert_failure
  assert_output --partial "/bin/helo is not executable"
}

@test "a service may run a program that only the cage has, or be off" {
  run hook '{ session.services = { web.serviceConfig.ExecStart = "/workspace/bin/web"; off.enable = false; }; }' ""
  assert_success
}

@test "a service name systemd or a shell could misread is refused" {
  for name in 'my web' 'a$(id)' 'w@' ""; do
    run hook "{ session.services.\"$name\".script = \"true\"; }" ""
    assert_failure
    assert_output --partial "a name has only letters, digits, and the characters _ . -"
  done
}

@test "a project with a service still has its shell on a Mac" {
  SYSTEM=aarch64-darwin run hook '{ session.services.web.script = "true"; }' ""
  assert_success
}

@test "a dropped service is gone after the next start" {
  start "$(hook '{ session.services = { db.script = "true"; web = { script = "true"; wantedBy = [ "x.target" ]; }; }; }' "")"
  start "$(hook '{ session.services.db.script = "true"; }' "")"
  run in_home
  assert_output "./.config/systemd/user/db.service
./.config/systemd/user/default.target.wants/db.service"
}

@test "a native project, and no other, says that its services do not start" {
  hook=$(hook '{ session.services.web.script = "true"; }' "")
  run --separate-stderr start "$hook" DEVBOX_SUBSTRATE=native
  assert_success
  assert_equal "$stderr" "session: services start only in a cage, so this project's do not run: web"
  run --separate-stderr start "$hook"
  assert_success
  assert_equal "$stderr" ""
}
