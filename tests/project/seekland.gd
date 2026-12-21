extends SceneTree
# Software only: decodes the reference sequentially recording each frame's checksum, then seek_frame(n) for every frame n
# must return OK and leave frame n in the planes with current_frame n.
# REF_FILE, when set, decodes the reference from another file of the same content (an MP4 for a TS).
# GOZEN_HW=1 seeks with hardware decoding on (the reference stays software), EXPECT_FRAME_COUNT checks get_frame_count().
func _sum(v: GoZenVideo) -> int:
	var y: PackedByteArray = v.get_y_data().get_data()
	var s := 0
	for i in range(0, y.size(), 97):
		s += y[i]
	return s
func _init() -> void:
	var path := OS.get_environment("GOZEN_FILE")
	var ref_path := OS.get_environment("REF_FILE") if OS.get_environment("REF_FILE") != "" else path
	var r := GoZenVideo.new(); r.hardware_decoding = false; r.open(ref_path)
	var sums := [_sum(r)]
	while r.next_frame(false):
		sums.append(_sum(r))
	var s := GoZenVideo.new(); s.hardware_decoding = OS.get_environment("GOZEN_HW") == "1"; s.open(path)
	var frame_count := s.get_frame_count()
	var open_ok: bool = _sum(s) == sums[0] and s.get_current_frame() == 0
	var misses := []
	var t0 := Time.get_ticks_msec()
	for n in sums.size():
		if s.seek_frame(n) != OK or s.get_current_frame() != n or _sum(s) != sums[n]:
			misses.append(n)
	var avg_ms := (Time.get_ticks_msec() - t0) / float(sums.size())
	print("SEEKLAND frames=%d frame_count=%d open_frame0=%s misses=%d first_misses=%s avg_seek_ms=%.1f device='%s'" % [sums.size(), frame_count, open_ok, misses.size(), misses.slice(0, 12), avg_ms, s.get_hardware_device()])
	var ok := open_ok and misses.is_empty()
	if OS.get_environment("EXPECT_FRAME_COUNT") != "": ok = ok and frame_count == int(OS.get_environment("EXPECT_FRAME_COUNT"))
	print("SEEKLAND_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
