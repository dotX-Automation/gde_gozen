extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _wait(ms: int) -> void:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end:
		await process_frame
func _run() -> void:
	var p := MediaPlayback.new()
	p.autoplay = true; p.visible = false; p.network_timeout = 8.0
	root.add_child(p)
	var opened := [false]
	p.media_opened.connect(func(): opened[0] = true)
	p.open("tcp://127.0.0.1:9998")
	await _wait(1000)
	var before: bool = opened[0]
	p.video_hardware_decoding = false
	await _wait(6000)
	var dev := p.get_video_hardware_device()
	print("MPO opened_before=%s opened=%s device='%s'" % [before, opened[0], dev])
	var ok: bool = (not before) and opened[0] and dev == ""
	p.close()
	print("MPO_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
