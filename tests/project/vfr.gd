extends SceneTree
# Decodes GOZEN_FILE sequentially (software): get_current_frame() must equal the sequential count at every frame and
# stay within get_frame_count() - 1.
func _init() -> void:
	var v := GoZenVideo.new(); v.hardware_decoding = false
	var ok := v.open(OS.get_environment("GOZEN_FILE")) == OK and v.get_current_frame() == 0
	var n := 0
	var jumps := 0
	while v.next_frame(false):
		n += 1
		if v.get_current_frame() != n: jumps += 1
	var fc := v.get_frame_count()
	print("VFR frame_count=%d decoded=%d last_index=%d index_jumps=%d fps=%.3f" % [fc, n + 1, v.get_current_frame(), jumps, v.get_framerate()])
	ok = ok and jumps == 0 and v.get_current_frame() == n and v.get_current_frame() <= fc - 1
	print("VFR_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
