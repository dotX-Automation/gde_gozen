extends SceneTree
# Reads GOZEN_FILE (an RTSP path whose publisher plays flip.ts once) from the first frame to the end of the stream on one connection, polling the path with an RTSP DESCRIBE until it exists, then opening (OPEN_WAIT_S, default 20).
# The hardware devices are opened first, then READY_FILE (when set) is created, which tells the runner to start the publisher, so the reader joins within a few frames of the first one. Records the collapsed device sequence and the frame total: PASS when the sequence equals EXPECT (for example "cuda,,cuda") and the total is at most EXPECT_FRAMES and at least two GOPs (60) fewer, the joining reader lands on the first or second keyframe after the path appears.
func _exists(url: String) -> bool:
	var rest := url.trim_prefix("rtsp://")
	var hp := rest.get_slice("/", 0)
	var tcp := StreamPeerTCP.new()
	if tcp.connect_to_host(hp.get_slice(":", 0), int(hp.get_slice(":", 1))) != OK:
		return false
	var t := Time.get_ticks_msec()
	while tcp.get_status() == StreamPeerTCP.STATUS_CONNECTING and Time.get_ticks_msec() - t < 500:
		tcp.poll()
	if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	tcp.put_data(("DESCRIBE %s RTSP/1.0\r\nCSeq: 1\r\nAccept: application/sdp\r\n\r\n" % url).to_utf8_buffer())
	while Time.get_ticks_msec() - t < 1000:
		tcp.poll()
		if tcp.get_available_bytes() >= 12:
			var r: String = tcp.get_utf8_string(12)
			tcp.disconnect_from_host()
			return r.ends_with(" 200")
	return false

func _init() -> void:
	var path := OS.get_environment("GOZEN_FILE")
	GoZenVideo.open_hardware_devices()
	var v := GoZenVideo.new()
	if OS.get_environment("READY_FILE") != "":
		FileAccess.open(OS.get_environment("READY_FILE"), FileAccess.WRITE).close()
	if OS.get_environment("GOZEN_DEBUG") == "1":
		v.enable_debug()
	var t0 := Time.get_ticks_msec()
	var wait := int(OS.get_environment("OPEN_WAIT_S")) if OS.get_environment("OPEN_WAIT_S") != "" else 20
	var opened := false
	var open_ms := 0
	var found_ms := 0
	while Time.get_ticks_msec() - t0 < wait * 1000:
		if _exists(path):
			found_ms = Time.get_ticks_msec() - t0
			var t1 := Time.get_ticks_msec()
			if v.open(path) == OK:
				open_ms = Time.get_ticks_msec() - t1
				opened = true
				break
		OS.delay_msec(20)
	var segs := [v.get_hardware_device()]
	var n := 0
	var max_gap := 0
	var last := Time.get_ticks_msec()
	if opened:
		n = 1
		while v.next_frame(false):
			n += 1
			max_gap = maxi(max_gap, Time.get_ticks_msec() - last)
			last = Time.get_ticks_msec()
			if v.get_hardware_device() != segs[-1]:
				segs.append(v.get_hardware_device())
	var expect_n := int(OS.get_environment("EXPECT_FRAMES"))
	var seq := ",".join(segs)
	print("RTSP_FLIP found_ms=%d open_ms=%d opened=%s frames=%d expect=%d devices=%s max_gap_ms=%d" % [found_ms, open_ms, opened, n, expect_n, seq, max_gap])
	var ok: bool = opened and seq == OS.get_environment("EXPECT") and n >= expect_n - 60 and n <= expect_n
	print("RTSP_FLIP_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
