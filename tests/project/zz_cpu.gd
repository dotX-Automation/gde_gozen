extends SceneTree


func _cpu_ms() -> float:
	var f := FileAccess.open("/proc/self/stat", FileAccess.READ)
	var parts := f.get_as_text().split(") ")[1].split(" ")
	return (parts[11].to_float() + parts[12].to_float()) * 10.0


func _initialize() -> void:
	var v := GoZenVideo.new()
	v.set_hardware_decoding(OS.get_environment("HW") == "1")
	v.open(OS.get_environment("GOZEN_FILE"))
	var c0 := _cpu_ms()
	var t := Time.get_ticks_msec()
	var n := 0
	while Time.get_ticks_msec() - t < 15000:
		if not v.next_frame(false):
			v.seek_frame(0)
		n += 1
		OS.delay_msec(maxi(0, n * 33 - (Time.get_ticks_msec() - t)))
	var wall := Time.get_ticks_msec() - t
	print("CPU device='%s' %d frames in %d ms, cpu %.0f ms = %.2f cores" % [v.get_hardware_device(), n, wall, _cpu_ms() - c0, (_cpu_ms() - c0) / wall])
	v.close()
	quit()
