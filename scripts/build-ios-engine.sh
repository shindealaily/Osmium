#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
repo=$(cd "$(dirname "$0")/.." && pwd)
build=${OSMIUM_IOS_BUILD_DIR:-"$repo/mobile/build/osmium-ios"}
deployment=${IPHONEOS_DEPLOYMENT_TARGET:-16.0}

if [[ $(uname -s) != Darwin || ${PLATFORM_NAME:-iphoneos} != iphoneos || ${ARCHS:-arm64} != arm64 ]]; then
  echo 'error: Osmium iOS requires macOS, Xcode and the arm64 iPhoneOS SDK.' >&2
  exit 1
fi
for tool in cmake ninja meson pkg-config; do
  if ! command -v "$tool" >/dev/null; then
    echo "error: $tool is required. Install with: brew install cmake ninja meson pkgconf" >&2
    exit 1
  fi
done

sdk=$(xcrun --sdk iphoneos --show-sdk-path)
cc=$(xcrun --sdk iphoneos --find clang)
cxx=$(xcrun --sdk iphoneos --find clang++)
ar=$(xcrun --sdk iphoneos --find ar)
ranlib=$(xcrun --sdk iphoneos --find ranlib)
host_sdk=$(xcrun --sdk macosx --show-sdk-path)
host_cc=$(xcrun --sdk macosx --find clang)
jobs=$(sysctl -n hw.logicalcpu)
target="arm64-apple-ios$deployment"
mkdir -p "$build"
build=$(cd "$build" && pwd)

ffmpeg_revision=1041abdc962f4cc4f394aa8de9dc5236c0c3b9e7 # n8.1.3
dav1d_version=1.5.3
dav1d_sha256=732010aa5ef461fa93355ed2c6c5fedb48ddc4b74e697eaabe8907eaeb943011
prefix="$build/media"
media_key=$(printf '%s\n' "$sdk" "$(xcodebuild -version)" "$target" "$ffmpeg_revision" \
  "$dav1d_sha256" "$(shasum -a 256 "$0" | cut -d ' ' -f 1)" | shasum -a 256 | cut -d ' ' -f 1)
if [[ ! -f "$prefix/.build-key" || $(cat "$prefix/.build-key") != "$media_key" ]]; then
  work=$(mktemp -d "$build/media-source.XXXXXX")
  trap 'rm -rf -- "$work"' EXIT

  curl --fail --location --retry 3 --output "$work/dav1d.tar.xz" \
    "https://downloads.videolan.org/pub/videolan/dav1d/$dav1d_version/dav1d-$dav1d_version.tar.xz"
  printf '%s  %s\n' "$dav1d_sha256" "$work/dav1d.tar.xz" | shasum -a 256 -c -
  tar -xf "$work/dav1d.tar.xz" -C "$work"
  cat > "$work/iphoneos.ini" <<EOF
[binaries]
c = '$cc'
ar = '$ar'
strip = '$(xcrun --sdk iphoneos --find strip)'

[host_machine]
system = 'darwin'
cpu_family = 'aarch64'
cpu = 'arm64'
endian = 'little'

[properties]
needs_exe_wrapper = true

[built-in options]
c_args = ['-target', '$target', '-isysroot', '$sdk']
c_link_args = ['-target', '$target', '-isysroot', '$sdk']
EOF
  meson setup "$work/dav1d-build" "$work/dav1d-$dav1d_version" \
    --cross-file "$work/iphoneos.ini" --prefix "$prefix" --libdir lib --buildtype release \
    --default-library static -Denable_tests=false -Denable_tools=false
  meson compile -C "$work/dav1d-build" -j "$jobs"
  meson install -C "$work/dav1d-build" --no-rebuild

  git init --quiet "$work/ffmpeg"
  git -C "$work/ffmpeg" fetch --quiet --depth 1 https://github.com/FFmpeg/FFmpeg.git "$ffmpeg_revision"
  git -C "$work/ffmpeg" checkout --quiet --detach "$ffmpeg_revision"
  mkdir "$work/ffmpeg-build"
  (
    cd "$work/ffmpeg-build"
    unset SDKROOT
    if ! PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig" PKG_CONFIG_PATH='' "$work/ffmpeg/configure" \
      --prefix="$prefix" --target-os=darwin --arch=aarch64 --enable-cross-compile --enable-pic \
      --cc="$cc" --ar="$ar" --ranlib="$ranlib" \
      --host-os=darwin --host-cc="$host_cc" --host-ld="$host_cc" \
      --host-cflags="-isysroot $host_sdk" --host-ldflags="-isysroot $host_sdk" \
      --extra-cflags="-target $target -isysroot $sdk" --extra-ldflags="-target $target -isysroot $sdk" \
      --pkg-config="$(command -v pkg-config)" --pkg-config-flags=--static \
      --enable-static --disable-shared --disable-autodetect \
      --disable-everything --disable-network --disable-programs --disable-doc \
      --disable-avdevice --disable-avfilter --disable-avformat --disable-swresample --disable-videotoolbox \
      --enable-avcodec --enable-swscale --enable-libdav1d --enable-decoder=libdav1d,h264,hevc; then
      tail -n 180 ffbuild/config.log >&2
      exit 1
    fi
    make -j "$jobs"
    make install
  )
  printf '%s\n' "$media_key" > "$prefix/.build-key"
fi

target_flags="--target=$target -isysroot \"$sdk\""
cmake -S "$repo/mobile/ios/engine" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_SYSTEM_PROCESSOR=arm64 -DCMAKE_OSX_SYSROOT="$sdk" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET="$deployment" \
  -DCMAKE_C_COMPILER="$cc" -DCMAKE_CXX_COMPILER="$cxx" \
  -DCMAKE_OBJC_COMPILER="$cc" -DCMAKE_OBJCXX_COMPILER="$cxx" \
  -DCMAKE_C_FLAGS="$target_flags" -DCMAKE_CXX_FLAGS="$target_flags" \
  -DCMAKE_OBJC_FLAGS="$target_flags" -DCMAKE_OBJCXX_FLAGS="$target_flags" \
  -DOSMIUM_MEDIA_PREFIX="$prefix"
cmake --build "$build" --target osmium_ios_engine --parallel "$jobs"

for lib in "$build"/lib/lib{osmium_ios_engine,opus,mbedcrypto,everest,p256m,SDL3}.a \
           "$prefix"/lib/lib{avcodec,avutil,swscale,dav1d}.a; do
  xcrun lipo "$lib" -verify_arch arm64
done
