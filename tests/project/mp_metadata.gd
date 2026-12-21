extends SceneTree
# Checks MediaPlayback.metadata on GOZEN_FILE (a clip with H.264 video and 48000 Hz stereo audio): null before open(), set before the
# media_opened that resolves the open, null again right after a second open() and after close(), kept by the media_error of an open
# that has nothing to play (still the same instance one frame later), null at the media_error of a missing path, and still null after
# a close() that came before the probe of a local file finished.
func _initialize() -> void:
	_run.call_deferred()
func _wait_for(done: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while not done.call() and Time.get_ticks_msec() < deadline:
		await process_frame
func _run() -> void:
	var path := OS.get_environment("GOZEN_FILE")
	var p := MediaPlayback.new()
	p.visible = false
	root.add_child(p)
	var opened := [0]
	var seen := []
	var errors := []
	p.media_opened.connect(func(): opened[0] += 1; seen.append(p.metadata))
	p.media_error.connect(func(m): errors.append([m, p.metadata]))
	var ok: bool = p.metadata == null
	p.open(path)
	await _wait_for(func(): return opened[0] > 0)
	var m: GoZenMetadata = seen[0] if not seen.is_empty() else null
	ok = ok and m != null
	var codec := ""
	var rate := 0
	var channels := 0
	if m != null and not m.get_video_streams().is_empty() and not m.get_audio_streams().is_empty():
		codec = m.get_stream_codec(m.get_video_streams()[0])
		var a := m.get_audio_streams()[0]
		rate = m.get_audio_sample_rate(a)
		channels = m.get_audio_channels(a)
	ok = ok and codec == "h264" and rate == 48000 and channels == 2
	p.open(path)
	ok = ok and p.metadata == null
	await _wait_for(func(): return opened[0] > 1)
	var m2: GoZenMetadata = seen[1] if seen.size() > 1 else null
	ok = ok and m2 != null and m2 != m
	p.close()
	ok = ok and p.metadata == null
	p.video_enable = false
	p.audio_enable = false
	p.open(path)
	await _wait_for(func(): return not errors.is_empty())
	var err := str(errors[0][0]) if not errors.is_empty() else ""
	var e = errors[0][1] if not errors.is_empty() else null
	ok = ok and err.begins_with("Nothing to play") and e != null
	await process_frame
	ok = ok and p.metadata != null and p.metadata == e
	p.close()
	ok = ok and p.metadata == null
	p.video_enable = true
	p.audio_enable = true
	errors.clear()
	p.open(path + ".missing")
	await _wait_for(func(): return not errors.is_empty())
	var miss := str(errors[0][0]) if not errors.is_empty() else ""
	ok = ok and miss.begins_with("Cannot open") and errors[0][1] == null and p.metadata == null
	p.close()
	p.open(path)
	OS.delay_msec(300)
	p.close()
	for i in 5:
		await process_frame
	ok = ok and p.metadata == null
	print("MPM codec=%s rate=%d channels=%d opened=%d error=%s" % [codec, rate, channels, opened[0], err])
	print("MPM_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
