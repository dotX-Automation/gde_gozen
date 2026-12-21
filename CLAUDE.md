# Project

## Description

This project is a fork of the gde_gozen C++ GDExtension, which brings FFmpeg media playback into Godot 4.x. The upstream is `VoylinsGamedevJourney/gde_gozen` (the `upstream` remote), and the sync history lives in git, not here.

The extension's **main use case is HMI applications showing realtime RTSP video with optional audio**. Audio-only scenarios and local media files are secondary or future uses: design for live streaming first, but keep the doors open for finite and local sources. The target hosts are **Linux laptops and desktops** first, hybrid laptops with an integrated and a dedicated GPU included, then embedded systems.

## Structure

```text
./
├── .github/            # github related files [not relevant]
├── .vscode/            # VSCode configurations [not relevant]
├── assets/             # project logos [not relevant]
├── thirdparty/         # external submodules [not relevant]
│   ├── emsdk/          # Emscripten SDK, installs the SDK into itself
│   ├── ffmpeg/
│   ├── godot_cpp/      # builds its bin/ and gen/ in place
│   ├── libaom/
│   ├── libva/          # headers only
│   ├── libvpx/
│   ├── nv-codec-headers/
│   └── vulkan-headers/
├── build/              # every other generated file (gitignored, delete it to start over)
│   ├── buildroot/      # Godot buildroot SDKs build.py downloads for the Linux targets
│   ├── install/        # install prefix of FFmpeg and the libraries it links, one target at a time
│   ├── obj/            # SCons object files of src/ (and .sconsign.dblite next to it)
│   └── ...             # the LibreSSL download and the out-of-tree builds of FFmpeg, libvpx, libaom and LibreSSL
│
├── src/                # project C++ source code
├── tests/              # headless Godot test project, runners, RTSP tests and media generators (see tests/README.md)
├── va_loader/          # C loader of the system libva for FFmpeg's VAAPI (built by build.py)
│
├── addons/gde_gozen/   # THE deliverable: single canonical, copy-ready GDExtension addon
│                       #   (metadata + media_playback.gd + video_yuva_to_rgba.gdshader + flat bin/)
│   └── bin/            # build output: compiled libs, flat, all targets by filename (gitignored)
│
├── build.py            # Python build script, one target per run (Linux host, macOS for the macOS targets)
├── build.sh            # runs build.py for every target
├── SConstruct          # file required by scons
├── README.md           # upstream readme [not important]
│
└── CLAUDE.md           # this file
```

## Instructions

Do not make branches or commits. Leave that to me.

This `CLAUDE.md` is the single source of truth for project state: record project-specific state here.

- **Keep it minimal, noise-free, and clutter-free.** Describe the *current* state, not the history of how it got there: git already holds the changelog. Drop task-completion play-by-play, dates, review verdicts, and subagent bookkeeping.
- **Edit statements in place.** When something changes, rewrite the affected line: never append a contradicting note or leave strikethrough trails.
- **Favor durable facts.** Prefer what stays relevant for future work over one-off fixes and transient details; trim noise, but keep the design principles that guide development.
- **The public bound API is actively reshaped** when it improves clarity (owner-directed): coordinate API changes with the owner. Example projects may lag.

Formatting:

- One paragraph per line, never hard-wrapped, and a blank line between paragraphs and around every heading, list and table.
- Backticks for code, paths, and identifiers; **bold** for a key term on first mention.
- Short bulleted lists for enumerable facts, tables for items with several attributes, plain prose otherwise.

## Build

- `compatibility_minimum = 4.8` (target runtime 4.8-stable). The extension builds against godot-cpp `10.0.1-stable` (the v10.x line), which versions independently from Godot and takes the target Godot API from the `api_version` SCons option (no default): `build.py` passes `api_version=4.8` (`GODOT_API_VERSION`, kept in sync with `compatibility_minimum`).
- Bundled dependencies: FFmpeg `n8.1.4` (submodule on `release/8.1`), libaom `v3.15.3` and libvpx `v1.17.0` (submodules), LibreSSL `4.4.1` (a tarball `build.py` downloads, the TLS backend on Linux, Android and web; Windows uses Schannel). Header-only submodules that `build.py` installs into `build/install`: nv-codec-headers `n12.1.14.1` (NVDEC needs an NVIDIA driver ≥ 530.41 on Linux, ≥ 531.61 on Windows), libva `2.24.1` and Vulkan-Headers `v1.4.341` (FFmpeg 8.1 needs `VK_KHR_portability_subset`, which later headers drop).
- FFmpeg builds with its assembly on Linux, Windows and Android (NEON on ARM), while macOS and web keep `--disable-asm`. Linking the static FFmpeg into the shared library needs `-Wl,-Bsymbolic` (its x86 assembly addresses C constants PC-relative), and `-Wl,--no-undefined` turns a missing symbol into a link error instead of a load failure.
- libaom builds with runtime CPU detection on Android arm64 (a build without it assumes SVE2, which crashed a Snapdragon 8 Gen 2), while armv7a keeps it off (it would need the NDK cpufeatures library).
- The Linux targets build with Godot's buildroot SDK (`BUILDROOT_RELEASE`, GCC 15.2 against glibc 2.34, the floor of Godot 4.8's own Linux builds), which `build.py` downloads, checks against `BUILDROOT_SHA256`, extracts and relocates into `build/buildroot/` (stamped `.gozen_relocated` once done), and `SConstruct` uses its tools by path. The libraries need glibc 2.34 and only `libz`, `libm`, `libc` and the loader. They load and decode on Rocky Linux 9 (glibc 2.34) and Ubuntu 22.04, and the arm64 one under `qemu-aarch64` and on a Raspberry Pi 4 with the official Godot 4.8 arm64 binary.
- The web target (`libgozen.web.template_debug.wasm32.wasm`, a side module) builds with Emscripten `EMSCRIPTEN_VERSION` (`6.0.12`, the version Godot 4.8 builds its web templates with and its minimum for dlink with threads), installed by the `emsdk` submodule (`7.0.5`). It is built with pthreads and shared memory, so an export needs Godot's threaded `web_dlink` template and cross-origin isolation headers. Its FFmpeg (`--disable-everything` plus an explicit list) decodes only H.264, VP9 (FFmpeg's decoder, no alpha) and GIF video and AAC, Opus and PCM s16le audio, from MP4/MOV, Matroska/WebM, AAC and image sequences over `file` and `http` (no RTSP, no HTTPS). It has no zlib, so `configure` silently drops the requested APNG decoder, and no component uses the libvpx, libaom and LibreSSL it builds. The README documents these limits, and the target is kept as is: a browser cannot serve the RTSP use case.

`build.py` prompts five times (platform, arch, target, "Clean Scons?", "(Re)compile ffmpeg?"), and `_print_options` returns `int(input)`, where `1` is the first option. For Linux x86_64 debug:

- The first build of a target, or any build after a different target (`build/install` holds one target at a time), is `printf "1\n1\n1\n1\n1\n" | python3 build.py`: the last `1` recompiles FFmpeg for this target.
- Later builds of the same target answer `2` to the last prompt (`printf "1\n1\n1\n1\n2\n"`), the fast path that reuses `build/install`.
- Web has no arch prompt (`printf "5\n1\n1\n1\n"`), and `build.py` downloads and activates the Emscripten SDK into `thirdparty/emsdk/` on every web build.

`compile_ffmpeg` empties `build/install` and `build/ffmpeg`, then stamps `build/install/.gozen_target` with `<platform>.<arch>`, and skipping the recompile against a mismatched stamp aborts before scons runs (a failed link would otherwise cost the previous library, which scons removes first). Success prints `Done building GDE GoZen` (exit 0), any failure prints `GDE GoZen build FAILED` (exit 1), and `build.sh` (`set -eo pipefail`) stops at the first failed target. Output lands directly in `addons/gde_gozen/bin/`.

FFmpeg, libvpx, libaom and LibreSSL build out of tree in `build/`, which keeps the submodules clean. FFmpeg's and libvpx's `configure` refuse an out-of-tree build while their source tree holds an in-tree configuration (`make distclean` there first).

The Linux targets need no host compiler or headers beyond `nasm` (the SDK and the header submodules cover the rest), and the Windows targets need mingw-w64's D3D11, D3D12 and DXVA2 headers. `build.sh` cross-builds every platform except web and macOS (which needs a Mac), too heavy for iteration. The clangd `libavutil/avconfig.h` and `GDCLASS` squiggles are an IDE `includePath` issue, not build errors.

## Verification

The test project and its runners live in `tests/`: its `README.md` covers the requirements, the media generators, every test and the Windows, Android, live-USB and Raspberry Pi recipes. After any `.gdextension`, binary or addon change, run `GODOT=<godot 4.8> tests/refresh.sh` and then `tests/suite.sh` (after `tests/make_media.sh`, plus `tests/make_fault.sh` on an NVIDIA host). Running against a Godot **4.8** runtime confirms that the freshly built library loads and registers, and 4.8's `GDType` rejects a bound method that shadows an inherited one (such as `Resource.get_path`).

- Godot 4.8 segfaults at shutdown (exit 134) on the first import of a project that has not loaded the extension before, a Godot bug that a trivial godot-cpp extension reproduces, and a second import exits 0 (`refresh.sh` imports twice).
- `diff -r -x bin addons/gde_gozen tests/project/addons/gde_gozen` must report nothing: the shipped `.uid` files and `icon.svg.import` survive import unchanged.
- `tests/project/check.gd` asserts each class's own-method count against its `ClassDB::bind_method` count in `src/`, so update it with any API change.
- Acceptance: no `ERROR` and no FFmpeg thread-count warning on load or open. A trailing `resources still in use at exit` warning on `quit()` is an un-freed instance, benign.
- With `enable_debug()` the log names each decoder and device tried and says `downloaded from hardware frames` when the hardware decoded. Hardware and software output match exactly (a plane checksum), and without debug a host lacking a device or refusing a stream prints nothing.
- On a hybrid laptop the NVIDIA GPU sleeps when idle (`/sys/bus/pci/devices/<gpu>/power/runtime_status` reads `suspended`), and the first `cuInit` of a process wakes it in about 2 s, even with `CUDA_VISIBLE_DEVICES=`.
- The Linux glibc floor is checkable with `objdump -T <lib> | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -1` (2.34) and by running Godot 4.8 headless with the test project in `rockylinux/rockylinux:9-minimal` or `ubuntu:22.04` containers. The arm64 library runs on x86_64 under `qemu-aarch64 -L <aarch64 SDK sysroot>` (from `apt download qemu-user`) with the official Godot arm64 binary.
- `--check-only --script <file>` parse-checks a single script without a project.
- `MediaPlayback.close()` waits for the next audio mix when a playback existed, and the headless Dummy driver mixes every 93 ms (PulseAudio every 12 ms), so a headless check of the 50 ms `close()` budget depends on the mix phase, and a change in open timing alone can push it over.

These are load, decode and behavior tests: glass-to-glass latency and real RTSP playback are validated in an application that embeds the addon.

## Architecture

### Classes

Four bound classes sit over a shared FFmpeg core (`ffmpeg.*` and `ffmpeg_helpers.hpp`), with a GDScript player on top.

- **`GoZenVideo`** (`Resource`): a **manual pull-based frame decoder**, `open`, `seek_frame` and `next_frame` plus the `get_y/u/v/a_data()` planes, driven frame by frame from GDScript. One model serves local files and live sources (RTSP and HTTP via `set_headers`, AVIO for `res://`). It converts with swscale and opens its `AVFormatContext` video-only (`open_format_context(..., StreamMediaType::VIDEO, ...)`). It exposes only playback and render properties, no catalog. `get_resolution`, `get_width` and `get_height` are the **render** size (member `resolution`, while `src_resolution`, the SAR display size, stays internal). `duration` (`get_duration_us()`) is always in µs, the unit `frame_count` is estimated from, and only `av_stream->duration` is rescaled to the stream time base, when the stream lacks one (MKV) or the duration is bitrate-estimated. `get_media_path()` returns the opened path (`get_path` would shadow `Resource.get_path()` and fails to bind on 4.8).
- **`AudioStreamFFmpeg`** / **`AudioStreamFFmpegPlayback`**: the **streaming** audio path and the primary one for RTSP. It *is* a Godot `AudioStream`, so the audio server pulls `_mix_resampled` on the audio thread (free threaded mixing and resampling). Each playback owns a decode pipeline and a 1-second ring buffer, opened audio-only (`open_audio_pipeline`, `StreamMediaType::AUDIO`). Any failed steady-state read latches `is_stream_healthy()` false until the next seek or `open()` (a stopped RTSP publisher ends with `AVERROR_EOF`, not a timeout). The stream's own `InterruptState` covers `open()` only, and each playback reads on its own `playback_interrupt`, so `cancel()` never touches a running playback. No catalog.
- **`GoZenAudio`** (`Resource`): an **eager batch decoder**, `get_audio_data(...)` (S16 PCM `PackedByteArray`) and `get_audio_stream_wav(...)`, for **finite** sources only (it refuses live sources and points at `AudioStreamFFmpeg`). No metadata surface.
- **`GoZenMetadata`** (`Resource`, `gozen_metadata.*`): the **standalone media-catalog probe** and the single home of all media info. `open(path)` opens all stream types, fills a typed `MediaMetadata` snapshot via `populate_media_metadata`, then **releases the contexts immediately** (no live connection). Typed getters: `get_video/audio/subtitle_streams()`, per-stream `get_stream_codec/title/language/metadata`, video and audio intrinsics, chapters, durations in native µs.
- **Shared core**: `open_format_context(..., StreamMediaType restrict_to, ...)` is the one container open (options including `allowed_media_types`, `res://` through AVIO, `find_stream_info`, the interrupt callback), used by `open_audio_pipeline`, `GoZenVideo::open` and `GoZenMetadata::open`. `populate_media_metadata(AVFormatContext*, MediaMetadata&)` is the one catalog extractor (`GoZenMetadata` only) into the typed `MediaMetadata`, `StreamInfo` and `ChapterInfo`. It also holds `AudioDecodePipeline` (move-only RAII), `open_audio_pipeline`, `decode_audio_frame`, `flush_audio_resampler`, the `InterruptState` with `arm_deadline` and `install_interrupt_callback`, `FFmpeg::get_frame`, the `Unique*` RAII wrappers and the `BufferData` AVIO helpers.
- **`MediaPlayback`** (`addons/gde_gozen/media_playback.gd`, with `video_yuva_to_rgba.gdshader`): the first-party threaded player, one decode worker per instance, latency-first live playback, off-main audio-stream switching (`set_audio_stream`, `resync_audio`), HDR and Forward+ aware. `metadata` exposes the `GoZenMetadata` probe of the current open (main thread only, published through `_post()`, kept when the open fails after the probe and across reconnects, null from `close()`), and `MediaPlayback` has no catalog passthroughs of its own. `close()` never blocks on a timeout (it cancels whichever open or read is in flight), every `open()` resolves once (`media_opened` or `media_error`) unless closed first, the picture reports on `media_*` and the sound on its own `audio_*` signals, and a reconnect re-reads the video facts (textures follow a new resolution).

### Live sources

Live RTSP is fully interruptible and self-healing on both the video and audio paths: a tunable `network_timeout`, a sticky `cancel()` on `GoZenVideo`, `GoZenMetadata` and `AudioStreamFFmpeg` (a cancelled instance is dead, and a later `open()` fails at once), an `AVFormatContext` interrupt callback covering all blocking opens and reads, and GDScript-driven auto-reconnect in `MediaPlayback` (`reconnect_max_attempts`, `reconnect_delay`, infinite by default). Live A/V sync is deliberately **best-effort**: video and audio are two independent connections with no shared clock, bounded by video latest-wins and the audio ring buffer.

**Decoder threading** (`FFmpeg::enable_multithreading`, decided before `avcodec_open2`): a source is **live** when `nb_frames <= 0` and the container duration is unknown (`<= 0`) or bitrate-estimated, exactly the sources that end with `frame_count <= 0`, which is `MediaPlayback`'s live test. Live sources get slice threading or one thread (frame threading adds `thread_count - 1` frames of delay), finite ones keep frame threading, and `thread_count` is the processor count minus one, capped at 16 (FFmpeg's `MAX_AUTO_THREADS`).

A read that outlives its deadline fails even when libavformat returns a packet (`FFmpeg::get_frame` checks the interrupt callback): on a failed read `read_frame_internal` flushes the parsers and returns their buffered access unit (RTP H.264 is `AVSTREAM_PARSE_FULL`), which would otherwise show one stale frame per stall.

`AV_CODEC_FLAG_LOW_DELAY` is deliberately not set: in the bundled FFmpeg the H.264 and HEVC decoders ignore it except that it disables frame threading (`libavcodec/pthread.c`), which live already skips, and in the MPEG-1/2/4 and VC-1 decoders it drops B-frame reordering.

A live `open()` keeps its first decoded frame instead of ending with `seek_frame(0)`, which flushed the decoder (a second keyframe wait on hardware) and sent an RTSP PAUSE/PLAY. The packets `find_stream_info` buffered drain at decode speed instead.

### Hardware decoding

`GoZenVideo` decodes in hardware when it can, best-effort with a software fallback and on by default (`hardware_decoding`, `MediaPlayback.video_hardware_decoding`): NVDEC, VAAPI and Vulkan on Linux, NVDEC, D3D11VA, D3D12VA and DXVA2 on Windows, MediaCodec on Android, none on macOS and web. Every device loads its driver at runtime, so the libraries gain no link dependency (Android links the system `libmediandk` and `libandroid`). VAAPI goes through `va_loader`, which forwards FFmpeg's libva calls to the system `libva.so.2` and `libva-drm.so.2` it loads on first use: the system libva knows the distribution's driver path and loads drivers built against any libva up to its own, while a static libva fails drivers built against a newer one (Intel's iHD exports only `__vaDriverInit_1_22`). Mesa's ANV (Intel) hides Vulkan video behind `ANV_DEBUG=video-decode` (still in Mesa 26.2), so Intel on Linux decodes through VAAPI, which needs the iHD driver (`intel-media-va-driver`).

Design boundaries: every path ends on a working software decoder, probing logs nothing on a host without a GPU type, every blocking call is documented as such and the application picks the thread, and no driver or system library becomes a link-time dependency. Out of scope by decision: choosing a physical GPU from the application (maximum battery on a hybrid laptop is the OS's integrated-only mode), per-codec capability queries on desktop GPUs (a refusal shows when a video tries the stream), releasing devices automatically (idle timers, registry-level reference counting), Android's Java codec list, zero-copy rendering, and seamless resolution changes.

**Device registry** (`HwDevices`, `src/hw_devices.*`): one shared device per type, process-wide and thread-safe, each in the state `open`, `opening`, `failed` or `untried` with the name of its GPU or driver (the CUDA, Vulkan and VAAPI device names, the D3D adapter description, the Android decoder components). The application chooses the **device-type list** (default `HW_DEVICE_ORDER` filtered by the build's types: CUDA, D3D11VA, D3D12VA, DXVA2, VAAPI, Vulkan, MediaCodec), and no type outside it is opened (a type opened before it left the list stays open). A type opens on first use or through `open_hardware_devices()`, and a `failed` type is never retried until that call or `close_hardware_devices()`, which returns it to `untried`: a re-probe costs up to hundreds of milliseconds (a Vulkan instance per physical device) inside an `open()` that `MediaPlayback.close()` waits for. The registry lock is never held while a type opens: a thread that needs a type another thread is opening polls it every 10 ms against its `InterruptState`, so `cancel()` ends the wait within 10 ms, and a cancelled video probes nothing. Devices are freed only by `close_hardware_devices()`, and a decoder keeps its device until it closes: a CUDA context costs about 120 ms to create (about 2 s when it wakes a sleeping laptop GPU) and 60 ms to destroy, which a per-instance device would put on `MediaPlayback.close()` (main thread, 50 ms budget) and on every reconnect. On Linux the CUDA driver keeps the NVIDIA device files open from the first `cuInit` until the process exits, so on a hybrid laptop the first CUDA open keeps the NVIDIA GPU powered until the application quits, `close_hardware_devices()` included (it suspends about 12 s after the exit). A VAAPI device opens on the first render node whose driver initializes (FFmpeg alone stops at the first node that opens, the NVIDIA one on a hybrid laptop), and a Vulkan device on the first physical device with `VK_KHR_video_decode_queue` (FFmpeg alone takes index 0, often the iGPU), stopping at the first index FFmpeg reports missing (`ENODEV`).

The static API on `GoZenVideo` is callable from any thread:

- `set_hardware_device_types(types)` sets the list (names are FFmpeg's, matched case-insensitively and trimmed, a repeat keeps its first position, a type of the default order that the build lacks is dropped silently, an unknown name or a type outside the default order (`qsv`, `vdpau`) with a `push_warning`, `[]` is software only), never blocking, and `get_hardware_device_types()` returns it. A change reaches the next open or reselection, not the decoders already open.
- `open_hardware_devices()` opens every listed untried or failed type and returns the states, blocking per probe (CUDA about 120 ms, about 2 s when it wakes a sleeping laptop GPU, Vulkan up to hundreds of milliseconds). Without it, the first `open()` needing a type pays that probe once per process.
- `get_hardware_devices()` returns `{type: {"state", "name"}}` for the listed types in list order, never blocks (a type being probed reads `opening`), and is empty without hardware decoding.
- `close_hardware_devices()` returns every type to `untried`, blocking while one is opening, plus about 60 ms per CUDA context on the thread that drops the last reference.

Per video, `get_hardware_device()` names the device type that decoded the last frame, empty for software, including a hardware decoder that fell back inside libavcodec. It reads `frame_device`, set in `_software_frame` after a successful map or download: the device type of a hardware frame, the wrapper name of a frame from an `AV_CODEC_CAP_HARDWARE` wrapper decoder (not libaom, whose `wrapper_name` carries no such capability), else null. `hardware_decoding` acts only on a change: setting another value on an open video requests a decoder reselection at the next `next_frame()` or `seek_frame()`, and `reselect_decoder()` requests one under the current value. Both allow the hardware decoders again after a failure, which makes `reselect_decoder()` the retry after `open_hardware_devices()`.

**Decoder selection** (`_select_decoder`, run by `open()` and by every reselection) tries the decoders of `FFmpeg::get_hardware_decoders` (wrapper decoders without a device type first, then for each type of the list in list order its wrapper decoder such as `h264_mediacodec`, only when listed, and the native decoder once for that type, by default CUDA, D3D11VA, D3D12VA, DXVA2, VAAPI, Vulkan), then the software one, and keeps the first that decodes a frame in hardware and maps or downloads it. CUDA comes first as the path verified bit-exact, D3D11VA precedes DXVA2 (the newer, better supported path), and VAAPI precedes Vulkan (ANV gates Vulkan video). The native `av1` decoder decodes only through a hwaccel, so without one AV1 lands on libaom through that same fallback. Setting `hw_device_ctx` is enough: `avcodec_default_get_format` picks the matching hardware format, and when the hwaccel refuses the stream (H.264 High 10, 4:2:2 or 4:4:4 on NVDEC, H.264 on a Mesa built without it) libavcodec decodes in software inside the same decoder, which the open loop sees as a first frame outside the attempt's hardware format. A strict `get_format` returning `AV_PIX_FMT_NONE` does not work: the h264 decoder swallows the failure (`decode_nal_units` breaks out unless `AV_EF_EXPLODE`) and keeps eating packets without output until EOF or the deadline.

On a finite seekable source (`_has_timeline()`: `pb` with `AVIO_SEEKABLE_NORMAL` and not live, so never RTSP or a live socket) a hardware attempt is single threaded, and a refusal rewinds (on a fresh deadline) and tries the next decoder, another device type or last the software one with full threading. A raw `.h264` or `.hevc` elementary stream is seekable but has no timeline: `av_seek_frame` on it, measured on those streams, reads to the end of the file and leaves it there, so it never seeks and is handled as a live socket (HLS live returns `ENOSYS` instead). On any other source a hardware attempt takes the live threading (slice or single, never frame threading, which would grow the hardware frame pool by `thread_count` past what NVDEC accepts), and a refusal keeps it as the software decoder: reopening would lose the packets it consumed, the first keyframe among them, and wait a GOP for the next (a GOP longer than `network_timeout` failed every open). Such a kept decoder still holds its device, so an SPS change can turn its frames into hardware ones. A hardware attempt that runs out the deadline hands over to the software decoder directly, only `cancel()` (`InterruptState::aborted`) stops the tries, and `_open_codec` failing resets `av_codec_ctx`, since `close()` flushes it and a context whose `avcodec_open2` failed crashes `avcodec_flush_buffers`. Single threading lowers NVDEC throughput on 1080p H.264 from about 800 to 600 fps (still many times real time) and lowers its CPU time, with no frame-threading delay and no per-thread share of the hardware frame pool.

Every attempt but the software one sets the thread-local `FFmpeg::quiet`: `FFmpeg::log_callback` (installed at library initialization, the FFmpeg copy being private to the library) then drops that thread's messages unless `enable_debug()` raised the log level, so a host without a device type or refusing a stream logs nothing (the probing messages, device creation and hwaccel setup, come from the opening thread).

`_software_frame` maps a VAAPI frame for reading (`av_hwframe_map`: `vaGetImage` into an image, one copy less than a download) and downloads any other (`av_hwframe_transfer_data`) into `av_sw_frame`'s buffers, reused while the format, the cropped size and the frames context's coded size hold (D3D12VA copies the coded size), only for frames that reach the planes, then swscale converts it. On Intel VAAPI mapping takes P010 from 134 to 305 fps and halves the CPU, while DXVA2 stays on the download, whose copy from uncached surface memory is optimized where swscale reading a mapping is not. With FFmpeg's assembly the P010 conversion runs at about 450 fps (1080p, x86_64), no longer the bottleneck, while VAAPI's packed 4:4:4 output (`XV36`) has no SIMD input path and stays near 50 to 120 fps.

**Failures.** Joining a live H.264 stream mid-GOP gives P-frames with missing references, which NVDEC rejects (`CUDA_ERROR_INVALID_VALUE`) where software conceals them, so `FFmpeg::get_frame` skips a packet that fails to decode unless it is a keyframe (`ReadState::skip_failed`), and the hardware path shows its first frame at the first keyframe, clean. Once a hardware decoder is selected `skip_failed` is cleared, so a failed non-key packet ends the read as a hardware failure, while software decoders and the first frame of a live join keep skipping. `AVERROR_INVALIDDATA` is always skipped, hardware too, since the decoder cannot tell it from bitstream corruption. `ReadState::read_failed` marks a failed packet read (network error, timeout, `cancel()`), which `_get_frame` never counts as a decoder failure, so it never triggers the fallback. A decoder failure (`decoder_failed`: a decode, map or download error inside the decoder itself) on a `_hardware_decoder()` (one holding a device, or an `AV_CODEC_CAP_HARDWARE` wrapper) sets `hardware_failed`, and `next_frame()` or `seek_frame()` then reselects without hardware in the same call: `_reselect_next` seeks a finite seekable source to the next frame, and any other source takes the new decoder's first frame after a keyframe wait. The replacement is **sticky**: selections skip hardware until `reselect_decoder()`, a `hardware_decoding` change or a format change.

**Reselection** (a `hardware_decoding` change, `reselect_decoder()`, a format change, a failure) replaces the decoder through `_select_decoder` after dropping `av_sw_frame`'s buffers, and closes the video when no decoder decodes a frame. On a finite seekable source it tries each decoder at the frame about to be shown, since the content there decides what the hardware accepts (an 8-bit part after a High 10 one), and goes back to the start when that ends the file. On any other source the new decoder's first frame after the keyframe wait is the next frame. A video decoding in software without a device retries the hardware decoders once per change of pixel format or codec profile (`_copy_frame_data` compares each software frame with the previous one), but only when a hardware candidate could open (`_hardware_possible()`: a wrapper decoder, or a device type that has not failed), so it cannot ping-pong and GPU-less hosts never pay the freeze or the seek. A pixel format change at the same size calls `_set_conversion` to rebuild `using_sws`, `sws_ctx`, `frame_format` and `pixel_format` in place, with no failed `next_frame()`. The alpha layer stays as `open()` decided it, and a native copy needs the frame's format to match it: after a switch to a decoder without alpha output the alpha plane is opaque, and alpha decoded after a switch from one is dropped (hardware decoders output no alpha, and a VP8 or VP9 stream with `alpha_mode` stays on libvpx, without hardware). A frame whose size differs from the first one's makes `next_frame()` return false, and `MediaPlayback` reconnects (re-reading the video facts) or ends.

**Android** has no shareable device: `open_hardware_devices()` creates Android's default decoder for each MIME type of FFmpeg's MediaCodec wrappers (H.264, HEVC, VP8, VP9, AV1, MPEG-2, MPEG-4), reads its component name (`AMediaCodec_getName`, API 28, resolved with `dlsym` since the minimum is API 24), classifies it as hardware, software or unknown, and releases it. The `mediacodec` entry is `open` when one decoder is not software, and its name lists the decoders found. A codec whose default decoder is software gets no wrapper (`HwDevices::is_software_mediacodec`), so FFmpeg's own multithreaded software decoder runs, while below API 28 the names are unknown, the entry is `open` and no wrapper is skipped. A wrapper has no in-decoder fallback, so a stream it cannot decode (H.264 High 10) fails and falls back through the sticky path.

**`MediaPlayback`** forwards `video_hardware_decoding` to the open video (a toggle during `open()` is re-applied when the worker publishes the video, one while paused takes effect at the next frame after `play()`), `reselect_video_decoder()` requests the retry, and `get_video_hardware_device()` reads the device. Recommended application policy: with the option on, open the devices at startup off the main thread (`open_hardware_devices()`), then open the streams. On a hybrid laptop whose NVIDIA GPU should stay asleep, call `set_hardware_device_types(["vaapi"])` at startup before anything opens. Retry with `reselect_video_decoder()` after a later `open_hardware_devices()`, on the options toggle, and on application resume only while the option is on and `get_video_hardware_device()` is empty: on a live source every reselection freezes the picture until the next keyframe.

### Timeline and seeks

`seek_frame` and `_seek_decode` count in 100 ns ticks from frame 0, the first frame `open()` decoded, so an MPEG-TS starting mid-GOP has its frame 0 at its first decodable frame, and `frame_count` is estimated from the duration minus that lead. A seek lands on the first frame from half a frame before the target on: it seeks to the keyframe at or before the target and decodes forward. When the first frame decoded is later than half a frame past the target, or the end comes before any frame (MPEG-TS seeks land after the target), it re-seeks 1 s, 2 s, 4 s and on earlier, down to 1 s before the stream start, and a failed back-off seek goes to the target itself.

`current_frame` is the target plus the frames lost to packets that failed to decode, and the rest of those skips stays counted for the following `next_frame()` calls. A seek landing on the end retries a frame earlier, up to 10 times, and `seek_frame()` returns FAILED, `current_frame` unchanged, when no frame decodes. A hardware failure inside it reselects without hardware and seeks again.

After every seek on a finite seekable source and every decoder open on an open video, `read_state.key_wait` drops the packets before the next keyframe, so the decoder never conceals missing references (no concealment log, no corrupt picture); `skip_frame` is not used. `open_format_context` sets `log_level_offset` on the probe decoders of `avformat_find_stream_info`, so their errors log at the verbose level.

## Status

An HMI application embedding the addon validated local-file (video and audio) and live RTSP playback with auto-reconnect on the build before Godot 4.8. The 4.8 build passes the live-fault tests (`tests/live_fault.sh`: a killed publisher, a frozen server, `close()` during both, a video and audio source restarted at another resolution) but is not yet validated in an application. The web target builds but has never run in a browser.

Hardware decoding is verified bit-exact with software, with refused streams (High 10, 4:4:4) falling back to software, on:

| Host | Verified |
| --- | --- |
| Linux x86_64 | NVIDIA NVDEC and Vulkan, Intel VAAPI with the iHD driver |
| Linux, AMD RX 6800M (Ubuntu 26.04 live session, Mesa 26.2.4) | VAAPI and RADV Vulkan |
| Windows 11, RTX 4080 SUPER and AMD iGPU | CUDA, D3D11VA, D3D12VA and DXVA2 on H.264, HEVC 10-bit and AV1 10-bit with the runtime switch, and the AMD iGPU through D3D11VA (D3D12VA and DXVA2 were verified through a test build that forced the type) |
| Raspberry Pi 4 (Ubuntu 24.04 arm64, official Godot 4.8 arm64) | Software only (no hardware decoder type opens, nothing logged), bit-exact with x86_64, about 107 fps on 1080p H.264, 66 fps on HEVC 10-bit and 44 fps on AV1 10-bit (libaom), RTSP from a LAN server and the seek sweeps passing (about 0.7 s per MPEG-TS seek on the Cortex-A72) |
| Android, Galaxy S23 Ultra (Snapdragon 8 Gen 2) | MediaCodec on 8-bit H.264 and HEVC, and the format-change retry (`flip.ts` and `flip10.ts`, where a High 10 start moves to MediaCodec at the 8-bit part, checksums equal to software) |

Live RTSP from a LAN mediamtx server was also decoded and toggled from Windows 11 (CUDA, D3D11VA, software), Linux AMD (VAAPI, RADV Vulkan, software) and Android Galaxy S23 (MediaCodec and software, toggled both ways on one connection).

Open and future work, each its own brainstorm, plan and execution:

1. **Single shared demuxer (optional, measured):** feed both the video and audio decoders from one RTSP connection instead of two, only if measurements justify it, since it pressures the real-time audio path.
2. **FFmpeg 9.x (blocked upstream):** 9.1 does not compile `libavformat/tls_libtls.c` (commit `d5ae10e6d4` puts `av_fallthrough` before a plain label). Its RTSP close also waits up to 500 ms for the TEARDOWN reply whatever the interrupt callback says (commit `460cb05218`), which breaks the non-blocking `close()` on a frozen server unless the format context is freed off the main thread.
3. **More hardware decoding (optional):** V4L2 M2M (Raspberry Pi class boards) is a wrapper decoder `GoZenVideo` would pick up unchanged, but `build.py` disables it (`--disable-v4l2-m2m`) until it is tested on a board (a Raspberry Pi 4 is available for testing). AMF wrapper decoders (AMD on Windows) are disabled (`--disable-amf`) so the build does not depend on the host's headers, until they can be tested. A V4L2 M2M wrapper (`wrapper_name` `v4l2m2m`, no device type) would be tried first even under `[]`, and AMF wrappers (type `amf`, outside `HW_DEVICE_ORDER`) never, so enabling either includes mapping it into the device-type list.
4. **More hardware validation:** MediaCodec ran on one phone only: validate other SoCs and Android 7 to 8 (unknown component names) before shipping.

Known limitations:

- A frame-number seek on a variable frame rate file lands on a time, so it can miss the exact frame by a frame or two (the frame index follows the nominal frame rate).
- A seekable source with PTS discontinuities (concatenated MPEG-TS) cannot use the seekable fallback: a hardware failure there ends the file early, while a live source continues forward.
- On Android, 10-bit content comes out of MediaCodec as 8-bit NV12.
- `set_hardware_device_types(["vaapi"])` keeps a hybrid laptop's NVIDIA GPU asleep only while no NVIDIA VAAPI driver (`nvidia-vaapi-driver`) is installed, since VAAPI takes the first render node whose driver initializes, and decoding on Intel needs the iHD driver (`intel-media-va-driver`), else the list ends in software.
- On Android the MediaCodec check can record a MIME type as software when it runs while open decoders hold the hardware ones (the concurrent instance cap): AOSP's `MediaCodec::CreateByType` then falls through to the next component, often a `c2.android.*` software one, and the wrapper stays excluded until `close_hardware_devices()` (from the AOSP source, not observed on a device). Running `open_hardware_devices()` at startup before any video opens, as the recommended application policy does, avoids it.
- A transient hardware failure on a live source moves it to software until an explicit retry, a format change (the hardware retry) or the next reconnect (`open()` allows hardware again).
- A hwaccel that reports an unsupported stream as `AVERROR_INVALIDDATA` (NVDEC HEVC with too many references, Vulkan HEVC, VAAPI MPEG-2 slices, MediaCodec malformed input) loses frames instead of falling back, since corruption looks the same.
- Open-GOP H.264 prints FFmpeg's `mmco` lines for the leading B-frames after a seek.
- D3D11VA, D3D12VA and DXVA2 open on Windows' default adapter, which was the AMD iGPU from an SSH session and the NVIDIA GPU driving the display from the desktop session, and DXVA2 needs an interactive desktop session (over SSH it fails with `Failed to create Direct3D device`).
- FFmpeg 8.1.4's D3D12VA reference-only mode (required on the AMD iGPU) fails H.264 and AV1 after a few frames with `No space for new Reference frame!`, fixed in FFmpeg master (`get_reference_only_resource` reuses the slot mapped to the same output resource and has `max_num_ref + 1` slots): the sticky software fallback continues bit-exact, and D3D11VA precedes D3D12VA on the same GPU, so it is not reached in practice.

## Conventions

- **Comment style**:
  - **Stateless**: comments describe the *current* code, never its history: no "now does X", "used to be Y", task or bug tags (`B2:`, `TODO from …`). Git holds the changelog.
  - A **doc-comment** sits directly above each declaration (`##` in GDScript, `//` in C++) and says what it *is* and does now, never why the design was chosen or what would go wrong otherwise. That rationale lives in this file.
  - Every class, method and signal carries one, as does every constant and variable whose name does not already say it. One comment may cover a run of declarations it names together, and a short trailing comment on a member declaration is fine.
  - A class header is a one-line summary, a blank comment line, then the detail.
  - One line on a member, up to four where a contract has to be stated (thread affinity, emission order, an FFmpeg or engine requirement), written as a flat fact. State the units (µs, 100 ns ticks, Hz, seconds, degrees).
  - **No comments inside a method body**: a contract the body relies on goes in the method's doc-comment.
  - No `so that`/`because`/`otherwise` clause defending a choice, no semicolons and no em dashes in a comment.
- C++17 with **`-fno-exceptions`** (from `thirdparty/godot_cpp/tools/common_compiler_flags.py`): `std::mutex` and `std::lock_guard` are fine, no `try`/`throw`.
- RAII everywhere: wrap FFmpeg contexts in the `Unique*` aliases, and no manual free on error paths.
- Prefer a **value `std::mutex` with `std::lock_guard`** over Godot's `Mutex*` (no memnew/memdelete lifecycle bugs).
- Bound and path parameters take **`const String&`**, not by value (as `AudioStreamFFmpeg::open` and `GoZenVideo::open` do).
- Pass `String::utf8().get_data()` to C APIs: godot-cpp 10 has no implicit `CharString` to `const char*` conversion.
- For `res://` and `user://`, read the bytes once into a `PackedByteArray` and feed FFmpeg through a custom AVIO `BufferData`. The `BufferData` must have a **stable address** when its pipeline struct can be moved (a heap `std::unique_ptr<BufferData>`, since AVIO `opaque` points at it).
- Use the real `sws_scale` and `swr_convert` output counts, not the `*_get_out_samples` estimates (no over-copy).
- Geometric (not fixed-increment) growth for accumulating buffers, with `ptrw()` cached and re-fetched only after a grow.
- Don't mutate the global FFmpeg log level (`av_log_set_level`) without restoring it, and prefer a per-class debug flag. `GoZenVideo::enable_debug()`/`disable_debug()` still set it (verbose/info), the one exception.
- Discard non-selected streams (`AVDISCARD_ALL`).
- **Metadata vs decoder split** (governing principle): the decoders (`GoZenVideo`, `AudioStreamFFmpeg`) expose everything needed to **play and render** a stream (property overlap allowed), and **`GoZenMetadata`** owns all media **catalog and info**. Source-only facts live in `GoZenMetadata`, output and decode facts on the decoder.
- **Bandwidth**: pass `StreamMediaType::{VIDEO,AUDIO}` to `open_format_context` so an RTSP decoder sets up only its own track (`allowed_media_types`). The all-types probe is `GoZenMetadata`.
- **DRY** (a guiding principle here): shared logic lives in exactly one place, such as the container open in `open_format_context` and the catalog extraction in `populate_media_metadata`. Likewise the addon keeps a single shader (`video_yuva_to_rgba.gdshader`) with a single `output_linear` uniform rather than per-renderer variants.
- **Interruptibility**: blocking opens and reads on live sockets must be cancellable. Install the shared interrupt callback and arm a deadline from `network_timeout` (0 = infinite), and keep a per-playback `InterruptState` alive past its `AVFormatContext`. In `MediaPlayback` the worker publishes each object under `_mutex` (`_video`, `_opening`) before its blocking `open()`, so `close()` can cancel it.
- **Worker to main thread**: `MediaPlayback`'s decode worker reaches the main thread only through `_post()`, which tags the call with the open's `_session` and drops it once that session closed or was replaced. The `WorkerThreadPool` audio-open tasks defer their results tagged with `_audio_open_gen` instead, and a superseded or closed result is dropped.
- **Audio playback at exit**: Godot's `AudioServer` frees a stopped playback only on its next mix and never after its driver stops, so any stream still playing at quit leaks (built-in streams too). `MediaPlayback.close()` therefore waits out one mix period (a few ms) when a playback existed.
- **Source messages**: `MediaPlayback` messages carry the path exactly as passed to `open()` (user information and query included, since the addon assumes the deployment's security boundary is the LAN), native code prints no URLs, and a failing source is a `push_warning`, not an error.

## Recurring bug classes

An audit checklist for future passes:

- `AVFormatContext` and other context **leaks on early-return error paths** (only the success path freed it).
- Hand-rolled mutex lifecycle and unlock-on-every-error-path hazards.
- Trusting `*_get_out_samples` as the actual converted count (trailing-garbage over-copy), and a missing flush of the resampler or scaler delay.
- Per-frame buffer (re)allocation churn, O(n²) buffer growth, `ptrw()` called every iteration.
- Wrong or contradictory `AVSEEK_FLAG_*` combinations, and off-by-one errors in seek skip math.
- Dead code, unused includes, signed/unsigned loop comparisons, by-value `String` parameters.

## Workflow

`superpowers:brainstorming` (agree the architecture), then `superpowers:writing-plans` (bite-sized tasks), then `superpowers:subagent-driven-development` (a fresh subagent per task, a review per task, and a **final whole-branch review**, which has caught Critical bugs the per-task reviews missed). Check every change an implementer reports in the files themselves: a report can claim a fix that is not there. Specs and plans go under `docs/superpowers/` while an effort runs, and are deleted once their durable decisions are in this file. Since git is user-owned, per-task diffs come from file snapshots to the scratchpad, not commits. Keep the RTSP-primary, local-files-secondary framing central to design choices.
