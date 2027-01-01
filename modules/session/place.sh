# place <files> <targets>: link the files a project brings into $HOME, and take away the links of files it dropped.
#
# A link is the project's if it points into a "-project-files" store directory. That makes a record of earlier runs
# unnecessary, which a cage could lose: it keeps some directories of a home over a restart and not others.
files=$1
targets=$2
failed=0

from_project() { [[ $(readlink "$1") == /nix/store/*-project-files/* ]]; }
# What home-manager placed before the project brought the file itself, and a cage kept.
from_home_manager() { [[ $(readlink "$1") == /nix/store/*-home-manager-files/* ]]; }

wanted=()
while read -r target; do
  # No systemd starts these for a native project.
  if [[ ${DEVBOX_SUBSTRATE:-} == native && $target == .config/systemd/* ]]; then continue; fi
  wanted+=("$target")
done < "$targets"

for dir in .vscode-server .vscode-server/data/Machine .claude/skills .claude/agents \
  .config/systemd/user .config/systemd/user/default.target.wants; do
  for link in "$HOME/$dir"/*; do
    if from_project "$link" && [[ " ${wanted[*]} " != *" ${link#"$HOME"/} "* ]]; then
      rm -f "$link" || failed=1
    fi
  done
done

for target in "${wanted[@]}"; do
  link=$HOME/$target
  if [[ $(readlink "$link") == "$files/$target" ]]; then continue; fi
  if [[ -e $link || -L $link ]] && ! from_project "$link" && ! from_home_manager "$link"; then
    echo "session: $target is not this project's, so it stays" >&2
    continue
  fi
  # Renamed into place, so that a shell starting at the same moment never finds it missing. Hidden, so that the loop
  # above, in that shell, does not take it for a dropped file.
  new=$(dirname "$link")/.new.$$
  if ! { mkdir -p "$(dirname "$link")" && ln -s "$files/$target" "$new" && mv -fT "$new" "$link"; }; then failed=1; fi
done

exit "$failed"
