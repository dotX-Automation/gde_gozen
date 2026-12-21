extends SceneTree
# seek_frame(get_frame_count() - 1) on GOZEN_FILE in software must return OK and land on that index, with no frame after.
func _init() -> void:
	var v := GoZenVideo.new(); v.hardware_decoding = false
	v.open(OS.get_environment("GOZEN_FILE"))
	var n := v.get_frame_count()
	var e := v.seek_frame(n - 1)
	var current := v.get_current_frame()
	var more := v.next_frame(false)
	print("LASTSEEK frame_count=%d duration_us=%d seek(%d)=%d current=%d more=%s" % [n, v.get_duration_us(), n - 1, e, current, more])
	var ok := n > 0 and e == OK and current == n - 1 and not more
	print("LASTSEEK_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
