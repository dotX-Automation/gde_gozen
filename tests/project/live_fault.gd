extends SceneTree
# MediaPlayback against live RTSP faults, network_timeout 5 s, on the server of rtsp_lib.sh (RTSP_BASE, RTSP_API, RTSP_NAME), with PUB_CMD (rtsp_pub.sh with its PORT) controlling the publishers.
# Video only (path lf): open, frame rate and one reader, the publisher killed (media_disconnected within 1 s, no frame after it, close() during the reconnect under 100 ms),
# the server frozen with docker pause (media_disconnected after 4 to 6 s and once in 12 s, no frame from 0.5 s into the freeze, close() 2 s into a freeze under 200 ms).
# Video and audio (path lf_av): the publisher killed and restarted at 640x480: media_reconnected, the same nodes, texture, material and volume, sound within 1 s, the new resolution and texture size,
# audio_disconnected and audio_reconnected once each, and `metadata` (null before open(), at media_opened h264 with a 48000 Hz stereo audio stream, the same instance after the reconnect, null after close()). Prints one LIVE_FAULT line per check and FAIL lines, then LIVE_FAULT_RESULT.
var _failures: Array[String] = []
var _checks := 0
var _capture: AudioEffectCapture
var _playbacks: Array[MediaPlayback] = []
var _base := OS.get_environment("RTSP_BASE") + "/"

func _initialize() -> void:
	AudioServer.add_bus_effect(0, AudioEffectCapture.new())
	_capture = AudioServer.get_bus_effect(0, 0) as AudioEffectCapture
	_run.call_deferred()

func _run() -> void:
	await _test_video()
	await _test_audio_video()
	for p in _playbacks:
		p.queue_free()
	for i in 10:
		await process_frame
	print("LIVE_FAULT checks=%d" % _checks)
	for f in _failures:
		print("FAIL " + f)
	print("LIVE_FAULT_RESULT=" + ("PASS" if _failures.is_empty() else "FAIL"))
	quit(1 if not _failures.is_empty() else 0)

func _test_video() -> void:
	_pub("start lf")
	if not await _wait_path("lf"):
		_expect("path lf published", false)
		return
	var p := _make()
	var tap := Tap.new(p)
	p.open(_base + "lf")
	await _wait_for(func() -> bool: return tap.count("media_opened") > 0, 10.0)
	_expect_range("live open, media_opened at (ms)", tap.first("media_opened").get("ms", 99999.0), 0.0, 10000.0)
	tap.mark()
	await _wait(1.0)
	_expect_range("live, frame_changed over 1 s", tap.frames, 25, 35)
	_expect_value("live, readers on the server", _readers("lf"), 1)

	tap.mark()
	_pub("stop lf")
	await _wait_for(func() -> bool: return tap.count("media_disconnected") > 0, 1.0)
	var lost := tap.first("media_disconnected")
	_expect_range("publisher killed, media_disconnected at (ms)", lost.get("ms", 99999.0), 0.0, 1000.0)
	await _wait(2.0)
	_expect_value("publisher killed, frame_changed after media_disconnected", tap.frames - lost.get("frames", 0), 0)
	_expect_range("close() 2 s into the reconnect (ms)", _close_ms(p), 0.0, 100.0)
	await _drop(p)

	_pub("start lf")
	await _wait_path("lf")
	p = _make()
	tap = Tap.new(p)
	p.open(_base + "lf")
	await _wait_for(func() -> bool: return tap.count("media_opened") > 0, 10.0)
	await _wait(1.0)
	_docker("pause")
	tap.mark()
	await _wait_for(func() -> bool: return tap.count("media_disconnected") > 0, 12.0)
	_expect_range("server frozen, media_disconnected at (ms)", tap.first("media_disconnected").get("ms", 99999.0), 4000.0, 6000.0)
	await _wait(maxf(0.0, 12.0 - (Time.get_ticks_usec() / 1000.0 - tap.t0) / 1000.0))
	_expect_value("server frozen, media_disconnected count over 12 s", tap.count("media_disconnected"), 1)
	var late: Array[float] = []
	for t in tap.frame_times:
		if t >= 500.0:
			late.append(t)
	_expect_value("server frozen, frame_changed from 0.5 s into the freeze", late, [])

	_docker("unpause")
	await _wait_for(func() -> bool: return tap.count("media_reconnected") > 0, 10.0)
	await _wait(1.0)
	_docker("pause")
	await _wait(2.0)
	_expect_range("close() 2 s into a freeze (ms)", _close_ms(p), 0.0, 200.0)
	_docker("unpause")
	await _drop(p)
	_pub("stop lf")

func _test_audio_video() -> void:
	_pub("start lf_av", "PUB_AUDIO=1")
	if not await _wait_path("lf_av"):
		_expect("path lf_av published", false)
		return
	var p := _make()
	var tap := Tap.new(p)
	var vt: TextureRect = p.video_texture
	var tex: Texture2D = vt.texture
	var mat: Material = vt.material
	var ap: AudioStreamPlayer = p.audio_player
	ap.volume_linear = 0.5
	_expect("lf_av metadata null before open()", p.metadata == null)
	var seen: Array[GoZenMetadata] = []
	p.media_opened.connect(func() -> void: seen.append(p.metadata))
	p.open(_base + "lf_av")
	await _wait_for(func() -> bool: return tap.count("media_opened") > 0, 10.0)
	var m: GoZenMetadata = seen[0] if not seen.is_empty() else null
	var vs: PackedInt32Array = m.get_video_streams() if m != null else PackedInt32Array()
	var as_: PackedInt32Array = m.get_audio_streams() if m != null else PackedInt32Array()
	_expect_value("lf_av metadata at media_opened: video codec, audio sample rate, channels",
			[m.get_stream_codec(vs[0]) if not vs.is_empty() else null, m.get_audio_sample_rate(as_[0]) if not as_.is_empty() else null, m.get_audio_channels(as_[0]) if not as_.is_empty() else null],
			["h264", 48000, 2])
	await _wait(1.0)
	tap.mark()
	_pub("stop lf_av")
	await _wait_for(func() -> bool: return tap.count("media_disconnected") > 0, 5.0)
	await _wait(1.0)
	_pub("start lf_av", "PUB_AUDIO=1 PUB_SIZE=640x480")
	await _wait_for(func() -> bool: return tap.count("media_reconnected") > 0, 20.0)
	_expect_range("lf_av restarted, media_reconnected at (ms)", tap.first("media_reconnected").get("ms", 99999.0), 0.0, 20000.0)
	_expect_value("same video_texture, texture, material, audio_player after the reconnect",
			[p.video_texture == vt, p.video_texture.texture == tex, p.video_texture.material == mat, p.audio_player == ap], [true, true, true, true])
	_expect("volume_linear as set after the reconnect", is_equal_approx(ap.volume_linear, 0.5))
	_expect_range("lf_av restarted, peak in the 1 s after media_reconnected", await _peak(1.0), 0.05, 100.0)
	_expect_value("lf_av restarted at 640x480, resolution and texture size",
			[p.resolution, p.video_texture.texture.get_size()], [Vector2i(640, 480), Vector2(640, 480)])
	_expect_value("lf_av restarted, audio_disconnected and audio_reconnected",
			[tap.count("audio_disconnected"), tap.count("audio_reconnected")], [1, 1])
	_expect("lf_av metadata the same instance after the reconnect", m != null and p.metadata == m)
	p.close()
	_expect("lf_av metadata null after close()", p.metadata == null)
	await _drop(p)
	_pub("stop lf_av")

func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)

func _expect_value(label: String, got: Variant, expected: Variant) -> void:
	print("LIVE_FAULT %s: got %s, expected %s" % [label, got, expected])
	_expect("%s (got %s, expected %s)" % [label, got, expected], got == expected)

func _expect_range(label: String, got: float, low: float, high: float) -> void:
	print("LIVE_FAULT %s: got %.2f, expected %.2f to %.2f" % [label, got, low, high])
	_expect("%s (got %.2f, expected %.2f to %.2f)" % [label, got, low, high], got >= low and got <= high)

# A hidden, autoplaying, looping playback with a 5 s network_timeout.
func _make() -> MediaPlayback:
	var p := MediaPlayback.new()
	p.autoplay = true
	p.loop = true
	p.network_timeout = 5.0
	p.visible = false
	root.add_child(p)
	_playbacks.append(p)
	return p

func _drop(p: MediaPlayback) -> void:
	_playbacks.erase(p)
	p.queue_free()
	await process_frame

# Calls close() and returns how long it blocked, in milliseconds.
func _close_ms(p: MediaPlayback) -> float:
	var a := Time.get_ticks_usec()
	p.close()
	return (Time.get_ticks_usec() - a) / 1000.0

func _wait(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000)
	while Time.get_ticks_msec() < end:
		await process_frame

func _wait_for(done: Callable, sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000)
	while not done.call() and Time.get_ticks_msec() < end:
		await process_frame

# The master bus peak over the next sec seconds.
func _peak(sec: float) -> float:
	_capture.clear_buffer()
	var end := Time.get_ticks_msec() + int(sec * 1000)
	var peak := 0.0
	while Time.get_ticks_msec() < end:
		await process_frame
		var n := _capture.get_frames_available()
		if n > 0:
			for f: Vector2 in _capture.get_buffer(n):
				peak = maxf(peak, maxf(absf(f.x), absf(f.y)))
	return peak

# Runs PUB_CMD with args, after the environment assignments in env, and waits for it.
func _pub(args: String, env := "") -> void:
	OS.execute("bash", ["-c", "%s %s %s" % [env, OS.get_environment("PUB_CMD"), args]])

# Runs docker pause or unpause on the server container.
func _docker(action: String) -> void:
	OS.execute("docker", [action, OS.get_environment("RTSP_NAME")])

# Waits until the server reports the path as ready, up to 10 s.
func _wait_path(path: String) -> bool:
	var end := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < end:
		if _api(path).get("ready", false):
			return true
		await _wait(0.2)
	return false

func _readers(path: String) -> int:
	return (_api(path).get("readers", []) as Array).size()

# The server's JSON description of the path, or an empty Dictionary.
func _api(path: String) -> Dictionary:
	var out: Array = []
	OS.execute("curl", ["-s", "--max-time", "2", OS.get_environment("RTSP_API") + "/" + path], out)
	var parsed: Variant = JSON.parse_string(out[0] if not out.is_empty() else "")
	return parsed if parsed is Dictionary else {}

# Records every signal of one playback with its time in ms since the tap was made or last marked.
class Tap extends RefCounted:
	var events: Array[Dictionary] = []
	var frames := 0
	var frame_times: Array[float] = []
	var t0 := 0.0

	func _init(p: MediaPlayback) -> void:
		t0 = Time.get_ticks_usec() / 1000.0
		for s in ["media_opened", "media_closed", "media_ended", "media_disconnected", "media_reconnected", "audio_disconnected", "audio_reconnected", "playback_started", "playback_paused"]:
			p.get(s).connect(_add.bind(s, ""))
		p.media_error.connect(func(message: String) -> void: _add("media_error", message))
		p.frame_changed.connect(func(_n: int) -> void: _on_frame())

	func _on_frame() -> void:
		frames += 1
		frame_times.append(Time.get_ticks_usec() / 1000.0 - t0)

	func _add(signal_name: String, arg: String) -> void:
		events.append({"name": signal_name, "ms": Time.get_ticks_usec() / 1000.0 - t0, "arg": arg, "frames": frames})

	# Forgets what was recorded and restarts the clock.
	func mark() -> void:
		events.clear()
		frames = 0
		frame_times.clear()
		t0 = Time.get_ticks_usec() / 1000.0

	# The first event named signal_name, or an empty Dictionary.
	func first(signal_name: String) -> Dictionary:
		for e in events:
			if e["name"] == signal_name:
				return e
		return {}

	func count(signal_name: String) -> int:
		var n := 0
		for e in events:
			if e["name"] == signal_name:
				n += 1
		return n
