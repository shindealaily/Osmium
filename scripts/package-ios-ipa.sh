#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
output=${1:-"$repo/artifacts/ios"}
if [[ $(uname -s) != Darwin ]]; then
  echo 'error: Packaging the iOS app requires macOS and Xcode.' >&2
  exit 1
fi
mkdir -p "$output"
output=$(cd "$output" && pwd)

cd "$repo/mobile"
flutter pub get --enforce-lockfile
flutter build ios --config-only --release --no-codesign --no-pub

derived_data="$PWD/build/ios-xcode"
xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$derived_data" \
  OSMIUM_IOS_BUILD_DIR="$PWD/build/osmium-ios" \
  ARCHS=arm64 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= build

app="$derived_data/Build/Products/Release-iphoneos/Runner.app"
plist="$app/Info.plist"
plutil -lint "$plist"
executable=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$plist")
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist")
build=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$plist")
minimum=$(/usr/libexec/PlistBuddy -c 'Print MinimumOSVersion' "$plist")
family=$(/usr/libexec/PlistBuddy -c 'Print UIDeviceFamily' "$plist")
[[ "$minimum" == '16.0' && "$family" =~ (^|[[:space:]])2($|[[:space:]]) ]]
[[ ! -e "$app/embedded.mobileprovision" ]]

verify_device_binary() {
  local binary=$1
  [[ $(xcrun lipo -archs "$binary") == arm64 ]]
  xcrun vtool -show-build "$binary" | awk '$1 == "platform" && $2 == "IOS" {ok=1} END {exit !ok}'
}
verify_device_binary "$app/$executable"
[[ -f "$app/Frameworks/Flutter.framework/Flutter" && -f "$app/Frameworks/App.framework/App" ]]
for framework in "$app"/Frameworks/*.framework; do
  binary=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$framework/Info.plist")
  verify_device_binary "$framework/$binary"
done

stage=$(mktemp -d "${TMPDIR:-/tmp}/osmium-ipa.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
xcrun dyld_info -exports "$app/$executable" > "$stage/exports.txt"
sed -nE "s/.*'(OsmiumMobile_[[:alnum:]_]+)'.*/_\1/p" lib/services/engine/native_bindings.dart \
  | sort -u > "$stage/ffi.txt"
[[ -s "$stage/ffi.txt" ]]
while IFS= read -r symbol; do
  if ! awk -v sym="$symbol" '$NF == sym {found=1} END {exit !found}' "$stage/exports.txt"; then
    echo "error: Dart FFI symbol $symbol is missing from $executable." >&2
    exit 1
  fi
done < "$stage/ffi.txt"

mkdir "$stage/Payload"
ditto "$app" "$stage/Payload/Runner.app"
revision=$(git rev-parse --short=8 HEAD)
name="Osmium-iPadOS-v$version-$build-$revision-unsigned.ipa"
ditto -c -k --norsrc --keepParent "$stage/Payload" "$stage/$name"
unzip -tq "$stage/$name"
unzip -Z1 "$stage/$name" > "$stage/files.txt"
grep -Fxq 'Payload/Runner.app/Info.plist' "$stage/files.txt"
grep -Fxq "Payload/Runner.app/$executable" "$stage/files.txt"
mv "$stage/$name" "$output/$name"
(cd "$output" && shasum -a 256 "$name" > SHA256SUMS.txt)
printf 'Unsigned IPA: %s\n' "$output/$name"
