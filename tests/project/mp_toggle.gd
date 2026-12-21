extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _wait(ms: int) -> void:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end:
		await process_frame
func _run() -> void:
	var ok := true
	var p := MediaPlayback.new()
	p.autoplay = true; p.loop = true; p.visible = false
	root.add_child(p)
	var frames := [0]
	p.frame_changed.connect(func(_n): frames[0] += 1)
	p.open(OS.get_environment("GOZEN_FILE"))
	await _wait(1500)
	var hw := p.get_video_hardware_device()
	p.video_hardware_decoding = false
	await _wait(500)
	var sw := p.get_video_hardware_device()
	p.video_hardware_decoding = true
	await _wait(500)
	var back := p.get_video_hardware_device()
	p.pause()
	await _wait(100)
	var frame_pause: int = p.current_frame
	p.video_hardware_decoding = false
	await _wait(300)
	var paused := p.get_video_hardware_device()
	var frame_paused: int = p.current_frame
	p.play()
	await _wait(500)
	var resumed := p.get_video_hardware_device()
	var f0: int = frames[0]
	p.reselect_video_decoder()
	await _wait(500)
	print("MP hw=%s sw=%s back=%s paused=%s resumed=%s frame=%d/%d frames=%d->%d" % [hw, sw, back, paused, resumed, frame_pause, frame_paused, f0, frames[0]])
	ok = ok and hw == OS.get_environment("HW_DEVICE") and sw == "" and back == hw and paused == hw and resumed == "" and frame_pause == frame_paused and frames[0] > f0
	p.close()
	ok = ok and p.get_video_hardware_device() == ""
	print("MP_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
