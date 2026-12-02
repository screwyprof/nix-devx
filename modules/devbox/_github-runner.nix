# A self-hosted GitHub Actions runner as a home-manager `systemd.user` service, for a devbox cage's session
# flake. Exposed as `lib.githubRunnerHomeModule` (see `flake-modules.nix`); the `devbox/ci-*` session flakes
# are its consumers.
#
# `name` and `labels` are arguments because two runners on one repo must not share labels: a job is routed
# by label, and a runner that executes `pull_request` code must never pick up a job that holds a secret.
{
  pkgs,
  url,
  name,
  labels,
}:
let
  runner = pkgs.github-runner;

  # `RUNNER_ROOT` is the ONLY thing that decides where runner state lands; a WorkingDirectory is
  # not. nixpkgs wraps every entrypoint with `cd '<store path>'`, discarding any cd the caller
  # did — so setting a working directory is silently wrong in the worst way: `config.sh` still
  # REGISTERS into `$HOME/.github-runner`, and the next start finds neither `.runner` nor a
  # token. Measured, not guessed.
  #
  # `.local/share/github-runner` must be in the project's `persist` set, so `.runner` and
  # `.credentials` survive `down`+`up` and registration stays one-time.
  runnerRoot = "%h/.local/share/github-runner";

  # The staged path for a REFERENCED secret: `0440 root:dev`, in-cage, written by `up`.
  # Wiring is `devbox secret ref <project> GH_RUNNER_REGISTRATION_TOKEN` — see the consumer's README.
  tokenFile = "/run/devbox/secrets/GH_RUNNER_REGISTRATION_TOKEN";

  # A systemd USER unit inherits NO usable PATH, and this list is not decoration. PAM
  # `systemd-user` is deliberately excluded from devbox's session-env injection — that would hand
  # every user unit an agent-authored PATH — so nothing here comes for free.
  #
  # `grep` is load-bearing: `config.sh` shells out to `grep` and `ldd` for its libicu check, and
  # without it registration dies with `Libicu's dependencies is missing`, which names the wrong
  # cause. It works by hand ONLY because a login shell has a full PATH — which is exactly what
  # makes this class of bug survive manual testing.
  unitPath = pkgs.lib.makeBinPath [
    runner
    pkgs.bashInteractive
    pkgs.coreutils
    pkgs.gnugrep
    pkgs.gnused
    pkgs.gawk
    pkgs.findutils
    pkgs.which
    pkgs.gnutar
    pkgs.gzip
    pkgs.curl
    pkgs.git
    pkgs.nix
    pkgs.cachix
    pkgs.glibc.bin
  ];

  # THE UPSTREAM TARBALL CANNOT RUN HERE. `actions-runner-linux-arm64.tar.gz` downloads fine and
  # then dies: its scripts are `#!/bin/bash` (a cage has `/bin/sh` only) and its bundled .NET
  # wants FHS libs (`libstdc++.so.6 => not found`). `pkgs.github-runner` is the only thing that
  # executes. Measured, devbox#445.
  #
  # `--disableupdate` is NOT optional: a nix-built runner cannot rewrite its own store path, so
  # self-update breaks it back into the tarball's failure. The version is pinned by `nixpkgs`,
  # and GitHub deprecates on its own schedule — bump the input when that bites.
  configure = pkgs.writeShellScript "ci-runner-configure" ''
    set -euo pipefail
    cd "$RUNNER_ROOT"

    # Registration is ONE-TIME. `.runner` is what `config.sh` writes on success, so its presence
    # is the idempotence check — and why no credential is needed on an ordinary restart.
    if [ -e .runner ]; then
      echo "already registered; re-authenticating from .credentials"
      exit 0
    fi

    if [ ! -s ${tokenFile} ]; then
      echo "not registered, and no token at ${tokenFile}." >&2
      echo "Mint one (~1h TTL) and stage it — see this flake's README." >&2
      exit 1
    fi

    # --no-default-labels: without it the runner ALSO claims `self-hosted`, `Linux` and `ARM64`,
    # so ANY workflow saying `runs-on: self-hosted` lands here. Measured, devbox#445.
    #
    # A `503 github-launch service unavailable` here is GITHUB's, not this cage's: config.sh
    # retries with backoff and looks like a hang. Check githubstatus.com before debugging.
    ${runner}/bin/config.sh \
      --url ${url} \
      --token "$(cat ${tokenFile})" \
      --name ${name} \
      --labels ${pkgs.lib.concatStringsSep "," labels} \
      --no-default-labels \
      --disableupdate \
      --unattended \
      --replace \
      --work "$RUNNER_ROOT/_work"
  '';
in
{
  systemd.user.services.github-runner = {
    Unit = {
      Description = "GitHub Actions runner (caged)";
      After = [ "network-online.target" ];
      Wants = [ "network-online.target" ];
    };

    Service = {
      Environment = [
        "RUNNER_ROOT=${runnerRoot}"
        "PATH=${unitPath}"
      ];
      ExecStartPre = [
        "${pkgs.coreutils}/bin/mkdir -p ${runnerRoot}"
        # `_work` is job scratch, never state: wiping it per start is what keeps one job's
        # checkout, build output and stray dotfiles from being visible to the next. It is
        # per START, not per job — jobs within one service lifetime still share it, which is
        # why a PR job and a key-bearing job must not share a runner (devbox#445).
        "${pkgs.coreutils}/bin/rm -rf ${runnerRoot}/_work"
        "${configure}"
      ];
      # `--disableupdate` is NOT accepted here — `run` rejects it with "Unrecognized
      # command-line input arguments". It is a `config.sh` option, recorded as
      # `disableUpdate` in `.runner` at registration.
      ExecStart = "${runner}/bin/Runner.Listener run --startuptype service";
      WorkingDirectory = runnerRoot;
      Restart = "always";
      RestartSec = "5s";
    };

    Install.WantedBy = [ "default.target" ];
  };
}
