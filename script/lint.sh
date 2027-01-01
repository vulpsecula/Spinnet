#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

for path in "$@"; do
    if [[ "$path" != *.swift || "$path" == -* || ! -f "$path" ]]; then
        echo "Pass existing Swift files or omit all arguments to lint the project. Invalid path: $path" >&2
        exit 1
    fi
done

version=0.65.1
sha256=c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0
cache=.build/swiftlint
archive="$cache/$version.zip"
mkdir -p "$cache"
work=$(mktemp -d "$cache/run.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

verified() {
    echo "$sha256  $1" | shasum -a 256 --check --status
}

# Pin the same official binary locally and on the runner, including cache hits.
if [[ ! -f "$archive" ]] || ! verified "$archive"; then
    curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --location --retry 3 \
        "https://github.com/realm/SwiftLint/releases/download/$version/portable_swiftlint.zip" -o "$work/download.zip"
    if ! verified "$work/download.zip"; then
        echo "SwiftLint $version checksum mismatch. Refusing to run the download." >&2
        exit 1
    fi
    mv "$work/download.zip" "$archive"
fi

unzip -q "$archive" swiftlint -d "$work"
echo "SwiftLint $version"
"$work/swiftlint" lint --quiet --no-cache --config .swiftlint.yml --force-exclude "$@"
