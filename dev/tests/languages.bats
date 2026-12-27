#!/usr/bin/env bats
#
# Each language module's shell compiles and runs a program, and has its language server. The environment is cleared,
# so a tool the module forgot is missing here too instead of coming from the host.

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  FLAKE_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  cd "$BATS_TEST_TMPDIR"
}

in_shell() {
  run nix develop --ignore-environment --keep HOME "$FLAKE_ROOT#$1-test" --command bash -ec "$2"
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

@test "ocaml: compiles, runs, and has a language server and formatter" {
  echo '(lang dune 3.0)' > dune-project
  echo '(executable (name hello))' > dune
  echo 'let () = print_endline "hello from ocaml"' > hello.ml
  in_shell ocaml 'ocamllsp --version; ocamlformat --version; dune build ./hello.exe; ./_build/default/hello.exe'
  assert_success
  assert_line "hello from ocaml"
}
