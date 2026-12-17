#!/bin/bash
# Prints a local SwiftPM scratch root when the checkout sits inside a folder that
# a File Provider such as iCloud Drive syncs (an ancestor carries the
# com.apple.file-provider-domain-id attribute), and prints nothing otherwise.
# swiftbuild's codesign step fails on output inside such folders.
set -u

dir="$(cd -P -- "${1:-.}" 2>/dev/null && pwd)" || exit 0
while :; do
  if xattr -p com.apple.file-provider-domain-id "$dir" >/dev/null 2>&1; then
    printf '%s\n' "$HOME/Library/Caches/CLIProxyManager"
    exit 0
  fi
  [ "$dir" = / ] && exit 0
  dir="$(dirname -- "$dir")"
done
