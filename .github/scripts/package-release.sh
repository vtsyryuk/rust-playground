#!/usr/bin/env bash
set -euo pipefail
version=$(tr -d '\r\n' < VERSION)
name="rust-playground-$version-linux-x86_64"
[[ "$(uname -s)" == Linux ]]
[[ "$(uname -m)" == x86_64 ]]
stage="build/release-package/$name"
mkdir -p "$stage/bin" release-assets
[[ "$(cargo metadata --no-deps --format-version 1 | python3 -c 'import json,sys; p=json.load(sys.stdin)["packages"]; assert len({x["version"] for x in p}) == 1; print(p[0]["version"])')" == "$version" ]]
cargo test --workspace --locked
cargo build --release --workspace --locked
cp target/release/liquidity-hub-app "$stage/bin/"
cp VERSION README.md "$stage/"
if [[ -f LICENSE ]]; then cp LICENSE "$stage/"; fi
printf 'Source commit: %s\nPlatform: Linux x86_64\nBuild baseline: Ubuntu 22.04 (glibc 2.35)\n' "$(git rev-parse HEAD)" > "$stage/BUILD-INFO.txt"
tar -czf "release-assets/$name.tar.gz" -C build/release-package "$name"
# Exercise the downloaded archive layout, not an executable left in the build tree.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tar -xzf "release-assets/$name.tar.gz" -C "$work"
"$work/$name/bin/liquidity-hub-app" --ticks 3
(cd release-assets && sha256sum -- ./*.tar.gz > SHA256SUMS)
