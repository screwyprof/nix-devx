# The one list of Claude settings, as shell exports. The wrapper runs it, so `claude` has them anywhere; the
# devShell hook runs it too, because the VS Code extension starts its own bundled claude, not the wrapper.
#
# SET-OR-NOT flags: any non-empty value, `0` included, turns them on, so "off" means leaving them out.
''
  export DISABLE_TELEMETRY=1
  export DISABLE_ERROR_REPORTING=1
  export DISABLE_AUTOUPDATER=1
  export DISABLE_UPDATES=1
  export DISABLE_INSTALLATION_CHECKS=1
  export CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY=1
  export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
  export CLAUDE_CODE_IDE_SKIP_AUTO_INSTALL=1
''
