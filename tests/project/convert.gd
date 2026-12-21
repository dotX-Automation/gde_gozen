extends SceneTree
func _init() -> void:
	var v := GoZenVideo.new()
	if OS.get_environment("GOZEN_HW") == "0":
		v.hardware_decoding = false
	var ok := v.open(OS.get_environment("GOZEN_FILE")) == OK
	var first := v.get_pixel_format()
	var n := 0
	while v.next_frame(false):
		n += 1
	print("CONVERT frames=%d first=%s last=%s device='%s'" % [n, first, v.get_pixel_format(), v.get_hardware_device()])
	ok = ok and n >= int(OS.get_environment("CONVERT_MIN_FRAMES")) and v.get_pixel_format() != first
	print("CONVERT_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
