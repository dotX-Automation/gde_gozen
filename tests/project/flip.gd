extends SceneTree
# Decodes the whole GOZEN_FILE with next_frame(false) and records the device of every frame. EXPECT is the expected device
# sequence with repeats collapsed (for example "cuda,,cuda"), EXPECT_FRAMES the expected total including frame 0.
# Every frame's checksum must equal a software-only decode of the same file. GOZEN_DEBUG=1 turns the debug log on and
# prints a FLIP_CHANGE line at each device change, after the log lines of the next_frame() that made it.
# RESELECT_AT, when set, calls reselect_decoder() before decoding that frame, HW_OFF_AT and HW_ON_AT set hardware_decoding
# to false and to true before decoding theirs, CLOSE_AT calls GoZenVideo.close_hardware_devices() before decoding its frame.
# DROPS is the count of frames the decode is expected to lose (a transient fault), default 0.
func _sum(v: GoZenVideo) -> int:
	var y: PackedByteArray = v.get_y_data().get_data()
	var s := 0
	for i in range(0, y.size(), 97):
		s += y[i]
	return s
func _init() -> void:
	var path := OS.get_environment("GOZEN_FILE")
	var r := GoZenVideo.new(); r.hardware_decoding = false
	var ok := r.open(path) == OK
	var ref := [_sum(r)]
	while r.next_frame(false):
		ref.append(_sum(r))
	var v := GoZenVideo.new()
	var debug := OS.get_environment("GOZEN_DEBUG") == "1"
	if debug: v.enable_debug()
	ok = ok and v.open(path) == OK
	var devices := [v.get_hardware_device()]
	var segments := ["%s@0" % devices[0]]
	var misses := []
	if _sum(v) != ref[0]: misses.append(0)
	var reselect_at := int(OS.get_environment("RESELECT_AT")) if OS.get_environment("RESELECT_AT") != "" else -1
	var off_at := int(OS.get_environment("HW_OFF_AT")) if OS.get_environment("HW_OFF_AT") != "" else -1
	var on_at := int(OS.get_environment("HW_ON_AT")) if OS.get_environment("HW_ON_AT") != "" else -1
	while true:
		if v.get_current_frame() + 1 == reselect_at: v.reselect_decoder()
		if v.get_current_frame() + 1 == off_at: v.hardware_decoding = false
		if v.get_current_frame() + 1 == on_at: v.hardware_decoding = true
		if v.get_current_frame() + 1 == int(OS.get_environment("CLOSE_AT") if OS.get_environment("CLOSE_AT") != "" else "-1"): GoZenVideo.close_hardware_devices()
		if not v.next_frame(false): break
		var n := v.get_current_frame()
		var d := v.get_hardware_device()
		if d != devices[-1]:
			segments.append("%s@%d" % [d, n])
			if debug: print("FLIP_CHANGE frame=%d device='%s'" % [n, d])
		devices.append(d)
		if n >= ref.size() or _sum(v) != ref[n]: misses.append(n)
	var total := v.get_current_frame() + 1
	var seq := ",".join(segments.map(func(s): return s.get_slice("@", 0)))
	print("FLIP file=%s total=%d decoded=%d ref_total=%d devices=%s misses=%d first_misses=%s" % [path.get_file(), total, devices.size(), ref.size(), " ".join(segments), misses.size(), misses.slice(0, 8)])
	ok = ok and total == int(OS.get_environment("EXPECT_FRAMES")) and total == ref.size()
	ok = ok and devices.size() == total - int(OS.get_environment("DROPS"))
	ok = ok and seq == OS.get_environment("EXPECT") and misses.is_empty()
	print("FLIP_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
