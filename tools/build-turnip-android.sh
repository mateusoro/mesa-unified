#!/usr/bin/env bash
# Build an Android ARM64 Turnip package for AdrenoTools-compatible loaders.
#
# This must run from a Linux filesystem.  A checkout under /mnt/c is not
# supported because Windows filesystems materialize Mesa's Android stub
# symlinks as plain text files.
set -euo pipefail

source_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
case "$source_dir" in
  /mnt/*)
    echo "error: clone this repository into the WSL Linux filesystem before building" >&2
    exit 2
    ;;
esac

for command in meson ninja python3 zip; do
  command -v "$command" >/dev/null || {
    echo "error: missing build dependency: $command" >&2
    exit 2
  }
done

ndk_root="${ANDROID_NDK_ROOT:-/opt/android-ndk-r29}"
llvm_bin="$ndk_root/toolchains/llvm/prebuilt/linux-x86_64/bin"
if [[ ! -x "$llvm_bin/clang" ]]; then
  echo "error: Android NDK not found at $ndk_root" >&2
  exit 2
fi

requested_api="${ANDROID_API:-36}"
compiler_api=""
for api in "$requested_api" 35 34; do
  if [[ -x "$llvm_bin/aarch64-linux-android${api}-clang" ]]; then
    compiler_api="$api"
    break
  fi
done
if [[ -z "$compiler_api" ]]; then
  echo "error: the NDK has no ARM64 Android compiler for API $requested_api, 35, or 34" >&2
  exit 2
fi

build_dir="${BUILD_DIR:-$source_dir/build-turnip-gen8}"
install_dir="${INSTALL_DIR:-$build_dir/install}"
cross_file="$build_dir/android-aarch64.ini"
stage_dir="$build_dir/package"

mkdir -p "$build_dir"
printf '%s\n' \
  '[constants]' \
  "ndk_path = '$ndk_root'" \
  '' \
  '[binaries]' \
  "ar = ndk_path / 'toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-ar'" \
  "c = ['ccache', ndk_path / 'toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android${compiler_api}-clang']" \
  "cpp = ['ccache', ndk_path / 'toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android${compiler_api}-clang++', '-fno-exceptions', '-fno-unwind-tables', '-fno-asynchronous-unwind-tables', '--start-no-unused-arguments', '-static-libstdc++', '--end-no-unused-arguments']" \
  "c_ld = ndk_path / 'toolchains/llvm/prebuilt/linux-x86_64/bin/ld.lld'" \
  "cpp_ld = ndk_path / 'toolchains/llvm/prebuilt/linux-x86_64/bin/ld.lld'" \
  "strip = ndk_path / 'toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip'" \
  '' \
  '[host_machine]' \
  'system = '\''android'\''' \
  'cpu_family = '\''aarch64'\''' \
  'cpu = '\''armv8'\''' \
  'endian = '\''little'\''' > "$cross_file"

meson setup --wipe "$build_dir/meson" "$source_dir" \
  --cross-file "$cross_file" \
  --prefix "$install_dir" \
  -Dbuildtype=release \
  -Dstrip=true \
  -Dplatforms=android \
  -Dvideo-codecs= \
  -Dplatform-sdk-version="$requested_api" \
  -Dandroid-stub=true \
  -Dgallium-drivers= \
  -Dvulkan-drivers=freedreno \
  -Dvulkan-beta=true \
  -Dfreedreno-kmds=kgsl \
  -Degl=disabled \
  -Dandroid-libbacktrace=disabled
ninja -C "$build_dir/meson" install

library="$install_dir/lib/libvulkan_freedreno.so"
if [[ ! -f "$library" ]]; then
  echo "error: Turnip library was not produced" >&2
  exit 1
fi

short_sha="$(git -C "$source_dir" rev-parse --short HEAD)"
driver_name="${DRIVER_NAME:-Turnip Gen8 $short_sha}"
driver_description="${DRIVER_DESCRIPTION:-A8xx support; build $short_sha}"
driver_author="${DRIVER_AUTHOR:-mateusoro}"
driver_version="${DRIVER_VERSION:-Vulkan 1.4.352}"
package_name="${PACKAGE_NAME:-Turnip-Gen8-$short_sha.zip}"
gamenative_turnip_enabled="${GAMENATIVE_TURNIP_ENABLED:-true}"
output="$build_dir/$package_name"

rm -rf "$stage_dir"
mkdir -p "$stage_dir"
cp "$library" "$stage_dir/libvulkan_freedreno.so"
python3 - "$stage_dir/meta.json" "$driver_name" "$driver_description" "$driver_author" "$driver_version" "$short_sha" "$gamenative_turnip_enabled" <<'PY'
import json
import pathlib
import sys

path, name, description, author, version, build_commit, enabled = sys.argv[1:]
pathlib.Path(path).write_text(json.dumps({
    'schemaVersion': 1,
    'name': name,
    'description': description,
    'author': author,
    'packageVersion': '1',
    'vendor': 'Mesa',
    'driverVersion': version,
    'minApi': 28,
    'libraryName': 'libvulkan_freedreno.so',
    'gamenativeTurnip': {
        'enabled': enabled.lower() in ('1', 'true', 'yes', 'on'),
        'buildCommit': build_commit,
    },
}, indent=2) + '\n', encoding='utf-8')
PY

rm -f "$output"
(cd "$stage_dir" && zip -9 "$output" libvulkan_freedreno.so meta.json)
echo "Built $output"
