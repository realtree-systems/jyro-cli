#!/usr/bin/env bash
# Adds the licence and the third-party notices to a published Jyro CLI. Every package is made from
# the publish directory, so each of them then holds both.
#
#   ci/notices.sh <publish directory> <rid>
set -euo pipefail

out=$1 rid=$2
repo=$(cd "$(dirname "$0")/.." && pwd)
assets="$repo/src/Jyro.Cli/obj/project.assets.json"

# On Windows, jq and dotnet end lines with a carriage return and dotnet prints backslashes.
for package in $(jq -r '.libraries | to_entries[] | select(.value.type == "package") | .key | split("/")[0]' "$assets" | tr -d '\r'); do
    grep -qwF "$package" "$repo/install/third-party.txt" || {
        echo "$package is bundled, and install/third-party.txt does not list it." >&2
        exit 1
    }
done

# The .NET runtime's own notices come from the runtime package that was bundled.
runtime=$(jq -r --arg name "Microsoft.NETCore.App.Runtime.$rid" \
    'first(.project.frameworks[].downloadDependencies[]? | select(.name == $name) | .version) | ltrimstr("[") | split(",")[0]' \
    "$assets" | tr -d '\r')
packages=$(dotnet nuget locals global-packages --list | tr -d '\r' | sed 's/^global-packages: //' | tr "\\\\" /)
pack="${packages%/}/microsoft.netcore.app.runtime.$rid/$runtime"

cp "$repo/LICENSE" "$out/LICENSE.txt"
{
    cat "$repo/install/third-party.txt" "$pack/LICENSE.TXT"
    echo
    cat "$pack/THIRD-PARTY-NOTICES.TXT"
} > "$out/THIRD-PARTY-NOTICES.txt"
