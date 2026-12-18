#!/bin/bash

# Builds every target except macOS (which needs a Mac) and web, debug and release, into addons/gde_gozen/bin/.

# ==== REQUIREMENTS ====
# An x86_64 Ubuntu host (24.04 or later, last full run on 26.04) with Python 3.10 or later and the
# submodules initialized (git submodule update --init --recursive), plus:
#
# sudo apt install scons cmake make pkg-config yasm nasm mingw-w64 libz-mingw-w64-dev
#
# The Linux targets build with Godot's buildroot SDKs (GCC 15.2, glibc 2.34), which build.py downloads
# into buildroot/ on first use (about 300 MB).
#
# The Android targets need the Android NDK 28.1.13356709 (the godot-cpp default) in ~/.android-sdk/ndk/,
# for example with sdkmanager "ndk;28.1.13356709" from the SDK command-line tools.

# ==== SETUP ====

# Temporary directory, first on PATH, holding the tool names build.py calls.
TOOLS_DIR="/tmp/gde_gozen_tools"

mkdir -p "$TOOLS_DIR"
if [[ ":$PATH:" != *":$TOOLS_DIR:"* ]]; then
    export PATH="$TOOLS_DIR:$PATH"
fi

# Windows x86_64: mingw-w64 with the POSIX thread model, under its plain names.
ln -sf $(which x86_64-w64-mingw32-gcc-posix) "$TOOLS_DIR/x86_64-w64-mingw32-gcc"
ln -sf $(which x86_64-w64-mingw32-g++-posix) "$TOOLS_DIR/x86_64-w64-mingw32-g++"

# Windows x86_32: same, for i686.
ln -sf $(which i686-w64-mingw32-gcc-posix) "$TOOLS_DIR/i686-w64-mingw32-gcc"
ln -sf $(which i686-w64-mingw32-g++-posix) "$TOOLS_DIR/i686-w64-mingw32-g++"

# The host pkg-config, which FFmpeg's configure runs (--pkg-config=pkg-config).
ln -sf $(which pkg-config) "$TOOLS_DIR/pkg-config"

# Android SDK and NDK location (build.py alone defaults to /opt/android-sdk).
export ANDROID_HOME="$HOME/.android-sdk"
export ANDROID_NDK_ROOT="$HOME/.android-sdk/ndk/28.1.13356709"

# ==== BUILD ====

# Stop at the first failed target (build.py exits non-zero) instead of building on top of it.
set -eo pipefail
# Remove the tool links on exit.
trap 'rm -rf "$TOOLS_DIR"' EXIT

# Each printf answers build.py's prompts in order: platform (1 Linux, 2 Windows, 4 Android), arch
# (the first or second option listed), target (1 debug, 2 release), clean SCons (1 yes) and recompile
# FFmpeg (1 yes, required whenever the previous build was another target).

# Linux x86_64 Debug
printf "1\n1\n1\n1\n1\n" | python3 build.py

# Linux x86_64 Release
printf "1\n1\n2\n1\n1\n" | python3 build.py

# Linux arm64 Debug
printf "1\n2\n1\n1\n1\n" | python3 build.py

# Linux arm64 Release
printf "1\n2\n2\n1\n1\n" | python3 build.py


# Windows x86_64 Debug
printf "2\n1\n1\n1\n1\n" | python3 build.py

# Windows x86_64 Release
printf "2\n1\n2\n1\n1\n" | python3 build.py

# Windows x86_32 Debug
printf "2\n2\n1\n1\n1\n" | python3 build.py

# Windows x86_32 Release
printf "2\n2\n2\n1\n1\n" | python3 build.py


# Android arm64 Debug
printf "4\n1\n1\n1\n1\n" | python3 build.py

# Android arm64 Release
printf "4\n1\n2\n1\n1\n" | python3 build.py

# Android armv7a Debug
printf "4\n2\n1\n1\n1\n" | python3 build.py

# Android armv7a Release
printf "4\n2\n2\n1\n1\n" | python3 build.py

# ==== CLEAN ====

# Remove the SCons object files left in src/.
find src -name "*.os" -type f -delete
