extends SceneTree
# MediaPlayback on a live RTSP path (GOZEN_FILE) with autoplay: video_hardware_decoding false then true while playing (get_video_hardware_device() follows HW_DEVICE, "", HW_DEVICE),
# then RESTART_CMD (a command line run without waiting) stops and starts the publisher on the same path: MediaPlayback must report media_disconnected, reconnect (media_reconnected), keep producing frames and select the hardware decoder again.
# media_opened must fire once, media_error and media_ended never.
var _p: MediaPlayback
var _events: Array = []
var _frames := [0]

func _wait(ms: int) -> void:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end:
		await process_frame

func _wait_for(cond: Callable, ms: int) -> bool:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var hw := OS.get_environment("HW_DEVICE")
	_p = MediaPlayback.new()
	_p.autoplay = true
	_p.visible = false
	_p.audio_enable = false
	root.add_child(_p)
	for s in ["media_opened", "media_disconnected", "media_reconnected", "media_ended"]:
		_p.get(s).connect(func(): _events.append(s))
	_p.media_error.connect(func(m): _events.append("media_error: " + m))
	_p.frame_changed.connect(func(_n): _frames[0] += 1)
	_p.open(OS.get_environment("GOZEN_FILE"))
	var up: bool = await _wait_for(func(): return _frames[0] > 30, 15000)
	var d0 := _p.get_video_hardware_device()
	_p.video_hardware_decoding = false
	await _wait(1500)
	var d1 := _p.get_video_hardware_device()
	_p.video_hardware_decoding = true
	await _wait(1500)
	var d2 := _p.get_video_hardware_device()
	var f0: int = _frames[0]
	OS.create_process("bash", ["-c", OS.get_environment("RESTART_CMD")])
	var lost: bool = await _wait_for(func(): return _events.has("media_disconnected"), 15000)
	var back: bool = await _wait_for(func(): return _events.has("media_reconnected"), 30000)
	var f1: int = _frames[0]
	await _wait(2000)
	var d3 := _p.get_video_hardware_device()
	print("RTSP_PLAYBACK up=%s devices=['%s','%s','%s'] frames=%d->%d->%d lost=%s reconnected=%s after_restart='%s' events=%s" % [up, d0, d1, d2, f0, f1, _frames[0], lost, back, d3, _events])
	var ok: bool = up and d0 == hw and d1 == "" and d2 == hw and lost and back and _frames[0] > f1 and d3 == hw
	ok = ok and _events.count("media_opened") == 1 and _events.count("media_error") == 0 and _events.count("media_ended") == 0
	for e in _events:
		ok = ok and not e.begins_with("media_error")
	_p.close()
	print("RTSP_PLAYBACK_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
