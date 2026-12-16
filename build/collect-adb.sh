#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
mkdir -p payload-build/third-party/msys2-licenses
collect() {
  local name="$1"
  local path="/ucrt64/bin/$name"
  local dep
  if [[ -f "payload-build/$name" ]]; then return; fi
  if [[ ! -f "$path" ]]; then
    echo "Missing required ADB binary: $path" >&2
    exit 1
  fi
  cp "$path" payload-build/
  pacman -Qo "$path" >> payload-build/third-party/adb-components.txt
  while IFS= read -r dep; do
    if [[ -f "/ucrt64/bin/$dep" ]]; then collect "$dep"; fi
  done < <(objdump -p "$path" | awk '/DLL Name:/ {gsub(/\r/,"",$3); print $3}')
}
collect adb.exe
collect AdbWinApi.dll
collect AdbWinUsbApi.dll
pacman -Q > payload-build/third-party/msys2-package-versions.txt
# Include notices from precisely the packages that own the copied binaries.
awk '{print $(NF-1)}' payload-build/third-party/adb-components.txt | sort -u > payload-build/third-party/adb-packages.txt
while IFS= read -r package; do
  licenses="/ucrt64/share/licenses/${package#mingw-w64-ucrt-x86_64-}"
  if [[ ! -d "$licenses" ]]; then echo "Missing licenses for $package" >&2; exit 1; fi
  cp -a "$licenses" payload-build/third-party/msys2-licenses/
done < payload-build/third-party/adb-packages.txt
printf '%s\n' \
  'ADB / Windows build: MSYS2 mingw-w64-ucrt-x86_64-android-tools' \
  'Package metadata and source archives: https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-android-tools' \
  'Dependency package source archives: https://mirror.msys2.org/mingw/sources/' \
  'Build recipes: https://github.com/msys2/MINGW-packages' \
  'ADB source distribution: https://github.com/nmeum/android-tools' \
  > payload-build/third-party/ADB-SOURCES.txt
cp build/Apache-2.0.txt payload-build/third-party/ADB-LICENSE.txt
printf '%s\n' \
  'Android Debug Bridge (ADB) and Windows USB components, The Android Open Source Project, Apache License 2.0.' \
  'Unmodified MSYS2 binaries. See adb-components.txt for the exact packages included.' \
  'Bundled DLLs remain under their own licenses in msys2-licenses.' \
  'UAD-NG database, Universal Debloater Alliance and contributors, v1.3.1, unchanged JSON, GPL v3. See UAD-LICENSE.txt and UAD-SOURCE.txt.' \
  > payload-build/third-party/NOTICE.txt
test -s payload-build/third-party/adb-components.txt
cat payload-build/third-party/adb-components.txt
cp build/GCC-Runtime-Exception.txt payload-build/third-party/
printf '%s\n' \
  'libgcc and libstdc++: GNU GPL v3 with GCC Runtime Library Exception 3.1. GPL v3 text in UAD-LICENSE.txt.' \
  'GCC source archives: https://ftp.gnu.org/gnu/gcc/' \
  'Source packages and distribution patches: https://mirror.msys2.org/mingw/sources/' \
  >> payload-build/third-party/NOTICE.txt
find payload-build/third-party/msys2-licenses -type f -print
