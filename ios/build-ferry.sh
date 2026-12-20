#!/bin/bash
set -euo pipefail

export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"
export CARGO_TARGET_DIR="$PROJECT_TEMP_DIR/ferry-cargo"
cd "$SRCROOT/../rust"

profile=debug
cargo_profile=dev
if [[ $CONFIGURATION == Release ]]; then
  profile=release
  cargo_profile=release
fi

archives=()
for arch in $ARCHS; do
  case "$PLATFORM_NAME:$arch" in
    iphoneos:arm64) target=aarch64-apple-ios ;;
    iphonesimulator:arm64) target=aarch64-apple-ios-sim ;;
    iphonesimulator:x86_64) target=x86_64-apple-ios ;;
    *) echo "error: Unsupported Ferry target $PLATFORM_NAME:$arch" >&2; exit 1 ;;
  esac
  cargo build --manifest-path Cargo.toml --lib --target "$target" --profile "$cargo_profile"
  archives+=("$CARGO_TARGET_DIR/$target/$profile/libferry_mobile.a")
done

xcrun lipo -create "${archives[@]}" -output "$SCRIPT_OUTPUT_FILE_0"
