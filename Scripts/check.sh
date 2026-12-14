#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/bin
cp WinBoot/Resources/{DriverPolicy,CopyPackages}.ps1 .build/bin/
if [[ -z "${WINBOOT_PWSH:-}" ]] && command -v pwsh >/dev/null; then
    export WINBOOT_PWSH="$(command -v pwsh)"
fi
if [[ ! -x .build/bin/wimlib-imagex || Scripts/build-wimlib.sh -nt .build/bin/wimlib-imagex || Vendor/wimlib-1.14.5.tar.gz -nt .build/bin/wimlib-imagex ]]; then
    SRCROOT="$PWD" TARGET_BUILD_DIR="$PWD/.build" EXECUTABLE_FOLDER_PATH=bin \
        TARGET_TEMP_DIR="$PWD/.build/tmp" MACOSX_DEPLOYMENT_TARGET=26.0 ARCHS="$(uname -m)" Scripts/build-wimlib.sh
fi
swiftc -swift-version 6 -module-cache-path .build/SwiftCache WinBoot/Core/*.swift Tests/Checks.swift -o .build/bin/Checks
.build/bin/Checks "$@"
