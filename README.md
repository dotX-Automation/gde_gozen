# gde_gozen

dotX Automation s.r.l.'s fork of [GDE GoZen](https://github.com/VoylinsGamedevJourney/gde_gozen), the GDExtension that plays media in the Godot engine through FFmpeg. This fork targets Godot 4.8 and puts **live RTSP video in HMI applications** first, with local media files as a secondary use: network reads are interruptible and reconnect on their own, video decodes on the GPU where one is available, and a threaded player node ties it together.

## Contents

The addon is `addons/gde_gozen/`, with the compiled libraries in its `bin/` folder.

- [x] `MediaPlayback`: a `Control` node that plays a live stream or a media file on its own decode thread, with automatic reconnection, audio track switching and HDR-aware output.
- [x] `GoZenVideo`: a pull-based video decoder (`open`, `next_frame`, `seek_frame` and the Y, U, V and A planes) with hardware decoding and the process-wide GPU device API.
- [x] `AudioStreamFFmpeg`: a streaming `AudioStream` for live and long sources.
- [x] `GoZenAudio`: decodes the audio of a finite source at once, into PCM data or an `AudioStreamWAV`.
- [x] `GoZenMetadata`: a one-shot media catalog (streams, codecs, languages, chapters) that holds no connection.

| Platform | Architectures | Hardware decoding |
| --- | --- | --- |
| Linux | x86_64, arm64 | NVDEC, VAAPI, Vulkan |
| Windows | x86_64, x86_32 | NVDEC, D3D11VA, D3D12VA, DXVA2 |
| Android | arm64, arm32 | MediaCodec |
| macOS | x86_64, arm64 | None |
| Web | wasm32 | None |

Hardware decoding is verified bit-exact against software on NVIDIA, Intel and AMD GPUs under Linux and Windows x86_64, and on a Snapdragon 8 Gen 2 phone. The 32-bit Windows build is untested, the macOS libraries are not built (they need a Mac), and the web build has never run in a browser.

> **Note:** The web build does not cover the main use case, since a browser cannot open RTSP connections. In the browser:
>
> - RTSP and HTTPS are not compiled in, and plain HTTP goes through Emscripten's emulation of network sockets over WebSocket, which an ordinary HTTP server is not expected to answer (untested).
> - Media comes only from `res://` and `user://`, each file read whole into memory.
> - Decoding is software only, without FFmpeg's assembly, for H.264, VP9 (without alpha) and GIF video and AAC, Opus and 16-bit PCM audio, in MP4/MOV, Matroska/WebM, AAC and image sequence files.
> - Audio playback is untested (the upstream web build had none).

## Requirements

- Godot 4.8 or later.
- Linux: glibc 2.34 or later. Hardware decoding needs an NVIDIA driver 530.41 or later for NVDEC, the system libva 2 with the GPU's VAAPI driver (`intel-media-va-driver` for Intel, Mesa for AMD), or a Vulkan driver with video decoding.
- Windows: an NVIDIA driver 531.61 or later for NVDEC, and an interactive desktop session for DXVA2.
- Android: API 24 or later.
- Web: an export with extension and thread support (Godot's `web_dlink` templates), served with the cross-origin isolation headers browsers require for threads.

Every GPU driver is loaded at run time: a host without one decodes in software, and nothing is logged.

## Usage

Copy `addons/gde_gozen/` into the `addons/` folder of the Godot project, then add a player:

```gdscript
var player := MediaPlayback.new()
player.autoplay = true
add_child(player)
player.media_error.connect(func(message: String): push_warning(message))
player.open("rtsp://camera.local/stream")  # Or a file, such as "res://clip.mp4".
```

`open()` resolves exactly once, with `media_opened` or `media_error`, unless `close()` comes first. A live source emits `media_disconnected` and `media_reconnected` around a reconnection, which `reconnect_max_attempts` and `reconnect_delay` tune. The script documents every property, signal and method.

`player.metadata` is the `GoZenMetadata` of the current open (codecs, stream indices, audio and video intrinsics, tags, chapters). It is set before `media_opened` or `media_error`, null when the source cannot be opened, kept when the open fails after the probe and across live reconnects, null after `close()`, and read-only:

```gdscript
player.media_opened.connect(func():
    var m := player.metadata
    if not m.get_video_streams().is_empty():
        print(m.get_stream_codec(m.get_video_streams()[0])))
```

Hardware decoding is on by default. Opening the GPU devices once at startup, off the main thread, keeps the first probe (up to about 2 s when it wakes a sleeping laptop GPU) out of the streams' open:

```gdscript
# At startup, off the main thread.
var devices := GoZenVideo.open_hardware_devices()
for type in devices:
    print(type, ": ", devices[type].state, " ", devices[type].name)

# The options toggle, while playing.
player.video_hardware_decoding = enabled

# A retry after a failure.
GoZenVideo.open_hardware_devices()
player.reselect_video_decoder()
```

`player.get_video_hardware_device()` names the device decoding the stream, empty for software. A stream the GPU refuses (for example H.264 High 10 on NVDEC) plays in software while the others stay on the GPU.

`GoZenVideo.set_hardware_device_types()` chooses which device types decoding tries and in which order, for the whole process. On a hybrid laptop, `["vaapi"]` at startup, before anything opens, decodes on the integrated GPU and never wakes the NVIDIA one. `get_hardware_device_types()` returns the default list to restore and `[]` means software only. A change applies at each video's next decoder selection, so an open player switches only after `player.reselect_video_decoder()`, and a GPU that already decoded stays powered (CUDA until the process exits), hence setting the list at startup. VAAPI takes the first render node whose driver initializes, so the NVIDIA GPU can wake when `nvidia-vaapi-driver` is installed, and Intel needs the iHD driver (`intel-media-va-driver`), else the list ends in software.

```gdscript
# At startup, before anything opens.
var default_types := GoZenVideo.get_hardware_device_types()
GoZenVideo.set_hardware_device_types(["vaapi"])

# Back to the default or software only, applied to an open player by a reselection.
GoZenVideo.set_hardware_device_types(default_types)
GoZenVideo.set_hardware_device_types([])
player.reselect_video_decoder()
```

## Building

The build runs on a Linux x86_64 host (last run on Ubuntu 26.04) with Python 3.10 or later, and cross-compiles FFmpeg and the extension for each target. The Linux targets use Godot's buildroot SDK, which `build.py` downloads into `build/buildroot/` on first use (about 300 MB).

```bash
git submodule update --init --recursive
sudo apt install scons cmake make pkg-config yasm nasm mingw-w64 libz-mingw-w64-dev
python3 build.py   # One target, chosen interactively.
./build.sh         # Every target except macOS and web.
```

The Android targets need the Android NDK `28.1.13356709` in `~/.android-sdk/ndk/`, as the top of `build.sh` describes. The macOS targets build only on macOS, and a web build installs its own Emscripten SDK into `thirdparty/emsdk/`. The libraries land in `addons/gde_gozen/bin/`, and every other generated file in `build/` (delete it to start over), except what godot-cpp and the Emscripten SDK write inside their own submodules under `thirdparty/`.

---

## Copyright and License

GDE GoZen is copyright Voylin and the GDE GoZen contributors. The changes in this fork are copyright 2026 dotX Automation s.r.l.

Licensed under the GNU Lesser General Public License, version 2.1, see [LICENSE](LICENSE).

The libraries statically include FFmpeg (built under the LGPL 2.1 or later, without GPL or nonfree components), libaom, libvpx and, on Linux, Android and web, LibreSSL, each under its own license.
