#!/usr/bin/env python
"""
GDE GoZen Builder Script

This script handles the compilation of FFmpeg and the GDE GoZen plugin
for multiple platforms and architectures.

Every target but macOS builds on a Linux host.
For MacOS you need to use MacOS itself else building fails.

For Web you need Emscripten installed.
You may also need to custom build the Godot web export debug/release template with:
`scons platform=web target=template_debug use_llvm=yes threads_enabled=yes dlink_enabled=yes\
extra_web_link_flags="-sINITIAL_MEMORY=1024MB -sSTACK_SIZE=5MB -sALLOW_MEMORY_GROWTH=1 -sUSE_PTHREADS=1" -j10`
"""

import os
import sys
import platform as os_platform
import subprocess
import shutil
import urllib.request
import tarfile
import re
import hashlib


THREADS: int = os.cpu_count() or 4

# Submodule sources.
THIRDPARTY: str = os.path.abspath("./thirdparty")
# Every generated file: the downloaded SDKs and sources, the out-of-tree builds and the install prefix.
BUILD: str = os.path.abspath("./build")
# Install prefix of FFmpeg and the libraries it links, holding a single target at a time.
PREFIX: str = f"{BUILD}/install"
# Records which target PREFIX was built for.
FFMPEG_TARGET_STAMP: str = f"{PREFIX}/.gozen_target"
# Out-of-tree FFmpeg build directory.
FFMPEG_BUILD: str = f"{BUILD}/ffmpeg"

# Target Godot API passed to godot-cpp as `api_version` (required, no default).
# Must match `compatibility_minimum` in addons/gde_gozen/gozen.gdextension.
GODOT_API_VERSION: str = "4.8"

# Godot's buildroot SDK release the Linux targets build with: GCC 15.2 against glibc 2.34, the glibc
# floor of Godot GODOT_API_VERSION's own Linux builds.
BUILDROOT_RELEASE: str = "godot-2026.05.x-1"

# Emscripten SDK of the web target: the version Godot GODOT_API_VERSION builds its web templates with.
EMSCRIPTEN_VERSION: str = "6.0.12"

ARCH_X86_64: str = "x86_64"
ARCH_X86_32: str = "x86_32"
ARCH_ARM64: str = "arm64"  # armv8
ARCH_ARMV7A: str = "armv7a"
ARCH_WASM32: str = "wasm32"

# SHA-256 of each SDK archive of BUILDROOT_RELEASE, as GitHub publishes it.
BUILDROOT_SHA256: dict[str, str] = {
    ARCH_X86_64: "9ecde61f7d500ffbd8cffddef3149a01984802c033ca19935d25e28293f34bb8",
    ARCH_ARM64: "2550952e511548d636fadce1ef09c7017a123f077918dac2a838975f4a2a43c3",
}

OS_LINUX: str = "linux"
OS_WINDOWS: str = "windows"
OS_MACOS: str = "macos"
OS_ANDROID: str = "android"
OS_WEB: str = "web"

TARGET_DEV: str = "debug"
TARGET_RELEASE: str = "release"

# WARNING: Change the path to your android sdk!
ANDROID_SDK_PATH: str = "/opt/android-sdk"
ANDROID_API_LEVEL: int = 24

ENABLED_MODULES = [
    "--enable-swscale",
    "--enable-demuxer=ogg",
    "--enable-demuxer=matroska,webm",
    "--enable-decoder=vp8",
    "--enable-decoder=vp9",
    "--enable-parser=vp8",
    "--enable-parser=vp9",
    "--enable-libaom",
    "--enable-decoder=av1",
    "--enable-parser=av1",
    # HTTPS support
    "--enable-protocol=https",
    "--enable-protocol=tls",
    # Animated images support
    "--enable-demuxer=gif",
    "--enable-decoder=gif",
    "--enable-demuxer=apng",
    "--enable-decoder=apng",
    "--enable-demuxer=image2",
    "--enable-demuxer=image2pipe",
]

DISABLED_MODULES = [
    "--disable-bzlib",
    "--disable-lzma",
    # Hardware decoders GoZenVideo does not use, VAAPI re-enabled on Linux
    "--disable-vaapi",
    "--disable-vdpau",
    "--disable-cuvid",
    "--disable-amf",
    "--disable-nvenc",
    "--disable-v4l2-m2m",
    # Others
    "--disable-muxers",
    "--disable-encoders",
    "--disable-avdevice",
    "--disable-avfilter",
    "--disable-sndio",
    "--disable-doc",
    "--disable-programs",
    "--disable-ffprobe",
    "--disable-htmlpages",
    "--disable-manpages",
    "--disable-podpages",
    "--disable-txtpages",
    "--disable-ffplay",
    "--disable-ffmpeg",
    # FFmpeg 7.0 fixes
    "--disable-libdrm",
]

# Hardware decoding off, for the targets that decode in software only.
HWACCELS_DISABLED = ["--disable-cuda", "--disable-hwaccels", "--disable-vulkan"]


def _print_options(title: str, options: list[str]) -> int:
    # Helper function to print options and get the input.
    i: int = 1
    print(f"{title}:")

    for option in options:
        if i == 1:
            print(f"{i}. {option}; (default)")
        else:
            print(f"{i}. {option};")
        i += 1

    user_input: str = input("> ")

    if user_input.strip() == "":
        return 1

    try:
        return int(user_input)
    except ValueError:
        print("Invalid input. Using default option (1).")
        return 1


def get_ndk_host_tag() -> str:
    match os_platform.system().lower():
        case "linux":
            return "linux-x86_64"
        case "darwin":
            return "darwin-x86_64"
        case "windows":
            return "windows-x86_64"
        case _:
            print(f"Invalid host system: {os_platform.system()}")
            sys.exit(2)


def linux_toolchain(arch: str) -> str:
    # Returns the tool prefix of the buildroot SDK of arch, such as <sdk>/bin/x86_64-godot-linux-gnu-, after
    # downloading, verifying, extracting and relocating the SDK into build/buildroot/ when its stamp is missing.
    triple = f"{'aarch64' if arch == ARCH_ARM64 else 'x86_64'}-godot-linux-gnu"
    sdk_dir = f"{BUILD}/buildroot"
    sdk = f"{sdk_dir}/{triple}_sdk-buildroot"
    stamp = f"{sdk}/.gozen_relocated"

    if not os.path.exists(stamp):
        tar_path = f"{sdk}.tar.bz2"
        if not os.path.exists(tar_path):
            os.makedirs(sdk_dir, exist_ok=True)
            url = f"https://github.com/godotengine/buildroot/releases/download/{BUILDROOT_RELEASE}/{triple}_sdk-buildroot.tar.bz2"
            print(f"Downloading {url} ...")
            urllib.request.urlretrieve(url, f"{tar_path}.part")
            os.rename(f"{tar_path}.part", tar_path)
        with open(tar_path, "rb") as f:
            digest = hashlib.sha256(f.read()).hexdigest()
        if digest != BUILDROOT_SHA256[arch]:
            os.remove(tar_path)
            _fail(f"{tar_path} does not match its SHA-256, removed it: run the build again")
        print(f"Extracting {tar_path} ...")
        shutil.rmtree(sdk, ignore_errors=True)
        subprocess.run(["tar", "-xjf", tar_path, "-C", sdk_dir], check=True)
        subprocess.run([f"{sdk}/relocate-sdk.sh"], check=True)
        open(stamp, "w").close()

    return f"{sdk}/bin/{triple}-"


def compile_libvpx(platform: str, arch: str) -> None:
    source_dir = f"{THIRDPARTY}/libvpx"
    if not os.path.exists(f"{source_dir}/configure"):
        print("Error: thirdparty/libvpx not found! Run: git submodule update --init --recursive")
        sys.exit(1)

    print(f"Configuring libvpx for {platform} ({arch}) ...")
    build_dir = f"{BUILD}/libvpx"
    shutil.rmtree(build_dir, ignore_errors=True)
    os.makedirs(build_dir)
    os.makedirs(PREFIX, exist_ok=True)

    env = os.environ.copy()
    cmd = [
        f"{source_dir}/configure",
        f"--prefix={PREFIX}",
        "--disable-examples",
        "--disable-unit-tests",
        "--disable-tools",
        "--disable-docs",
        "--disable-shared",
        "--enable-static",
        "--enable-pic",
    ]

    target = ""
    if platform == OS_LINUX:
        target = "arm64-linux-gcc" if arch == ARCH_ARM64 else "x86_64-linux-gcc"
        env["CROSS"] = linux_toolchain(arch)
    elif platform == OS_WINDOWS:
        target = "generic-gnu"
        toolchain = "i686" if arch == ARCH_X86_32 else "x86_64"
        env["CROSS"] = f"{toolchain}-w64-mingw32-"
    elif platform == OS_MACOS:
        target = "arm64-darwin20-gcc" if arch == ARCH_ARM64 else "x86_64-darwin20-gcc"
    elif platform == OS_ANDROID:
        target = "arm64-android-gcc" if arch == ARCH_ARM64 else "armv7-android-gcc"
        ndk = os.getenv("ANDROID_NDK_ROOT") or os.getenv("ANDROID_NDK")
        if ndk:
            host_tag = get_ndk_host_tag()
            toolchain_bin = f"{ndk}/toolchains/llvm/prebuilt/{host_tag}/bin"
            target_arch = (
                "aarch64-linux-android"
                if arch == ARCH_ARM64
                else "armv7a-linux-androideabi"
            )
            env["CC"] = f"{toolchain_bin}/{target_arch}{ANDROID_API_LEVEL}-clang"
            env["CXX"] = f"{toolchain_bin}/{target_arch}{ANDROID_API_LEVEL}-clang++"
            env["AS"] = env["CC"]
            env["AR"] = f"{toolchain_bin}/llvm-ar"
            env["NM"] = f"{toolchain_bin}/llvm-nm"
            env["LD"] = env["CXX"]
    elif platform == OS_WEB:
        target = "generic-gnu"
        cmd.insert(0, "emconfigure")
        cmd.extend(["--disable-multithread", "--disable-webm-io"])

    if target:
        cmd.append(f"--target={target}")

    print(f"Running libvpx configure: {' '.join(cmd)}")
    if subprocess.run(cmd, cwd=build_dir, env=env).returncode != 0:
        print("Error: libvpx configure failed!")
        sys.exit(1)

    print("Compiling libvpx ...")
    make_cmd = (
        ["emmake", "make", f"-j{THREADS}"]
        if platform == OS_WEB
        else ["make", f"-j{THREADS}"]
    )
    install_cmd = (
        ["emmake", "make", "install"] if platform == OS_WEB else ["make", "install"]
    )

    if subprocess.run(make_cmd, cwd=build_dir, env=env).returncode != 0:
        print("Error: libvpx compile failed!")
        sys.exit(1)

    if subprocess.run(install_cmd, cwd=build_dir, env=env).returncode != 0:
        print("Error: libvpx install failed!")
        sys.exit(1)
    print("libvpx compilation finished!")


def compile_libaom(platform: str, arch: str) -> None:
    source_dir = f"{THIRDPARTY}/libaom"
    if not os.path.exists(f"{source_dir}/CMakeLists.txt"):
        print("Error: thirdparty/libaom not found! Run: git submodule update --init --recursive")
        sys.exit(1)

    print(f"Configuring libaom for {platform} ({arch}) ...")
    build_dir = f"{BUILD}/libaom"

    # Starts empty for every target: CMake never regenerates an existing aom.pc.
    shutil.rmtree(build_dir, ignore_errors=True)
    os.makedirs(build_dir)

    cmd = [
        "cmake",
        source_dir,
        f"-DCMAKE_INSTALL_PREFIX={PREFIX}",
        "-DBUILD_SHARED_LIBS=OFF",
        "-DENABLE_TESTS=OFF",
        "-DENABLE_TOOLS=OFF",
        "-DENABLE_DOCS=OFF",
        "-DENABLE_EXAMPLES=OFF",
        "-DCONFIG_PIC=1",
    ]

    if platform == OS_LINUX:
        cmd += [
            "-DCMAKE_SYSTEM_NAME=Linux",
            f"-DCMAKE_SYSTEM_PROCESSOR={'aarch64' if arch == ARCH_ARM64 else 'x86_64'}",
            f"-DCMAKE_C_COMPILER={linux_toolchain(arch)}gcc",
            f"-DCMAKE_CXX_COMPILER={linux_toolchain(arch)}g++",
        ]
    elif platform == OS_WINDOWS:
        aom_toolchain = (
            "x86-mingw-gcc.cmake" if arch == ARCH_X86_32 else "x86_64-mingw-gcc.cmake"
        )
        cmd += [
            f"-DCMAKE_TOOLCHAIN_FILE={source_dir}/cmake/toolchains/{aom_toolchain}",
            "-DCMAKE_SYSTEM_NAME=Windows",
        ]
    elif platform == OS_MACOS:
        if arch == ARCH_ARM64:
            cmd += ["-DCMAKE_OSX_ARCHITECTURES=arm64"]
        else:
            cmd += ["-DCMAKE_OSX_ARCHITECTURES=x86_64"]
    elif platform == OS_ANDROID:
        ndk = os.getenv("ANDROID_NDK_ROOT") or os.getenv("ANDROID_NDK")
        abi = "arm64-v8a" if arch == ARCH_ARM64 else "armeabi-v7a"
        cmd += [
            f"-DCMAKE_TOOLCHAIN_FILE={ndk}/build/cmake/android.toolchain.cmake",
            f"-DANDROID_ABI={abi}",
            f"-DANDROID_PLATFORM=android-{ANDROID_API_LEVEL}",
        ]
        # Only armv7a lacks runtime detection (it needs the NDK cpufeatures library).
        if arch != ARCH_ARM64:
            cmd.append("-DCONFIG_RUNTIME_CPU_DETECT=0")
    elif platform == OS_WEB:
        cmd.insert(0, "emcmake")
        cmd += [
            "-DCONFIG_RUNTIME_CPU_DETECT=0",
            "-DAOM_TARGET_CPU=generic",
            "-DCMAKE_BUILD_TYPE=Release",
        ]

    if subprocess.run(cmd, cwd=build_dir).returncode != 0:
        print("Error: libaom cmake configure failed!")
        sys.exit(1)
    if subprocess.run(["make", f"-j{THREADS}"], cwd=build_dir).returncode != 0:
        print("Error: libaom compile failed!")
        sys.exit(1)
    if subprocess.run(["make", "install"], cwd=build_dir).returncode != 0:
        print("Error: libaom install failed!")
        sys.exit(1)
    print("libaom compilation finished!")


def compile_libressl(platform: str, arch: str) -> None:
    libressl_version = "4.4.1"
    libressl_dir = f"{BUILD}/libressl-{libressl_version}"
    tar_name = f"{libressl_dir}.tar.gz"

    if not os.path.exists(libressl_dir):
        print(f"Downloading LibreSSL v{libressl_version}...")
        os.makedirs(BUILD, exist_ok=True)
        url = f"https://ftp.openbsd.org/pub/OpenBSD/LibreSSL/{os.path.basename(tar_name)}"
        try:
            urllib.request.urlretrieve(url, tar_name)
        except Exception as e:
            print(f"Error downloading LibreSSL: {e}")
            sys.exit(1)

        print("Extracting LibreSSL...")
        with tarfile.open(tar_name, "r:gz") as tar:
            if hasattr(tarfile, "data_filter"):
                tar.extractall(BUILD, filter="data")
            else:
                tar.extractall(BUILD)

    print(f"Configuring libressl for {platform} ({arch}) ...")
    build_dir = f"{libressl_dir}/build"

    cache_file = os.path.join(build_dir, "CMakeCache.txt")
    cmake_files_dir = os.path.join(build_dir, "CMakeFiles")
    if os.path.exists(cache_file):
        os.remove(cache_file)
    if os.path.exists(cmake_files_dir):
        shutil.rmtree(cmake_files_dir)

    os.makedirs(build_dir, exist_ok=True)

    cmd = [
        "cmake",
        "..",
        f"-DCMAKE_INSTALL_PREFIX={PREFIX}",
        "-DBUILD_SHARED_LIBS=OFF",
        "-DLIBRESSL_APPS=OFF",
        "-DLIBRESSL_TESTS=OFF",
        "-DCMAKE_POSITION_INDEPENDENT_CODE=ON",
    ]

    if platform == OS_LINUX:
        cmd += [
            "-DCMAKE_SYSTEM_NAME=Linux",
            f"-DCMAKE_SYSTEM_PROCESSOR={'aarch64' if arch == ARCH_ARM64 else 'x86_64'}",
            f"-DCMAKE_C_COMPILER={linux_toolchain(arch)}gcc",
            f"-DCMAKE_CXX_COMPILER={linux_toolchain(arch)}g++",
        ]
    elif platform == OS_ANDROID:
        ndk = os.getenv("ANDROID_NDK_ROOT") or os.getenv("ANDROID_NDK")
        abi = "arm64-v8a" if arch == ARCH_ARM64 else "armeabi-v7a"
        cmd += [
            f"-DCMAKE_TOOLCHAIN_FILE={ndk}/build/cmake/android.toolchain.cmake",
            f"-DANDROID_ABI={abi}",
            f"-DANDROID_PLATFORM=android-{ANDROID_API_LEVEL}",
        ]
    elif platform == OS_WEB:
        cmd.insert(0, "emcmake")

    if subprocess.run(cmd, cwd=build_dir).returncode != 0:
        print("Error: libressl cmake configure failed!")
        sys.exit(1)
    elif subprocess.run(["make", f"-j{THREADS}"], cwd=build_dir).returncode != 0:
        print("Error: libressl compile failed!")
        sys.exit(1)
    elif subprocess.run(["make", "install"], cwd=build_dir).returncode != 0:
        print("Error: libressl install failed!")
        sys.exit(1)
    print("libressl compilation finished!")


def install_ffnvcodec() -> None:
    # Installs the NVDEC headers and their ffnvcodec.pc into PREFIX. FFmpeg loads the driver at runtime.
    subprocess.run(["make", "install", f"PREFIX={PREFIX}"], cwd=f"{THIRDPARTY}/nv-codec-headers", check=True)


def install_va_loader(toolchain: str) -> None:
    # Installs the libva headers, va_loader as libgozen_va.a and the libva and libva-drm pkg-config files
    # naming it into PREFIX. FFmpeg's VAAPI then loads the system libva at runtime.
    include_dir = f"{PREFIX}/include/va"
    lib_dir = f"{PREFIX}/lib"
    os.makedirs(include_dir, exist_ok=True)
    os.makedirs(f"{lib_dir}/pkgconfig", exist_ok=True)

    for header in os.listdir(f"{THIRDPARTY}/libva/va"):
        if header.endswith(".h"):
            shutil.copy2(f"{THIRDPARTY}/libva/va/{header}", include_dir)
    shutil.copy2(f"{THIRDPARTY}/libva/va/drm/va_drm.h", include_dir)

    with open(f"{THIRDPARTY}/libva/meson.build") as f:
        meson = f.read()
    major, minor, micro = (
        re.search(rf"va_api_{part}_version = (\d+)", meson).group(1) for part in ("major", "minor", "micro")
    )
    version = f"{major}.{minor}.{micro}"
    with open(f"{THIRDPARTY}/libva/va/va_version.h.in") as f:
        template = f.read()
    for key, value in (("MAJOR", major), ("MINOR", minor), ("MICRO", micro), ("", version)):
        template = template.replace(f"@VA_API_{key}_VERSION@" if key else "@VA_API_VERSION@", value)
    with open(f"{include_dir}/va_version.h", "w") as f:
        f.write(template)

    obj = f"{lib_dir}/va_loader.o"
    subprocess.run(
        [f"{toolchain}gcc", "-O2", "-fPIC", "-fvisibility=hidden", f"-I{PREFIX}/include", "-c", "./va_loader/va_loader.c", "-o", obj],
        check=True,
    )
    subprocess.run([f"{toolchain}ar", "rcs", f"{lib_dir}/libgozen_va.a", obj], check=True)
    os.remove(obj)

    for name, libs in (("libva", "-L${libdir} -lgozen_va -ldl -lpthread"), ("libva-drm", "")):
        with open(f"{lib_dir}/pkgconfig/{name}.pc", "w") as f:
            f.write(
                f"prefix={PREFIX}\nlibdir=${{prefix}}/lib\nincludedir=${{prefix}}/include\n\n"
                f"Name: {name}\nDescription: GDE GoZen loader of the system {name}\nVersion: {version}\n"
                f"Requires: {'libva' if name == 'libva-drm' else ''}\nLibs: {libs}\nCflags: -I${{includedir}}\n"
            )


def compile_ffmpeg(platform: str, arch: str) -> None:
    # Starts from an empty install prefix and FFmpeg build directory for every target.
    print("Cleaning FFmpeg...")
    shutil.rmtree(PREFIX, ignore_errors=True)
    shutil.rmtree(FFMPEG_BUILD, ignore_errors=True)

    if platform == OS_LINUX:
        compile_ffmpeg_linux(arch)
    elif platform == OS_WINDOWS:
        compile_ffmpeg_windows(arch)
    elif platform == OS_MACOS:
        compile_ffmpeg_macos(arch)
    elif platform == OS_ANDROID:
        compile_ffmpeg_android(arch)
    elif platform == OS_WEB:
        compile_ffmpeg_web(arch)

    # Every compile_ffmpeg_* exits on failure, so reaching here means PREFIX is valid for this target.
    with open(FFMPEG_TARGET_STAMP, "w") as f:
        f.write(f"{platform}.{arch}")


def compile_ffmpeg_linux(arch: str) -> None:
    os.makedirs(FFMPEG_BUILD, exist_ok=True)
    print("Configuring FFmpeg for Linux ...")
    os.environ["PKG_CONFIG_LIBDIR"] = f"{PREFIX}/lib/pkgconfig:{PREFIX}/lib64/pkgconfig"
    os.environ["PKG_CONFIG_PATH"] = os.environ["PKG_CONFIG_LIBDIR"]
    toolchain = linux_toolchain(arch)
    compile_libvpx(OS_LINUX, arch)
    compile_libaom(OS_LINUX, arch)
    compile_libressl(OS_LINUX, arch)
    install_ffnvcodec()
    install_va_loader(toolchain)
    shutil.copytree(f"{THIRDPARTY}/vulkan-headers/include", f"{PREFIX}/include", dirs_exist_ok=True)
    cmd = [
        f"{THIRDPARTY}/ffmpeg/configure",
        f"--prefix={PREFIX}",
        "--disable-shared",
        "--enable-static",
        "--enable-pic",
        f"--arch={arch}",
        "--target-os=linux",
        "--enable-cross-compile",
        f"--cross-prefix={toolchain}",
        "--pkg-config=pkg-config",
        "--quiet",
        "--enable-pthreads",
        "--pkg-config-flags=--static",
        f"--extra-cflags=-fPIC -I{PREFIX}/include",
        "--enable-libvpx",
        "--enable-libtls",
        "--enable-vulkan",
        "--enable-nvdec",
    ]
    cmd += ENABLED_MODULES
    cmd += DISABLED_MODULES
    cmd += ["--enable-vaapi"]

    if subprocess.run(cmd, cwd=FFMPEG_BUILD).returncode != 0:
        print("Error: FFmpeg failed!")

    print("Compiling FFmpeg for Linux ...")
    if (
        subprocess.run(["make", f"-j{THREADS}"], cwd=FFMPEG_BUILD, check=True).returncode
        != 0
    ):
        print("Error: FFmpeg failed!")
        sys.exit(1)
    if subprocess.run(["make", "install"], cwd=FFMPEG_BUILD, check=True).returncode != 0:
        print("Error: FFmpeg failed!")
        sys.exit(1)

    print(
        "Copying static external libraries to build/install/lib to force static linking..."
    )
    libs_to_static = ["vpx", "aom"]
    for lib in libs_to_static:
        try:
            libdir = subprocess.check_output(
                ["pkg-config", "--variable=libdir", lib], text=True
            ).strip()
            if libdir:
                lib_a = os.path.join(libdir, f"lib{lib}.a")
                dst = f"{PREFIX}/lib"
                if os.path.exists(lib_a):
                    if os.path.abspath(lib_a) != os.path.abspath(
                        os.path.join(dst, f"lib{lib}.a")
                    ):
                        shutil.copy2(lib_a, dst)
                        print(f"Copied {lib_a} to {dst} to ensure static linking")
                    else:
                        print(f"{lib_a} already in place, skipping copy.")
                else:
                    print(
                        f"Warning: {lib_a} not found. GDExtension may dynamically link {lib}."
                    )
        except subprocess.SubprocessError:
            print(f"Warning: pkg-config failed for {lib}.")

    print("Compiling FFmpeg for Linux finished!")


def compile_ffmpeg_windows(arch: str) -> None:
    os.makedirs(FFMPEG_BUILD, exist_ok=True)
    print(f"Configuring FFmpeg for Windows ({arch}) ...")
    toolchain = "i686" if arch == ARCH_X86_32 else "x86_64"
    ffmpeg_arch = "x86" if arch == ARCH_X86_32 else "x86_64"
    os.environ["PKG_CONFIG_LIBDIR"] = (
        f"{PREFIX}/lib/pkgconfig:{PREFIX}/lib64/pkgconfig:/usr/{toolchain}-w64-mingw32/lib/pkgconfig"
    )
    os.environ["PKG_CONFIG_PATH"] = (
        f"{PREFIX}/lib/pkgconfig:{PREFIX}/lib64/pkgconfig:/usr/{toolchain}-w64-mingw32/lib/pkgconfig"
    )
    compile_libvpx(OS_WINDOWS, arch)
    compile_libaom(OS_WINDOWS, arch)
    install_ffnvcodec()

    cmd = [
        f"{THIRDPARTY}/ffmpeg/configure",
        "--pkg-config=pkg-config",
        f"--prefix={PREFIX}",
        "--disable-shared",
        "--enable-static",
        "--enable-pic",
        f"--arch={ffmpeg_arch}",
        "--target-os=mingw32",
        "--enable-cross-compile",
        f"--cross-prefix={toolchain}-w64-mingw32-",
        "--quiet",
        "--pkg-config-flags=--static",
        "--extra-libs=-lpthread",
        "--extra-ldflags=-static",
        "--extra-cflags=-fPIC",
        "--enable-libvpx",
        "--enable-schannel",
        "--enable-d3d11va",
        "--enable-dxva2",
        "--enable-d3d12va",
        "--enable-nvdec",
    ]
    cmd += ENABLED_MODULES
    cmd += DISABLED_MODULES

    result = subprocess.run(cmd, cwd=FFMPEG_BUILD)
    if result.returncode != 0:
        print("Error: FFmpeg failed!")

    print("Compiling FFmpeg for Windows ...")
    if subprocess.run(["make", f"-j{THREADS}"], cwd=FFMPEG_BUILD).returncode != 0:
        print("Error: FFmpeg failed!")
        sys.exit(1)
    if subprocess.run(["make", "install"], cwd=FFMPEG_BUILD).returncode != 0:
        print("Error: FFmpeg failed!")
        sys.exit(1)

    print("Compiling FFmpeg for Windows finished!")


def compile_ffmpeg_macos(arch: str) -> None:
    os.makedirs(FFMPEG_BUILD, exist_ok=True)
    print("Configuring FFmpeg for MacOS ...")
    os.environ["PKG_CONFIG_PATH"] = (
        f"{PREFIX}/lib/pkgconfig:{PREFIX}/lib64/pkgconfig:"
        + os.environ.get("PKG_CONFIG_PATH", "")
    )
    compile_libvpx(OS_MACOS, arch)
    compile_libaom(OS_MACOS, arch)
    cmd = [
        f"{THIRDPARTY}/ffmpeg/configure",
        f"--prefix={PREFIX}",
        "--disable-shared",
        "--enable-static",
        "--enable-pic",
        "--disable-asm",
        f"--arch={arch}",
        "--quiet",
        "--pkg-config-flags=--static",
        "--extra-ldflags=-mmacosx-version-min=10.13",
        "--extra-cflags=-fPIC -mmacosx-version-min=10.13",
        "--disable-lzma",
        "--enable-libvpx",
        "--enable-securetransport",
    ]
    cmd += ENABLED_MODULES
    cmd += DISABLED_MODULES
    cmd += HWACCELS_DISABLED

    result = subprocess.run(cmd, cwd=FFMPEG_BUILD)
    if result.returncode != 0:
        print("Error: FFmpeg failed!")

    print("Compiling FFmpeg for MacOS ...")
    if (
        subprocess.run(["make", f"-j{THREADS}"], cwd=FFMPEG_BUILD, check=True).returncode
        != 0
    ):
        print("Error: FFmpeg failed!")
        sys.exit(1)
    if subprocess.run(["make", "install"], cwd=FFMPEG_BUILD, check=True).returncode != 0:
        print("Error: FFmpeg failed!")
        sys.exit(1)

    print(
        "Copying static external libraries to build/install/lib to force static linking..."
    )
    libs_to_static = ["vpx", "aom"]
    for lib in libs_to_static:
        try:
            libdir = subprocess.check_output(
                ["pkg-config", "--variable=libdir", lib], text=True
            ).strip()
            if libdir:
                lib_a = os.path.join(libdir, f"lib{lib}.a")
                dst = f"{PREFIX}/lib"
                if os.path.exists(lib_a):
                    if os.path.abspath(lib_a) != os.path.abspath(
                        os.path.join(dst, f"lib{lib}.a")
                    ):
                        shutil.copy2(lib_a, dst)
                        print(f"Copied {lib_a} to {dst} to ensure static linking")
                    else:
                        print(f"{lib_a} already in place, skipping copy.")
                else:
                    print(
                        f"Warning: {lib_a} not found. GDExtension may dynamically link {lib}."
                    )
        except subprocess.SubprocessError:
            print(f"Warning: pkg-config failed for {lib}.")

    print("Compiling FFmpeg for MacOS finished!")


def compile_ffmpeg_android(arch: str) -> None:
    os.makedirs(FFMPEG_BUILD, exist_ok=True)
    print("Configuring FFmpeg for Android ...")
    ndk = os.getenv("ANDROID_NDK_ROOT")

    if not ndk:
        ndk = os.getenv("ANDROID_NDK")
    if not ndk or not os.path.isdir(ndk):
        print("ANDROID_NDK(_ROOT) environment variable is not set or invalid!")
        sys.exit(1)

    # Getting correct settings.
    host_tag: str = get_ndk_host_tag()
    target_arch: str = ""
    arch_flags: str = ""
    ffmpeg_arch: str = ""
    strip_tool: str = ""

    if arch == ARCH_ARM64:
        target_arch = "aarch64-linux-android"
        arch_flags = "-march=armv8-a"
        ffmpeg_arch = "aarch64"
    else:  # armv7a
        target_arch = "armv7a-linux-androideabi"
        arch_flags = "-march=armv7-a -mfloat-abi=softfp -mfpu=neon"
        ffmpeg_arch = "arm"

    main_folder: str = f"{ndk}/toolchains/llvm/prebuilt/{host_tag}"
    toolchain_bin: str = f"{main_folder}/bin"
    toolchain_sysroot: str = f"{main_folder}/sysroot"
    cc: str = f"{toolchain_bin}/{target_arch}{ANDROID_API_LEVEL}-clang"
    cxx: str = f"{toolchain_bin}/{target_arch}{ANDROID_API_LEVEL}-clangxx"
    strip_tool: str = f"{toolchain_bin}/llvm-strip"

    pkg_config_dirs = f"{PREFIX}/lib/pkgconfig:{PREFIX}/lib64/pkgconfig"
    os.environ["PKG_CONFIG_LIBDIR"] = pkg_config_dirs
    os.environ["PKG_CONFIG_PATH"] = pkg_config_dirs
    os.environ.pop("PKG_CONFIG_SYSROOT_DIR", None)

    compile_libvpx(OS_ANDROID, arch)
    compile_libaom(OS_ANDROID, arch)
    compile_libressl(OS_ANDROID, arch)
    cmd = [
        f"{THIRDPARTY}/ffmpeg/configure",
        f"--prefix={PREFIX}",
        "--pkg-config-flags=--static",
        "--disable-shared",
        "--enable-static",
        "--enable-pic",
        f"--arch={ffmpeg_arch}",
        "--target-os=android",
        "--enable-pic",
        "--enable-cross-compile",
        f"--cc={cc}",
        f"--cxx={cxx}",
        f"--sysroot={toolchain_sysroot}",
        f"--strip={strip_tool}",
        "--extra-cflags=-fPIC",
        f"--extra-ldflags={arch_flags}",
        # Adding decoders
        "--enable-decoder=aac",
        "--enable-decoder=aac_latm",
        "--enable-decoder=mp3",
        "--enable-decoder=mp3float",
        "--enable-decoder=pcm_s16le",
        "--enable-decoder=opus",
        "--enable-decoder=vorbis",
        # Adding parsers
        "--enable-parser=aac",
        "--enable-parser=aac_latm",
        "--enable-parser=mpegaudio",
        "--enable-parser=opus",
        "--enable-parser=vorbis",
        "--enable-libvpx",
        "--enable-libtls",
        "--enable-jni",
        "--enable-mediacodec",
        "--disable-vulkan",
    ]
    cmd += ENABLED_MODULES
    cmd += DISABLED_MODULES

    result = subprocess.run(cmd, cwd=FFMPEG_BUILD)
    if result.returncode != 0:
        print("Error: FFmpeg failed!")

    print("Compiling FFmpeg for Android ...")
    if (
        subprocess.run(["make", f"-j{THREADS}"], cwd=FFMPEG_BUILD, check=True).returncode
        != 0
    ):
        print("Error: FFmpeg failed!")
        sys.exit(1)
    if subprocess.run(["make", "install"], cwd=FFMPEG_BUILD, check=True).returncode != 0:
        print("Error: FFmpeg failed!")
        sys.exit(1)

    print("Compiling FFmpeg for Android finished!")


def activate_emsdk() -> None:
    print("Install/activate emsdk ...")
    emsdk = f"{THIRDPARTY}/emsdk"
    subprocess.run([f"{emsdk}/emsdk", "install", EMSCRIPTEN_VERSION], check=True)
    subprocess.run([f"{emsdk}/emsdk", "activate", EMSCRIPTEN_VERSION], check=True)

    emsdk_output = subprocess.check_output(
        ["bash", "-c", f"source {emsdk}/emsdk_env.sh && env"], text=True
    )

    for line in emsdk_output.splitlines():
        key, _, value = line.partition("=")
        os.environ[key] = value


def compile_ffmpeg_web(arch: str) -> None:
    os.makedirs(FFMPEG_BUILD, exist_ok=True)
    # NOTE: No C# support yet for web builds.
    # emconfigure replaces PKG_CONFIG_PATH with EM_PKG_CONFIG_PATH.
    os.environ["EM_PKG_CONFIG_PATH"] = f"{PREFIX}/lib/pkgconfig:{PREFIX}/lib64/pkgconfig"
    compile_libvpx(OS_WEB, arch)
    compile_libaom(OS_WEB, arch)
    compile_libressl(OS_WEB, arch)

    print("Configuring FFmpeg for Web ...")

    cmd = [
        "emconfigure",
        f"{THIRDPARTY}/ffmpeg/configure",
        "--cc=emcc",
        "--cxx=em++",
        "--ar=emar",
        "--ranlib=emranlib",
        "--nm=emnm",
        "--enable-static",
        "--disable-shared",
        f"--prefix={PREFIX}",
        "--pkg-config-flags=--static",
        "--enable-cross-compile",
        "--target-os=none",
        "--arch=wasm32",
        "--cpu=generic",
        "--disable-asm",
        "--extra-cflags=-O3 -msimd128 -DNDEBUG -pthread -sUSE_PTHREADS=1 -sASYNCIFY=1 -fPIC",
        "--extra-ldflags=-O3 -msimd128 -pthread -sUSE_PTHREADS=1 -sALLOW_MEMORY_GROWTH=1 -sASYNCIFY=1 -fPIC -sWASM_BIGINT=1",
        "--enable-pic",
        "--enable-small",
        "--disable-everything",
        "--enable-avcodec",
        "--enable-avformat",
        "--enable-avutil",
        "--enable-swscale",
        "--enable-swresample",
        "--enable-network",
        "--enable-demuxer=mov,mp4,m4a,3gp,3g2,mj2",
        "--enable-demuxer=matroska,webm",
        "--enable-demuxer=aac",
        "--enable-decoder=vp9",
        "--enable-decoder=h264",
        "--enable-decoder=opus",
        "--enable-decoder=pcm_s16le",
        "--enable-decoder=aac",
        "--enable-parser=h264",
        "--enable-parser=aac",
        "--enable-parser=opus",
        "--enable-parser=vorbis",
        "--enable-parser=mpegaudio",
        "--enable-parser=vp9",
        "--enable-bsf=h264_mp4toannexb",
        "--enable-bsf=aac_adtstoasc",
        "--enable-bsf=extract_extradata",
        "--enable-bsf=noise",
        "--enable-protocol=file,http",
        "--enable-libvpx",
        "--enable-libaom",
        "--enable-libtls",
        # Animated images support
        "--enable-demuxer=gif",
        "--enable-decoder=gif",
        "--enable-demuxer=apng",
        "--enable-decoder=apng",
        "--enable-demuxer=image2",
        "--enable-demuxer=image2pipe",
    ]
    cmd += DISABLED_MODULES
    cmd += HWACCELS_DISABLED

    print(f"Running cmd: {cmd}")
    result = subprocess.run(cmd, cwd=FFMPEG_BUILD, check=True)
    if result.returncode != 0:
        print("Error: FFmpeg configure failed for Emscripten!")
        sys.exit(1)

    print("Compiling FFmpeg for Web (using emmake)...")
    if (
        subprocess.run(
            ["emmake", "make", f"-j{THREADS}"], cwd=FFMPEG_BUILD, check=True
        ).returncode
        != 0
    ):
        print("Error: FFmpeg failed!")
        sys.exit(1)
    if (
        subprocess.run(
            ["emmake", "make", "install"], cwd=FFMPEG_BUILD, check=True
        ).returncode
        != 0
    ):
        print("Error: FFmpeg failed!")
        sys.exit(1)

    print("Compiling FFmpeg for Web finished!")


def _fail(reason: str) -> None:
    print("")
    print("v===========================v")
    print("| GDE GoZen build FAILED    |")
    print("^===========================^")
    print(reason)
    sys.exit(1)


def main():
    print("v===================v")
    print("| GDE GoZen builder |")
    print("^===================^")

    if sys.version_info < (3, 10):
        print("Python 3.10+ is required to run this script!")
        sys.exit(2)

    if os_platform.system() == "Windows":
        print("Building on a Windows host is not supported: run this script on Linux.")
        sys.exit(3)

    # Arm64 isn"t supported yet by mingw for Windows, so x86_64 only.
    title_arch: str = "Choose architecture"
    platform: str = OS_LINUX
    arch: str = ARCH_X86_64

    match _print_options(
        "Select platform", [OS_LINUX, OS_WINDOWS, OS_MACOS, OS_ANDROID, OS_WEB]
    ):
        case 2:
            platform = OS_WINDOWS
            if _print_options(title_arch, [ARCH_X86_64, ARCH_X86_32]) == 2:
                arch = ARCH_X86_32
            else:
                arch = ARCH_X86_64
        case 3:
            platform = OS_MACOS
            if _print_options(title_arch, [ARCH_ARM64, ARCH_X86_64]) == 2:
                arch = ARCH_X86_64
            else:
                arch = ARCH_ARM64
        case 4:
            platform = OS_ANDROID

            if _print_options(title_arch, [ARCH_ARM64, ARCH_ARMV7A]) == 2:
                arch = ARCH_ARMV7A
            else:
                arch = ARCH_ARM64
        case 5:
            platform = OS_WEB
            arch = ARCH_WASM32
        case _:  # Linux
            if _print_options(title_arch, [ARCH_X86_64, ARCH_ARM64]) == 2:
                arch = ARCH_ARM64

    target: str = TARGET_DEV
    if _print_options("Select target", [TARGET_DEV, TARGET_RELEASE]) == 2:
        target = TARGET_RELEASE

    clean_scons = False
    if _print_options("Clean Scons?", ["yes", "no"]) == 1:
        clean_scons = True

    if platform == OS_WEB:
        activate_emsdk()

    if _print_options("(Re)compile ffmpeg?", ["yes", "no"]) == 1:
        compile_ffmpeg(platform, arch)
    elif os.path.exists(FFMPEG_TARGET_STAMP):
        # Refuse before scons runs: linking against another target's FFmpeg fails only after
        # scons has already removed the previous library.
        with open(FFMPEG_TARGET_STAMP) as f:
            built_for = f.read().strip()
        if built_for != f"{platform}.{arch}":
            _fail(f"build/install was built for {built_for}, not {platform}.{arch}; recompile FFmpeg")


    if platform == OS_LINUX:
        linux_toolchain(arch)

    # Godot requires arm32 instead of armv7a.
    if arch == ARCH_ARMV7A:
        arch = "arm32"

    env = os.environ.copy()
    cmd = [
        "scons",
        f"-j{THREADS}",
        f"target=template_{target}",
        f"platform={platform}",
        f"arch={arch}",
        f"api_version={GODOT_API_VERSION}",
    ]

    if platform == OS_ANDROID:
        # We need to check if ANDROID_HOME is set to the sdk folder.
        if os.getenv("ANDROID_HOME") is None:
            if os_platform.system() == "Linux":
                print("Linux detected for setting ANDROID_HOME")
                env["ANDROID_HOME"] = os.getenv("ANDROID_HOME", ANDROID_SDK_PATH)

    if clean_scons:
        clean_cmd = [
            "scons",
            "--clean",
            f"-j{THREADS}",
            f"target=template_{target}",
            f"platform={platform}",
            f"arch={arch}",
            f"api_version={GODOT_API_VERSION}",
        ]
        subprocess.run(clean_cmd, cwd="./", env=env)

    if subprocess.run(cmd, cwd="./", env=env).returncode != 0:
        _fail("scons failed")

    print("")
    print("v=========================v")
    print("| Done building GDE GoZen |")
    print("^=========================^")
    print("")


if __name__ == "__main__":
    main()
