# place <files> <targets>: link the files a project brings into $HOME, and take away the links of files it dropped.
#
# A link is the project's if it points into a "-project-files" store directory. That makes a record of earlier runs
# unnecessary, which a cage could lose: it keeps some directories of a home over a restart and not others.
files=$1
targets=$2
failed=0
mapfile -t wanted < "$targets"

from_project() { [[ $(readlink "$1") == /nix/store/*-project-files/* ]]; }
# What home-manager placed before the project brought the file itself, and a cage kept.
from_home_manager() { [[ $(readlink "$1") == /nix/store/*-home-manager-files/* ]]; }

for dir in "$HOME"/{.vscode-server,.vscode-server/data/Machine,.claude/skills,.claude/agents} \
  "$HOME"/.config/systemd/user{,/*.wants,/*.requires,/*.upholds}; do
  for link in "$dir"/*; do
    if from_project "$link" && [[ " ${wanted[*]} " != *" ${link#"$HOME"/} "* ]]; then
      rm -f "$link" || failed=1
    fi
  done
  # Left by a shell that was killed halfway, see below.
  for new in "$dir"/.new.*; do
    if from_project "$new" && ! kill -0 "${new##*.}" 2> /dev/null; then
      rm -f "$new" || failed=1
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
  if ! { mkdir -p "$(dirname "$link")" && ln -sfn "$files/$target" "$new" && mv -fT "$new" "$link"; }; then failed=1; fi
done

exit "$failed"
