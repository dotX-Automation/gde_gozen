extends SceneTree
# Plays TRUNC_FILE, a scratch copy of GOZEN_FILE, with loop on, then truncates it to 0 bytes and calls
# reselect_video_decoder(): the reselection finds no decoder and the video closes itself. MediaPlayback must emit
# media_error once ("Cannot decode video") and stop presenting frames. The caller counts "Video is not open" lines.
func _initialize() -> void:
	_run.call_deferred()
func _wait(ms: int) -> void:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end:
		await process_frame
func _run() -> void:
	var path := OS.get_environment("TRUNC_FILE")
	DirAccess.copy_absolute(OS.get_environment("GOZEN_FILE"), path)
	var p := MediaPlayback.new()
	p.autoplay = true; p.loop = true; p.visible = false; p.audio_enable = false
	root.add_child(p)
	var opened := [false]
	var errors := []
	var frames := [0]
	p.media_opened.connect(func(): opened[0] = true)
	p.media_error.connect(func(m): errors.append(m))
	p.frame_changed.connect(func(_n): frames[0] += 1)
	p.open(path)
	var deadline := Time.get_ticks_msec() + 10000
	while not opened[0] and errors.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	await _wait(500)
	OS.execute("truncate", ["-s", "0", path])
	p.reselect_video_decoder()
	await _wait(500)
	var f0: int = frames[0]
	await _wait(1000)
	print("MPC opened=%s errors=%s frames_after=%d" % [opened[0], errors, frames[0] - f0])
	var ok: bool = opened[0] and errors.size() == 1 and str(errors[0]).begins_with("Cannot decode video") and frames[0] == f0
	p.close()
	DirAccess.remove_absolute(path)
	print("MPC_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
