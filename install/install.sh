#!/usr/bin/env bash
# Installs Jyro CLI on Linux, or updates it:
#
#   curl -fsSL https://www.jyro.dev/install.sh | bash
#
# JYRO_VERSION      the version to install, such as 1.2.0. The newest by default.
# JYRO_INSTALL_DIR  where the command goes. ~/.local/bin by default.
#
# Everything below the settings is the same in every RealTree tool's installer.
set -euo pipefail

name="jyro"
title="Jyro CLI"
binary="Jyro"          # the file inside the archive
releases="https://github.com/realtree-systems/jyro-cli/releases"
tag_prefix="v"
version_url="https://raw.githubusercontent.com/realtree-systems/jyro-cli/main/install/version.txt"
brew_formula="realtree-systems/tap/jyro"
version="${JYRO_VERSION:-}"
install_dir="${JYRO_INSTALL_DIR:-$HOME/.local/bin}"
# A mirror holding version.txt and download/<tag>/<file>. The release workflow tests with one.
mirror="${JYRO_MIRROR:-}"

fail() { echo "error: $*" >&2; exit 1; }

fetch() { # <url> <file>
    if command -v curl >/dev/null; then curl -fsSL --retry 3 -o "$2" "$1"
    elif command -v wget >/dev/null; then wget -q -O "$2" "$1"
    else fail "curl or wget is needed."
    fi
}

sha256() {
    if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1
    elif command -v shasum >/dev/null; then shasum -a 256 "$1" | cut -d' ' -f1
    else fail "sha256sum or shasum is needed to check the download."
    fi
}

# The whole script is read before main runs, so a download cut short installs nothing.
main() {
    case "$(uname -s)" in
        Linux) ;;
        Darwin) fail "on macOS, install $title with Homebrew: brew install $brew_formula" ;;
        *) fail "this installer is for Linux. On Windows, use install.ps1." ;;
    esac

    local arch
    case "$(uname -m)" in
        x86_64 | amd64) arch=x64 ;;
        aarch64 | arm64) arch=arm64 ;;
        *) fail "there is no $title build for $(uname -m)." ;;
    esac

    # musl's ldd prints its name and exits 1.
    case "$(ldd --version 2>&1 || true)" in
        *musl*) fail "$title needs glibc, and this system uses musl (as Alpine does)." ;;
    esac

    if [ -n "$mirror" ]; then
        releases="$mirror"
        version_url="$mirror/version.txt"
    fi

    # Not local: the trap runs after main has returned.
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT

    if [ -z "$version" ]; then
        fetch "$version_url" "$work/version" || fail "could not read the newest version from $version_url"
        version=$(tr -d '[:space:]' < "$work/version")
    fi
    version="${version#v}"
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || fail "'$version' is not a version."

    local file="$name-linux-$arch.tar.gz"
    local from="$releases/download/$tag_prefix$version"

    echo "Downloading $title $version (linux-$arch)..."
    fetch "$from/$file" "$work/$file" || fail "could not download $from/$file"
    fetch "$from/SHA256SUMS.txt" "$work/sums" || fail "could not download $from/SHA256SUMS.txt"

    local expected
    expected=$(awk -v f="$file" '$2 == f || $2 == "*" f { print $1 }' "$work/sums")
    [ -n "$expected" ] || fail "SHA256SUMS.txt does not list $file."
    [ "$(sha256 "$work/$file")" = "$expected" ] || fail "$file does not match its checksum. Nothing was installed."

    mkdir -p "$work/out"
    tar -xzf "$work/$file" -C "$work/out"
    [ -f "$work/out/$binary" ] || fail "$file does not hold $binary."
    chmod 755 "$work/out/$binary"

    # Run before installing, so a build this system cannot run does not replace one it can.
    "$work/out/$binary" --version >/dev/null 2>"$work/problem" || {
        cat "$work/problem" >&2
        fail "$title $version does not run on this system. Nothing was installed."
    }

    # A rename replaces a running copy, which cannot be written over in place.
    mkdir -p "$install_dir"
    cp "$work/out/$binary" "$install_dir/.$name.new"
    mv -f "$install_dir/.$name.new" "$install_dir/$name"

    echo "Installed $title $version to $install_dir/$name"

    local texts="${XDG_DATA_HOME:-$HOME/.local/share}/$name"
    for text in LICENSE.txt THIRD-PARTY-NOTICES.txt; do
        [ -f "$work/out/$text" ] || continue
        mkdir -p "$texts"
        cp "$work/out/$text" "$texts/$text"
        [ "$text" != LICENSE.txt ] || echo "Its licence terms are in $texts/$text"
    done

    case ":$PATH:" in
        *":$install_dir:"*) ;;
        *)
            echo
            echo "$install_dir is not on your PATH. Add this line to your shell's profile:"
            echo "  export PATH=\"$install_dir:\$PATH\""
            ;;
    esac
}

main
