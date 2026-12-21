extends SceneTree
# Decodes GOZEN_FILE, a seekable live source (a raw H.264 elementary stream), with hardware decoding on, running ACTIONS:
# a comma list of <shown frame>:<off|on|reselect> applied before decoding the next frame. Every shown picture must match a
# frame of a software-only reference decode, in order, each at most MAX_GAP reference frames after the previous one
# (default 70), and playback must reach the reference's last frame with the video open throughout.
# EXPECT is the expected device sequence with repeats collapsed (for example "cuda,,cuda"). Prints the MB the process read during that decode (rchar of /proc/<pid>/io).
func _sum(v: GoZenVideo) -> int:
	var y: PackedByteArray = v.get_y_data().get_data()
	var s := 0
	for i in range(0, y.size(), 97):
		s += y[i]
	return s
func _rchar() -> int:
	var out := []
	OS.execute("cat", ["/proc/%d/io" % OS.get_process_id()], out)
	return int(str(out[0]).get_slice("rchar: ", 1).get_slice("\n", 0))
func _init() -> void:
	var path := OS.get_environment("GOZEN_FILE")
	var max_gap := int(OS.get_environment("MAX_GAP")) if OS.get_environment("MAX_GAP") != "" else 70
	var r := GoZenVideo.new(); r.hardware_decoding = false
	var ok := r.open(path) == OK
	var ref := [_sum(r)]
	while r.next_frame(false):
		ref.append(_sum(r))
	var actions := {}
	for a in OS.get_environment("ACTIONS").split(",", false):
		actions[int(a.get_slice(":", 0))] = a.get_slice(":", 1)
	var v := GoZenVideo.new()
	if OS.get_environment("GOZEN_DEBUG") == "1": v.enable_debug()
	ok = ok and v.open(path) == OK
	var segments := ["%s@0" % v.get_hardware_device()]
	var last_device := v.get_hardware_device()
	var at := ref.find(_sum(v))
	var shown := 1
	var unmatched := 0
	var gaps := []
	var pending_gap := false
	var max_jump := 0
	var t0 := Time.get_ticks_msec()
	var r0 := _rchar()
	while true:
		var action: String = actions.get(shown - 1, "")
		if action == "off": v.hardware_decoding = false
		elif action == "on": v.hardware_decoding = true
		elif action == "reselect": v.reselect_decoder()
		if action != "": pending_gap = true
		if not v.next_frame(false): break
		shown += 1
		var d := v.get_hardware_device()
		if d != last_device:
			segments.append("%s@%d" % [d, shown - 1])
			last_device = d
		var j := ref.find(_sum(v), at + 1)
		if j < 0:
			unmatched += 1
			continue
		if pending_gap:
			gaps.append(j - at)
			pending_gap = false
		max_jump = maxi(max_jump, j - at)
		at = j
	var ms := Time.get_ticks_msec() - t0
	var read_mb := (_rchar() - r0) / 1048576.0
	var seq := ",".join(segments.map(func(s): return s.get_slice("@", 0)))
	print("RAWES file=%s ref=%d shown=%d unmatched=%d last_ref=%d gaps=%s max_jump=%d open=%s devices=%s ms=%d read_mb=%.1f" % [path.get_file(), ref.size(), shown, unmatched, at, gaps, max_jump, v.is_open(), " ".join(segments), ms, read_mb])
	ok = ok and v.is_open() and at == ref.size() - 1 and unmatched == 0 and gaps.size() == actions.size()
	ok = ok and max_jump <= max_gap and seq == OS.get_environment("EXPECT")
	print("RAWES_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
