#!/usr/bin/env bash
set -euo pipefail

cache_dir="$HOME/.cache/animabot-android-runtime"
ndk_dir="$cache_dir/android-ndk-r29-beta4"

mkdir -p "$cache_dir"
if [[ ! -f "$ndk_dir/source.properties" ]]; then
    staging="$(mktemp -d "$cache_dir/ndk.XXXXXX")"
    trap 'rm -f "$staging/ndk.zip"; if [[ -d "$staging/android-ndk-r29-beta4" ]]; then rm -r -- "$staging/android-ndk-r29-beta4"; fi; rmdir -- "$staging"' EXIT
    curl --fail --location --retry 3 -o "$staging/ndk.zip" "https://dl.google.com/android/repository/android-ndk-r29-beta4-linux.zip"
    unzip -q "$staging/ndk.zip" -d "$staging"
    test -f "$staging/android-ndk-r29-beta4/source.properties"
    mv -T "$staging/android-ndk-r29-beta4" "$ndk_dir"
fi

cat "$ndk_dir/source.properties"
