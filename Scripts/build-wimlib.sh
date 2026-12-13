#!/bin/bash
# Build the standalone GPL command line tool. No Homebrew or network access required.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
unset CFLAGS CPPFLAGS LDFLAGS LIBS CC LD MAKEFLAGS ARCHFLAGS
src="${SRCROOT}/Vendor/wimlib-1.14.5.tar.gz"
out="${TARGET_BUILD_DIR}/${EXECUTABLE_FOLDER_PATH}/wimlib-imagex"
scratch="${TARGET_TEMP_DIR}/wimlib"
expected=84221a3abd5b91228f15f8e6065c335a336237b5738197b75bf419eea561a194
[[ "$(shasum -a 256 "$src" | cut -c1-64)" == "$expected" ]] || { echo 'error: Unexpected wimlib source checksum'; exit 1; }
mkdir -p "$(dirname "$out")" "$scratch"
slices=()
for arch in $ARCHS; do
    dir="$scratch/$arch"
    mkdir -p "$dir"
    (
        cd "$dir"
        tar -xzf "$src" --strip-components=1
        # With both optional libraries disabled there are no dependencies to query.
        export PKG_CONFIG=/usr/bin/true lt_cv_sys_max_cmd_len=65536
        export CC=/usr/bin/clang CFLAGS="-O2 -arch $arch" LDFLAGS="-arch $arch"
        ./configure --quiet --host="$arch-apple-darwin" --disable-shared \
            --disable-dependency-tracking --without-ntfs-3g --without-fuse
        make -j 6 wimlib-imagex
    )
    slices+=("$dir/wimlib-imagex")
done
lipo -create "${slices[@]}" -output "$out"
if [[ "${CODE_SIGNING_ALLOWED:-YES}" == YES ]]; then
    codesign --force --options runtime --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$out"
fi
