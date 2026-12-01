#!/usr/bin/env bash
set -euo pipefail
version=$(tr -d '\r\n' < VERSION)
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo '::error::VERSION must contain a stable semantic version.'
  exit 1
fi
if [[ -n "${REQUESTED_VERSION:-}" && "$REQUESTED_VERSION" != "$version" ]]; then
  echo '::error::The requested version must match VERSION in the checked-out source.'
  exit 1
fi
if [[ -n "${RELEASE_TAG:-}" && "$RELEASE_TAG" != "v$version" ]]; then
  echo '::error::The release tag must be v followed by VERSION.'
  exit 1
fi
printf 'version=%s\ntag=v%s\nsha=%s\n' "$version" "$version" "$(git rev-parse HEAD)" >> "$GITHUB_OUTPUT"
