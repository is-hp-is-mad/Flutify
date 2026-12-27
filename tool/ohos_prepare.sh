#!/usr/bin/env bash
# Switches the checkout to HarmonyOS dependencies: copies
# ohos/pubspec_overrides.yaml to the repository root (git-ignored there), so
# `flutter pub get` picks up the plugin ports. Run with --undo to go back to
# the dependencies every other platform uses.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="$ROOT_DIR/pubspec_overrides.yaml"

if [[ "${1:-}" == "--undo" ]]; then
  rm -f "$TARGET"
  git -C "$ROOT_DIR" checkout -- pubspec.lock
  echo "Removed pubspec_overrides.yaml and restored pubspec.lock."
else
  cp "$ROOT_DIR/ohos/pubspec_overrides.yaml" "$TARGET"
  echo "Copied ohos/pubspec_overrides.yaml to the repository root."
fi
