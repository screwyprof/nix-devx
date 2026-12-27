#!/usr/bin/env bash
# Compare the vetted VS Code catalog with the marketplace: problems with what is listed, and newer releases to vet.
# Usage: dev/vscode-catalog.sh [catalog.json] [saved marketplace response.json]
set -euo pipefail

catalog="${1:-$(dirname "${BASH_SOURCE[0]}")/../modules/editors/vscode-catalog.json}"
min_age_days=14

if [ -n "${2:-}" ]; then
  response="$(cat "$2")"
else
  # Flags: every version, with its properties (pre-release or not).
  response="$(jq '{ flags: 19, filters: [ { pageSize: 1000, criteria: [ keys[] | { filterType: 7, value: . } ] } ] }' \
    "$catalog" |
    curl -fsS -X POST --data @- \
      -H 'Content-Type: application/json' -H 'Accept: application/json;api-version=7.2-preview.1' \
      https://marketplace.visualstudio.com/_apis/public/gallery/extensionquery)"
fi

jq -e '.results[0].extensions' <<< "$response" > /dev/null || {
  echo "unexpected answer from the marketplace" >&2
  exit 1
}

# shellcheck disable=SC2016
report="$(jq -r --slurpfile catalog "$catalog" --argjson min "$min_age_days" '
  def age: (now - (.lastUpdated | sub("\\.[0-9]+"; "") | fromdateiso8601)) / 86400;
  def stable: [ .properties[]? | select(.key == "Microsoft.VisualStudio.Code.PreRelease" and .value == "true") ] == [];
  (.results[0].extensions
    | map({ key: "\(.publisher.publisherName).\(.extensionName)" | ascii_downcase, value: . }) | from_entries) as $live
  | $catalog[0] | to_entries[] | .key as $id | .value as $e
  | $live[$id] as $x
  # One build per platform, or a single one for all.
  | [ $x.versions[]? | select(.version == $e.version) ] as $builds
  | ($builds | max_by(.lastUpdated)) as $v
  | (if $x == null then "PROBLEM not on the marketplace"
     else
       ( if $v == null then "PROBLEM this version is not on the marketplace"
         else
           ( select($e.released != $v.lastUpdated[:10])
             | "PROBLEM released \($v.lastUpdated[:10]), listed as \($e.released)" ),
           ( select($v | stable | not) | "PROBLEM this version is a pre-release" ),
           ( [ $builds[] | .targetPlatform // "universal" ] as $have
             | select($have | index("universal") | not)
             | ("linux-arm64", "linux-x64", "darwin-arm64") | select(. as $p | $have | index($p) | not)
             | "PROBLEM no build for \(.)" ),
           ( select(($v | age) < $min and ($e.early.version | . != "*" and . != $e.version))
             | "PROBLEM released less than \($min) days ago" )
         end ),
       ( (if $x.publisher.isDomainVerified then $x.publisher.domain else null end) as $d
         | select($d != $e.publisherDomain)
         | "PROBLEM publisher domain is \($d // "unverified"), listed as \($e.publisherDomain // "unverified")" ),
       ( [ $x.versions[] | select(stable and age >= $min) ][0]
         | select(. != null and $v != null and .lastUpdated > $v.lastUpdated and .version != $e.version)
         | "\(.version) is available" )
     end)
  | "\($id) \($e.version): \(.)" | gsub("[[:cntrl:]]"; "")' <<< "$response")"

[ -z "$report" ] || printf '%s\n' "$report"
! grep -q ': PROBLEM ' <<< "$report"
