#!/usr/bin/env bash
# Builds the release APK and copies it to releases/ named with the pubspec version.
set -euo pipefail

cd "$(dirname "$0")"

# Extract "1.0.0+1" from pubspec.yaml, then split into name and build number.
full_version="$(grep -E '^version:' pubspec.yaml | head -n1 | awk '{print $2}' | tr -d '\r')"
version_name="${full_version%%+*}"
build_number="${full_version#*+}"
[ "$build_number" = "$full_version" ] && build_number=""

flutter build apk --release

src="build/app/outputs/flutter-apk/app-release.apk"
suffix="$version_name"
[ -n "$build_number" ] && suffix="${version_name}+${build_number}"
dest="releases/melodica-${suffix}.apk"

mkdir -p releases
cp "$src" "$dest"
echo "Created $dest"
