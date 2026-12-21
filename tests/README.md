# Hardware decoding tests

Headless GDScript tests and shell runners for `GoZenVideo`'s hardware decoding (NVDEC, VAAPI, Vulkan, D3D11VA and the other Windows devices, MediaCodec) and for the seek, toggle and fallback behavior around it, plus `MediaPlayback` against live RTSP faults. They run against a built addon (`addons/gde_gozen/bin/` must hold the library of the host) and prove the claims in the hardware-decoding notes of `CLAUDE.md`. Nothing here is built by the repo: the addon is copied into `project/addons/` by `refresh.sh` and never committed.

## Requirements

- Godot 4.8 (`GODOT=/path/to/godot`, default `godot` on `PATH`).
- GStreamer 1.x with `x264enc`, `x265enc`, `vp9enc`, `svtav1enc`, `mpegtsmux`, `mp4mux`, `matroskamux`, `timeoverlay`, `rtspclientsink`, `audiotestsrc` and `avenc_aac` (the media generators and the live sources), Python 3, `gcc`, `curl`.
- Docker with the `bluenviron/mediamtx` image, only for the `rtsp*.sh` and `live_fault.sh` tests (they need their ports free, 8555 for RTSP and 9997 for the server's API by default).
- NVIDIA: driver 530.41 or newer on Linux (NVDEC) and `libnvcuvid.so.1` for the fault shim.
- Intel on Linux: VAAPI needs the iHD driver (`intel-media-va-driver-non-free`). `intel_driver.sh` extracts it without root into the work dir and `matrix.sh`'s `vaapi` mode picks it up; Mesa's ANV hides Vulkan video unless `ANV_DEBUG=video-decode` is set.
- AMD on Linux: VAAPI (Mesa `radeonsi`) and Vulkan (RADV) are tried by the default device selection, see the live-USB recipe below.

## Layout and environment

- `project/` holds `project.godot` and the test scripts; `project/addons/` and `project/.godot/` are generated.
- `common.sh` is sourced by the shell scripts. Environment: `GODOT`, `WORK` (default `tests/.work`, holds `media/`, the fault shim in `fault/`, the extracted Intel driver in `vadrv/`, scratch files), the repo root comes from the script location.
- `refresh.sh` copies `addons/gde_gozen` into the project and imports it twice (the first import of a fresh project may segfault at exit, a Godot bug); `refresh.sh --import-only` skips the copy. Run it after every rebuild of the library.
- `run.sh <script.gd> [VAR=value...]` runs one test script with the given environment; a bare `GOZEN_FILE` or `REF_FILE` name is taken from `$WORK/media`. Its exit code is the script's, and every asserting script prints `<NAME>_RESULT=PASS|FAIL`.
- `suite.sh` runs everything below that asserts, with the right parameters, and prints `PASS` or `FAIL` per case.

Typical session on Linux x86_64 with an NVIDIA GPU:

```bash
export GODOT=~/godot/Godot_v4.8-stable_linux.x86_64
tests/make_media.sh
tests/make_fault.sh
tests/refresh.sh
tests/suite.sh
```

## Media

`make_media.sh [group...]` generates every clip into `$WORK/media` (existing files are kept, delete a file to remake it; a failed run can leave a partial file). Groups: `base` (`h264.mp4` 4:4:4 10-bit, `hevc.mp4` 4:4:4 12-bit, `hevc10.mp4`, `vp9.webm` 4:4:4 12-bit, `av1.mkv` 10-bit, 10 s 1080p), `av` (`av.mp4`, 5 s 320x240 H.264 with an AAC tone at 48000 Hz, 2 channels), `perf` (`perf_h264.mp4`, `perf_hevc.mp4`, 20 s 1080p, GOP 60), `high10` (`h264_high10.mp4`, `h264_high10_gop30.mp4`, 720p High 10, which NVDEC refuses), `ts` (`part1.ts`, `part2.ts`, `switch.ts` = 8-bit then High 10 with overlapping timestamps, `cut.ts` starting mid-GOP), `flip` (`flip.ts` High / High 10 / High, `flip10.ts` High 10 / High), `vfr` (`vfr.mp4`, random drops so it differs per run), `opengop` (`opengop.ts`, `opengop444.ts`), `raw` (`perf_h264.h264`, `h264_high10_gop30.h264`, `perf_hevc.hevc`), `nalcut` (`nalcut.mp4`, `perf_h264.mp4` with one corrupted NAL length, made by `nalcut.py`). The clips are synthetic, so the tests assert properties (device sequences, frame counts, checksums against a software decode), never file contents.

## Tests

Every script is run through `run.sh` (or the runner named in the row) with `GOZEN_FILE` set; checksums are a sample of the luma plane compared with a software-only decode of the same file.

| Script | What it asserts | Parameters |
| --- | --- | --- |
| `check.gd` | Own-method counts of the four bound classes match the code (`GoZenVideo` 45, update them with any API change), `hardware_decoding` defaults on, `MediaPlayback` exposes the audio, reselection and `metadata` API | none |
| `hw_types.gd` | `set_hardware_device_types` and `get_hardware_device_types`, one section per run. List (no switch): the default list, names matched case-insensitively and trimmed, unknown and unsupported names dropped, repeats ignored, `[]` empties `get_hardware_devices()` (its expectations are Linux's: `["vulkan", "vaapi"]` survive the filter). `HWT_DECODE=1`: `[]` decodes in software and lists nothing, and a thread flipping the list does not break concurrent opens. `HWT_HYBRID=1`: `["vaapi"]` decodes on VAAPI with the NVIDIA GPU suspended, then the list reorders and reselects `cuda` and `vaapi`, and `close_hardware_devices()` returns types to `untried` | List: `HWT_DEFAULT=cuda,vaapi,vulkan` (the default list of the host). Decode: `GOZEN_FILE`, `FLIP_FILE`. Hybrid: `GOZEN_FILE`, the iHD driver through `LIBVA_DRIVERS_PATH` and `LD_LIBRARY_PATH`, optional `HWT_NV_STATUS` (the NVIDIA `runtime_status` path that must read `suspended`) |
| `devices.gd` | `get_hardware_devices`, `open_hardware_devices` and `close_hardware_devices` states and names | `DEV_EXPECT=cuda=open,vaapi=failed`, `DEV_NAME_HAS=cuda=NVIDIA` |
| `devices_wait.gd` | A video `open()` waits on a device probe in flight and `cancel()` interrupts that wait in under 100 ms | `GOZEN_FILE`; only meaningful when the first CUDA init is slow (a suspended hybrid-laptop GPU), `GPU_ASLEEP=1` adds it to `suite.sh` |
| `toggle.gd` | Switching `hardware_decoding` and `reselect_decoder()` mid-stream keeps the frames exact, device sequence and seeks | `GOZEN_FILE`, `HW_DEVICE` (device expected, empty when the GPU refuses the stream) |
| `toggle_end.gd` | A toggle after the last frame (or after `AT`) still ends on the right frame | `GOZEN_FILE`, `AT` |
| `seekland.gd` | `seek_frame(n)` lands exactly on every frame n, `frame_count` is exact | `GOZEN_FILE`, `REF_FILE`, `GOZEN_HW=1`, `EXPECT_FRAME_COUNT`; `seekmodes.sh` runs it in software, GPU-less and hardware mode and counts stderr lines |
| `flip.gd` | Device sequence and frame checksums across mid-stream format changes and toggles; `flip.sh <file> <expect> <frames>` | `EXPECT` (collapsed device sequence, for example `cuda,,cuda`), `EXPECT_FRAMES`, `RESELECT_AT`, `HW_OFF_AT`, `HW_ON_AT`, `CLOSE_AT`, `DROPS` |
| `rawes.gd` | Raw elementary streams (seekable, no container) keep playing across reselections, toggles, a hardware fault and a GPU-less host; `rawes.sh` | `ACTIONS`, `EXPECT`, `MAX_GAP` |
| `vfr.gd` | Frame index equals the sequential count on a variable-frame-rate file | `GOZEN_FILE` |
| `skipidx.gd` | A packet the decoder rejects does not shift the frame indexes | `GOZEN_FILE`, `REF_FILE`, `EXPECT_DECODED`, `GOZEN_HW`, `EXPECT_DEVICES` |
| `lastseek.gd` | `seek_frame(frame_count - 1)` lands on the last frame | `GOZEN_FILE` |
| `convert.gd` | The decoded pixel format changes mid-stream (`switch.ts`) and decoding continues | `GOZEN_FILE`, `CONVERT_MIN_FRAMES`, `GOZEN_HW=0` |
| `opencancel.gd` | `cancel()` during a stalled hardware `open()` fails the open and leaves the video closed; `opencancel.sh <file> <call>` also checks the stall came after the decoder selection and no error line printed | fault shim |
| `seekfault.gd` | A hardware failure inside `open()`'s final seek or `seek_frame()` falls back to software and lands exactly; `seekfault.sh <file> <fault_at> [device]` | fault shim, `SEEK_TO`, `EXPECT_AT`, `AFTER` |
| `mp_toggle.gd` | `MediaPlayback` property and reselection while playing and paused | `GOZEN_FILE`, `HW_DEVICE` |
| `mp_open_toggle.gd` | The property set while `open()` is blocked is applied once it finishes | needs `ts_server.py <ts file>` listening on 9998 |
| `mp_closed.gd` | A reselection that finds no decoder closes the video, with one `media_error` | `GOZEN_FILE`, `TRUNC_FILE` (scratch copy path) |
| `mp_metadata.gd` | `MediaPlayback.metadata` is null before `open()` and after `close()`, set before `media_opened` and kept by a `media_error` after the probe (null when the source cannot be opened or `close()` came before the probe landed), replaced by a new instance on a second `open()` | `GOZEN_FILE` (`av.mp4`) |
| `conc.gd`, `leak.gd` | Report only: concurrent decoders (`GOZEN_FILES=a,b`) and RSS over 40 open/close cycles | `GOZEN_FILE`, `GOZEN_HW` |
| `hw.gd` | One decode printing `RESULT` (format, fps, checksum, device), the worker of `matrix.sh`, `live.sh` and `rtsp.sh` | `GOZEN_FILE`, `GOZEN_FRAMES`, `GOZEN_HW=0`, `GOZEN_DEBUG=1`, `TOGGLE_AT` |

RTSP tests (`HW_DEVICE` as for `suite.sh`: the device the host decodes with, `cuda` by default, empty for a GPU-less run):

| Runner | What it proves |
| --- | --- |
| `rtsp.sh` | Six opens of the live stream (hardware on and off) each decode 30 frames |
| `rtsp_toggle.sh` | One connection, hardware on, off, on, then `reselect_decoder()`: frames keep coming (largest gap under 3 s, a keyframe interval plus margin), the device trajectory is `HW_DEVICE`, `""`, `HW_DEVICE`, each phase reaches its device within 150 frames and holds it for 30, no error line on stderr |
| `rtsp_sticky.sh` | `reselect_decoder()` on a live connection keeps the device and the frames; with the fault shim (`make_fault.sh`, `HW_DEVICE=cuda`, else SKIP) NVDEC fails at call 100, the stream continues in software after a keyframe, `get_hardware_device()` stays `""` for 90 frames and `reselect_decoder()` brings the device back (the one FFmpeg line of the injected failure is not counted as an error) |
| `rtsp_flip.sh` | `flip.ts` (8-bit, High 10, 8-bit, 270 frames) published once in real time; the reader joins as the first frame is published and converts in place at each change on one connection: devices `cuda,,cuda` (`EXPECT=` for a GPU-less run). A reader joining a live H.264 stream starts at the next keyframe, which is one or two GOPs after the path appears, so the total must be between 210 and 270 (usually 240) |
| `rtsp_cams.sh` | Four live paths read by four `GoZenVideo` threads with hardware on, 150 frames each, all on `HW_DEVICE`, `get_hardware_devices()` identical before and after (one shared device per type) |
| `rtsp_playback.sh` | `MediaPlayback` with `autoplay`: `video_hardware_decoding` false then true while playing (`get_video_hardware_device()` follows), then the publisher is stopped and started again on the same path: `media_disconnected`, `media_reconnected`, frames resume and the hardware decoder is selected again; `media_opened` once, no `media_error` or `media_ended` |
| `live_fault.sh` | `MediaPlayback` (`network_timeout` 5 s) against live faults. Video path: `media_opened` within 10 s, 25 to 35 frames in 1 s, one reader on the server; the publisher killed gives `media_disconnected` within 1 s and no frame after it, and `close()` during the reconnect takes under 100 ms; the server frozen (`docker pause`) gives `media_disconnected` after 4 to 6 s and only once in 12 s, no frame from 0.5 s into the freeze, and `close()` 2 s into a freeze takes under 200 ms. Video and audio path, the publisher killed and restarted at 640x480: `media_reconnected` with the same `video_texture`, texture, material and `audio_player`, the volume kept, sound on the master bus within 1 s, resolution and texture size 640x480, one `audio_disconnected` and one `audio_reconnected`, and `metadata` (null before `open()`, `h264` video and a 48000 Hz stereo audio stream at `media_opened`, the same instance after the reconnect, null after `close()`). The FFmpeg lines of the reconnect attempts are expected |

Runners:

- `matrix.sh files...` decodes each file per mode and prints decoder, device, format, fps and `ysum30`, which must be identical across modes. `MODES` selects among `sw`, `nvdec` (or `auto`, the default selection), `vaapi` (CUDA and Vulkan hidden, the extracted Intel driver when present) and `vulkan` (CUDA and VAAPI hidden); `GOZEN_FRAMES` sets the frame count.
- `live.sh [h264|hevc]` streams `perf_*.mp4` as MPEG-TS over local TCP (`PORT`, default 9999) and decodes 150 frames with hardware on and off; PASS means both reach 150 frames, the debug log shows `live=true`.
- `rtsp.sh`, the other `rtsp_*.sh` tests and `live_fault.sh` (above) run against a live RTSP source: a `bluenviron/mediamtx` container (Docker, host network, TCP transport, `PORT` default 8555 which must be free, its HTTP API on `127.0.0.1:API_PORT`, default 9997, started by the script or once by `suite.sh`) and GStreamer publishers (`rtspclientsink`) from `rtsp_lib.sh`. Each prints `SKIP <name>: <reason>` and exits 0 without Docker, the image or `rtspclientsink`, stops only the container and publishers it started, and prints `RTSP server: rtsp://<address>/<path>`: that URL (paths `t`, `tg`, `st`, `fl`, `cam1`..`cam4`, `pb`, `lf`, `lf_av`, a live 320x240 30 fps x264 source with a keyframe every 30 frames, `lf_av` with a 48000 Hz stereo AAC tone) opens from any machine of the LAN, for example a client under test that runs the same Godot project, while the test runs. `rtsp_pub.sh start|stop|restart <path> [file]` controls a publisher by hand, `PUB_SIZE=<w>x<h>` sets the size of a live source and `PUB_AUDIO=1` adds the tone.
- `make_fault.sh` builds `$WORK/fault/libnvcuvid.so.1`, a shim forwarding to the system NVDEC library that fails (or with `FAULT_SLEEP_MS` stalls) `cuvidDecodePicture` from call `FAULT_AT` for `FAULT_COUNT` calls; use it with `LD_LIBRARY_PATH=$WORK/fault`. The fault cases of `suite.sh` need an NVIDIA host.
- Device selection from the environment, usable with any runner: `CUDA_VISIBLE_DEVICES=` hides NVDEC, `LIBVA_DRIVERS_PATH=/nonexistent` hides VAAPI (a driver directory picks one), `VK_LOADER_DRIVERS_SELECT='*none*'` hides Vulkan (`'*nvidia*'` or `'*intel*'` picks a driver), `GOZEN_HW=0` forces software.
- The sources streamed live have short GOPs (`perf_*.mp4` 60 frames, `h264_high10_gop30.mp4` and the RTSP publishers 30): with x264's default 250-frame GOP a reader joining late gets no keyframe within the timeout, software included.

## Other hosts

### Linux over SSH (live-USB laptop, AMD or Intel)

`remote_linux.sh <media files...>` with `LINUX_HOST=user@host` (and optionally `LINUX_KEY`, `REMOTE_DIR`, `REMOTE_GODOT`, `MODES`) refreshes the addon, copies the project and the named clips, imports on the host and runs `matrix.sh` there. The host needs a Godot 4.8 binary, and `rsync`; on a live USB install `mesa-va-drivers` and `mesa-vulkan-drivers`, and expect a reboot to wipe the session (packages, key and files). Expect `vaapi` and `vulkan` rows bit-exact with `sw`, and refusals (High 10, 4:4:4) to fall back to software. Build the library for the host's architecture first (`addons/gde_gozen/bin/`). A Raspberry Pi 4 (Ubuntu 24.04 arm64) runs the same way with `REMOTE_GODOT` pointing at the official arm64 Godot 4.8 build and the `linux.arm64` library: expect software only (no device type opens, no log noise) and output bit-exact with x86_64.

### Windows over SSH

The `windows/` scripts need an OpenSSH server on the PC and `WIN_HOST=user@host` (optionally `WIN_KEY`, `WIN_DIR` for the folder under the user's home, default `gozen-test`, and `WIN_GODOT` for the console executable relative to it, default `godot\Godot_v4.8-stable_win64_console.exe`). Prepare `%USERPROFILE%\gozen-test\` with `godot\` (the Godot 4.8 Windows console build), `proj\` (a copy of `project/` including `addons/`, which holds the Windows DLL), and `media\` (the clips), for example with `scp -r`. Then `windows/wrun.sh --import` and `windows/wrun.sh check.gd`, `windows/wrun.sh toggle.gd GOZEN_FILE=perf_h264.mp4 HW_DEVICE=cuda`, and `windows/wmatrix.sh perf_h264.mp4 h264_high10.mp4` (modes `sw`, `cuda`, `d3d11`). `ps.sh` (PowerShell through `-EncodedCommand`, which avoids `cmd.exe` quoting) and `w.sh` run PowerShell and plain commands. `CUDA_VISIBLE_DEVICES=-1` hides CUDA on Windows, since PowerShell drops an empty value. The Windows device paths build and link but are only as verified as the last run you did on a PC.

### Forcing a decoder type on Windows

The environment variable `GOZEN_TEST_HW` (comma separated, for example `dxva2` or `d3d12va`) makes `devices.gd`, `hw.gd` and `toggle.gd` call `GoZenVideo.set_hardware_device_types()` with that list at startup, so one type can be exercised where D3D11VA or CUDA would otherwise win, with the official DLL and no special build. Prepare `%USERPROFILE%\gozen-test\` as above (`proj\` with the official DLL and `media\` holding `perf_h264.mp4`, `hevc10.mp4`, `h264_high10.mp4` and `av1.mkv`), then run `windows/dxva2_test.ps1` or `windows/d3d12_test.ps1` from an interactive PowerShell on the PC (copy them there; DXVA2 needs a desktop session, Direct3D 9 fails over SSH, and every type opens on Windows' default adapter, which differs between the SSH and the desktop session). Each script writes `dxva2_result.txt` or `d3d12_result.txt` in that folder, prints it and ends with `DONE`. PASS looks like a `devices.gd` line for the type, a `RESULT` line per clip with the hardware decoder (and the same checksum as the software run), H.264 High 10 falling back to software, and `TOGGLE` lines without `rror`. On an AMD iGPU `d3d12va` fails H.264 and AV1 with `No space for new Reference frame!` (an FFmpeg 8.1.4 bug) and continues in software. These scripts' switch to the official DLL has not been run on Windows yet.

### Android

`android/` is a Godot project with a scene, `atest.gd`, that decodes a fixed list of clips in software and with MediaCodec and prints `ATEST` lines. Copy `addons/gde_gozen/` into `android/addons/` and the clips named in `atest.gd` into `android/media/` (`perf_h264.mp4`, `perf_hevc.mp4`, `hevc.mp4`, `hevc10.mp4`, `h264_high10.mp4`, `av1.mkv`, `vp9.webm`, `h264.mp4`, `switch.ts`, `flip.ts`, `flip10.ts`), then export an arm64 debug APK with the Android export templates and an SDK holding `build-tools` 36.1.0 and `platforms;android-36` (`export_presets.cfg` defines the preset, set your own keystore in the editor settings) and run, with the phone unlocked (a locked or dozing phone gives Godot no surface):

```bash
adb install -r android/hwtest.apk
adb shell monkey -p org.gozen.hwtest 1
adb logcat -s godot | grep ATEST
```

The preset sets `permissions/internet=true` so the test scene can open `rtsp://` URLs, and `atest.gd` accepts full URLs in its file list next to the `res://media/` names.

Read the `ATEST DEV` lines for the devices and each `ATEST RESULT` for the decoder: 8-bit H.264 and HEVC should show `device='mediacodec'` with a checksum close to software, the 4:4:4 clips and H.264 High 10 fall back to software (`device=''`), and `ATEST_DONE` ends the run. The package id and the unsigned debug export are for test devices only.
