#!/usr/bin/env bats
#
# Each language module's shell compiles and runs a program, and has its language server. The environment is cleared,
# so a tool the module forgot is missing here too instead of coming from the host.
# Stdin is /dev/null because bash sources ~/.bashrc when stdin is a socket, and that can replace the shell's PATH.

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  FLAKE_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  cd "$BATS_TEST_TMPDIR"
}

in_shell() {
  run nix develop --ignore-environment --keep HOME "$FLAKE_ROOT#$1-test" --command bash -ec "$2" < /dev/null
}

@test "haskell: compiles, runs, and has a language server" {
  echo 'main = putStrLn "hello from haskell"' > Main.hs
  in_shell haskell 'cabal --version; haskell-language-server-wrapper --version; ghc -v0 Main.hs; ./Main'
  assert_success
  assert_line "hello from haskell"
}

@test "scala: compiles and runs, with sbt" {
  echo 'println("hello from scala")' > hello.sc
  in_shell scala 'java --version; sbt --script-version; scala-cli run hello.sc'
  assert_success
  assert_line "hello from scala"
}

@test "rust: compiles and runs" {
  in_shell rust 'cargo init --vcs none --name hello; cargo run'
  assert_success
  assert_line "Hello, world!"
}

# $1 is an expression for the consumer's shell, given `pkgs` and `rust`, this repo's Rust shell.
in_rust_consumer() {
  run nix develop --ignore-environment --keep HOME --impure --expr "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      pkgs = f.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
      rust = f.devShells.\${builtins.currentSystem}.rust-test;
    in $1" --command bash -ec "$2" < /dev/null
}

@test "rust: a project keeps its own compiler" {
  in_rust_consumer 'pkgs.mkShellNoCC { inputsFrom = [ rust ]; packages = [ pkgs.clang ]; }' \
    'echo "CC=$CC"; echo "cc=$(cc --version | head -1)"'
  assert_success
  assert_line "CC=clang"
  assert_line --partial "cc=clang version"

  in_rust_consumer 'pkgs.mkShell.override { stdenv = pkgs.clangStdenv; } { inputsFrom = [ rust ]; }' \
    'echo "CC=$CC"; echo "cc=$(cc --version | head -1)"'
  assert_success
  assert_line "CC=clang"
  assert_line --partial "cc=clang version"
}

@test "ocaml: compiles, runs, and has a language server and formatter" {
  echo '(lang dune 3.0)' > dune-project
  echo '(executable (name hello))' > dune
  echo 'let () = print_endline "hello from ocaml"' > hello.ml
  in_shell ocaml 'ocamllsp --version; ocamlformat --version; dune build ./hello.exe; ./_build/default/hello.exe'
  assert_success
  assert_line "hello from ocaml"
}

# A consumer's shell: this repo's shells for the languages in $1, plus the ocamlPackages in $2.
in_combined_shell() {
  run nix develop --ignore-environment --keep HOME --impure --expr "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      system = builtins.currentSystem;
      pkgs = f.inputs.nixpkgs.legacyPackages.\${system};
    in pkgs.mkShellNoCC {
      inputsFrom = map (l: f.devShells.\${system}.\"\${l}-test\") [ $1 ];
      buildInputs = with pkgs.ocamlPackages; [ $2 ];
    }" --command bash -ec "$3" < /dev/null
}

@test "ocaml: dune finds a library the consumer adds" {
  echo '(lang dune 3.0)' > dune-project
  echo '(executable (name hello) (libraries yojson))' > dune
  echo 'let () = print_endline (Yojson.Safe.to_string (`String "found"))' > hello.ml
  in_combined_shell '"ocaml"' yojson 'dune build ./hello.exe; ./_build/default/hello.exe'
  assert_success
  assert_line '"found"'
}

# Delve compiles C with -O0, which the compiler wrapper's default hardening flags refuse.
@test "go beside ocaml: C still compiles the way delve compiles it" {
  echo 'module hello' > go.mod
  printf '%s\n' 'package main' '// int one(void) { return 1; }' 'import "C"' \
    'func main() { println(C.one()) }' > main.go
  in_combined_shell '"go" "ocaml"' "" 'export GOCACHE=$PWD/cache CGO_CFLAGS="-O0 -g"; go build -o hello .; ./hello'
  assert_success
  assert_line 1
}
