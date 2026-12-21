extends SceneTree
# Env: GOZEN_FILE, GOZEN_FRAMES, GOZEN_REPEAT, GOZEN_DEBUG, GOZEN_HW=0, TOGGLE_AT, GOZEN_TEST_HW="dxva2" (device types to list, comma separated, default list when empty).

func _init() -> void:
	if OS.get_environment("GOZEN_TEST_HW") != "":
		GoZenVideo.set_hardware_device_types(OS.get_environment("GOZEN_TEST_HW").split(",", false))
	for r in int(OS.get_environment("GOZEN_REPEAT")) if OS.get_environment("GOZEN_REPEAT") != "" else 1:
		_once()
	quit(0)

func _once() -> void:
	var path := OS.get_environment("GOZEN_FILE")
	var frames := int(OS.get_environment("GOZEN_FRAMES")) if OS.get_environment("GOZEN_FRAMES") != "" else 240
	var v := GoZenVideo.new()
	if OS.get_environment("GOZEN_DEBUG") == "1":
		v.enable_debug()
	if OS.get_environment("GOZEN_HW") == "0" and v.has_method("set_hardware_decoding"):
		v.set("hardware_decoding", false)
	var t0 := Time.get_ticks_usec()
	if v.open(path) != OK:
		print("RESULT fail open ", path)
		return
	var t1 := Time.get_ticks_usec()
	var n := 0
	var sum := 0
	var toggle_at := int(OS.get_environment("TOGGLE_AT")) if OS.get_environment("TOGGLE_AT") != "" else -1
	while n < frames:
		if n == toggle_at:
			v.hardware_decoding = false
		if not v.next_frame(false):
			break
		n += 1
		if n == 30:
			var y: PackedByteArray = v.get_y_data().get_data()
			for i in range(0, y.size(), 97):
				sum += y[i]
	var t2 := Time.get_ticks_usec()
	print("RESULT %s fmt=%s sws=%s open_ms=%.1f frames=%d fps=%.1f ysum30=%d full=%s device='%s'" % [path.get_file(), v.get_pixel_format(), v.is_using_sws(), (t1 - t0) / 1000.0, n, n / ((t2 - t1) / 1e6), sum, v.is_full_color_range(), v.get_hardware_device()])
	var t3 := Time.get_ticks_usec()
	v.close()
	print("CLOSE_MS %.1f" % ((Time.get_ticks_usec() - t3) / 1000.0))
