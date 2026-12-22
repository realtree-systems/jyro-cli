#!/usr/bin/env bash
# Runs install.sh against built archives, served as GitHub serves them.
#
#   ci/test-install.sh <version> <directory of archives>
set -euo pipefail

version=$1
dist=$(cd "$2" && pwd)
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
good="$work/mirror/download/v$version"
bad="$work/mirror/download/v0.0.1"

mkdir -p "$good" "$bad"
cp "$dist"/jyro-linux-* "$good/"
(cd "$good" && sha256sum -- * > SHA256SUMS.txt)
echo "$version" > "$work/mirror/version.txt"
cp "$good"/* "$bad/"
for archive in "$bad"/*.tar.gz; do echo changed >> "$archive"; done

python3 -m http.server 8765 --bind 127.0.0.1 --directory "$work/mirror" 2>/dev/null &
server=$!
trap 'kill $server; rm -rf "$work"' EXIT
curl -fsS --retry 20 --retry-delay 1 --retry-connrefused -o /dev/null http://127.0.0.1:8765/version.txt

export JYRO_MIRROR=http://127.0.0.1:8765 JYRO_INSTALL_DIR="$work/bin" XDG_DATA_HOME="$work/share"
installed() {
    local said
    said=$("$work/bin/jyro" --version)
    # A build in a checkout adds +<commit> to the version.
    [ "${said%%+*}" = "jyro $version" ] || { echo "Expected jyro $version, and it said '$said'." >&2; exit 1; }
    grep -q "MIT License" "$work/share/jyro/LICENSE.txt"
    grep -q "FParsec" "$work/share/jyro/THIRD-PARTY-NOTICES.txt"
}

bash < "$repo/install/install.sh"
installed
bash < "$repo/install/install.sh"
installed

if JYRO_VERSION=0.0.1 bash < "$repo/install/install.sh"; then
    echo "A changed archive was installed." >&2
    exit 1
fi
installed
echo "install.sh works."
