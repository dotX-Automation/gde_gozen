#!/usr/bin/env python
import os
import platform as os_platform


LIBS_COMMON = ["avformat", "avcodec", "swscale", "swresample", "avutil"]
BIN_DIR = "addons/gde_gozen/bin"
# Install prefix of FFmpeg and the libraries it links, which build.py fills.
PREFIX = "build/install"

march_flags = {"x86_64": "x86-64", "arm64": "armv8-a"}

env = SConscript("thirdparty/godot_cpp/SConstruct")
env.Append(CPPPATH=["src"])
env_suffix = env["suffix"]
env_shlibsuffix = env["SHLIBSUFFIX"]

jobs = ARGUMENTS.get("jobs", 4)
platform = ARGUMENTS.get("platform", "linux")
arch = ARGUMENTS.get("arch", "x86_64")
target = ARGUMENTS.get("target", "template_debug").split("_")[-1]
libpath = f"{BIN_DIR}/libgozen{env_suffix}{env_shlibsuffix}"


if "linux" in platform:
    # Tools of the buildroot SDK that build.py installs: GCC 15.2 against glibc 2.34.
    triple = ("aarch64" if arch == "arm64" else "x86_64") + "-godot-linux-gnu"
    toolchain = f"build/buildroot/{triple}_sdk-buildroot/bin/{triple}-"
    env["CC"] = toolchain + "gcc"
    env["CXX"] = toolchain + "g++"
    env["LINK"] = toolchain + "g++"
    env["AR"] = toolchain + "ar"
    env["RANLIB"] = toolchain + "ranlib"

    env.Append(
        LINKFLAGS=["-static-libstdc++", "-Wl,--no-undefined", "-Wl,-Bsymbolic"],
        CCFLAGS=[f"-march={march_flags[arch]}"],
        CPPFLAGS=[f"-I{PREFIX}", f"-I{PREFIX}/include"],
        LIBPATH=[f"{PREFIX}/lib", f"{PREFIX}/lib64"],
        LIBS=LIBS_COMMON,
    )
    env.Append(LIBS=["tls", "ssl", "crypto", "vpx", "aom"])

    env.Append(LIBS=["gozen_va", "z", "m", "pthread", "dl"])
elif "windows" in platform:
    env.Append(LINKFLAGS=["-static"], LIBS=LIBS_COMMON)

    env.Append(LIBS=["vpx", "aom"])
    env.Append(
        CPPPATH=[f"{PREFIX}/include"],
        LIBPATH=[f"{PREFIX}/lib", f"{PREFIX}/lib64"],
        LIBS=["ws2_32", "bcrypt", "ncrypt", "crypt32", "secur32", "shlwapi", "mfuuid", "strmiids", "ole32", "z"],
    )
elif "macos" in platform:
    # NOTE: MacOS can only be build on a MacOS machine!
    if arch == "x86_64":
        env.Append(CCFLAGS=["-arch", "x86_64"], LINKFLAGS=["-arch", "x86_64"])
    elif arch == "arm64":
        env.Append(CCFLAGS=["-arch", "arm64"], LINKFLAGS=["-arch", "arm64"])

    env.Append(
        CPPPATH=[f"{PREFIX}/include"],
        LIBPATH=[
            f"{PREFIX}/lib",
            f"{PREFIX}/lib64",
            "/usr/local/lib",
            "/opt/homebrew/lib",
        ],
        LIBS=LIBS_COMMON,
        LINKFLAGS=[  # macOS-specific linking flags
            "-stdlib=libc++",
            "-framework",
            "CoreFoundation",
            "-framework",
            "CoreVideo",
            "-framework",
            "CoreMedia",
            "-framework",
            "AVFoundation",
            "-framework",
            "Security",  # Often needed by static FFmpeg
            "-framework",
            "AudioToolbox",
        ],  # Often needed by static FFmpeg
    )
    env.Append(LIBS=["vpx", "aom"])
    env.Append(LIBS=["z", "iconv", "m", "pthread"])
elif "android" in platform:
    if arch == "arm64":
        env.Append(CCFLAGS=["-march=armv8-a"])
    elif arch == "armv7a":
        env.Append(CCFLAGS=["-march=armv7-a", "-mfloat-abi=softfp", "-mfpu=neon"])

    env.Append(
        LINKFLAGS=["-static-libstdc++", "-Wl,--no-undefined", "-Wl,-Bsymbolic"],
        CPPFLAGS=[f"-I{PREFIX}", f"-I{PREFIX}/include"],
        LIBPATH=[f"{PREFIX}/lib", f"{PREFIX}/lib64"],
        LIBS=LIBS_COMMON,
    )

    env.Append(LIBS=["tls", "ssl", "crypto", "vpx", "aom"])
    env.Append(LIBS=["z", "m", "log", "mediandk", "android"])
elif "web" in platform:
    env.Append(
        CPPPATH=[f"{PREFIX}/include"],
        LIBPATH=[f"{PREFIX}/lib", f"{PREFIX}/lib64"],
        LIBS=LIBS_COMMON,
        CCFLAGS=["-pthread"],
        LINKFLAGS=[
            "-pthread",
            "-sUSE_PTHREADS=1",
            "-sSHARED_MEMORY=1",
            "-sALLOW_MEMORY_GROWTH=1",
            "-sSIDE_MODULE=1",
        ],
    )
    env.Append(LIBS=["tls", "ssl", "crypto", "vpx", "aom"])
else:
    print(f"Warning: Unsupported platform '{platform}' in SConstruct.")


# Godot compiling stuff, the object files and the SCons database under build/
SConsignFile("build/.sconsign")
VariantDir("build/obj", "src", duplicate=0)
src = Glob("build/obj/*.cpp")
sharedlib = env.SharedLibrary(libpath, src)
Default(sharedlib)
