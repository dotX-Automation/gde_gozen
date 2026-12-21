extends SceneTree

var ok := true


func check(cond: bool, label: String) -> void:
	if not cond:
		print("HWT_FAIL ", label)
		ok = false


func nv_asleep() -> bool:
	var path := OS.get_environment("HWT_NV_STATUS")
	if path.is_empty():
		return true
	var file := FileAccess.open(path, FileAccess.READ)
	return file != null and file.get_line().strip_edges() == "suspended"


func set_flip(default: PackedStringArray, stop: Array) -> void:
	var i := 0
	while not stop[0]:
		GoZenVideo.set_hardware_device_types(PackedStringArray() if i % 2 == 0 else default)
		i += 1


func decode_section(default: PackedStringArray) -> void:
	var gozen_file := OS.get_environment("GOZEN_FILE")
	var flip_file := OS.get_environment("FLIP_FILE")
	GoZenVideo.set_hardware_device_types([])
	var v := GoZenVideo.new()
	check(v.open(gozen_file) == OK, "empty list: open")
	check(v.next_frame(false), "empty list: next_frame")
	check(v.get_hardware_device() == "", "empty list: device '%s'" % v.get_hardware_device())
	check(GoZenVideo.get_hardware_devices().is_empty(), "empty list: get_hardware_devices not empty")
	var f := GoZenVideo.new()
	check(f.open(flip_file) == OK, "empty list: open flip")
	for i in 180:
		if not f.next_frame(false):
			break
		if f.get_hardware_device() != "":
			check(false, "empty list: flip frame %d device '%s'" % [i, f.get_hardware_device()])
			break
	GoZenVideo.set_hardware_device_types(default)
	var stop := [false]
	var th := Thread.new()
	th.start(set_flip.bind(default, stop))
	for n in 3:
		var w := GoZenVideo.new()
		check(w.open(gozen_file) == OK, "flipping: open %d" % n)
		for i in 10:
			if not w.next_frame(false):
				check(false, "flipping: open %d next_frame at %d" % [n, i])
				break
	stop[0] = true
	th.wait_to_finish()
	GoZenVideo.set_hardware_device_types(default)


func hybrid_section() -> void:
	GoZenVideo.set_hardware_device_types(["vaapi"])
	check(nv_asleep(), "vaapi only: NVIDIA awake at start")
	var v := GoZenVideo.new()
	check(v.open(OS.get_environment("GOZEN_FILE")) == OK, "vaapi only: open")
	for i in 30:
		var decoded := v.next_frame(false)
		if not decoded or v.get_hardware_device() != "vaapi":
			check(false, "vaapi only: frame %d decoded=%s device '%s'" % [i, decoded, v.get_hardware_device()])
			break
	var opened := GoZenVideo.open_hardware_devices().keys()
	check(opened == ["vaapi"], "vaapi only: open_hardware_devices keys %s" % [opened])
	check(nv_asleep(), "vaapi only: NVIDIA awake after open_hardware_devices")
	GoZenVideo.set_hardware_device_types(["cuda", "vaapi"])
	check(v.next_frame(false), "cuda,vaapi: next_frame before reselect")
	check(v.get_hardware_device() == "vaapi", "cuda,vaapi: before reselect device '%s'" % v.get_hardware_device())
	v.reselect_decoder()
	check(v.next_frame(false), "cuda,vaapi: next_frame after reselect")
	check(v.get_hardware_device() == "cuda", "cuda,vaapi: after reselect device '%s'" % v.get_hardware_device())
	var keys := GoZenVideo.get_hardware_devices().keys()
	check(keys == ["cuda", "vaapi"], "cuda,vaapi: get_hardware_devices keys %s" % [keys])
	GoZenVideo.set_hardware_device_types(["vaapi", "cuda"])
	v.reselect_decoder()
	check(v.next_frame(false), "vaapi,cuda: next_frame after reselect")
	check(v.get_hardware_device() == "vaapi", "vaapi,cuda: device '%s'" % v.get_hardware_device())
	GoZenVideo.set_hardware_device_types(["vaapi"])
	GoZenVideo.close_hardware_devices()
	GoZenVideo.set_hardware_device_types(["cuda", "vaapi", "vulkan"])
	var devices := GoZenVideo.get_hardware_devices()
	check(devices.keys() == ["cuda", "vaapi", "vulkan"], "after close: keys %s" % [devices.keys()])
	for t in devices:
		check(devices[t].state == "untried", "after close: %s is %s" % [t, devices[t].state])


func list_section(default: PackedStringArray) -> void:
	check(",".join(default) == OS.get_environment("HWT_DEFAULT"), "default list '%s'" % ",".join(default))
	check(GoZenVideo.get_hardware_devices().keys() == Array(default), "default: get_hardware_devices keys")
	GoZenVideo.set_hardware_device_types(["VULKAN", " vaapi ", "bogus", "d3d11va", "qsv", "vulkan"])
	var got := Array(GoZenVideo.get_hardware_device_types())
	check(got == ["vulkan", "vaapi"], "normalized list %s" % [got])
	var keys := GoZenVideo.get_hardware_devices().keys()
	check(keys == ["vulkan", "vaapi"], "normalized: get_hardware_devices keys %s" % [keys])
	GoZenVideo.set_hardware_device_types([])
	check(GoZenVideo.get_hardware_device_types().is_empty(), "empty: get_hardware_device_types")
	check(GoZenVideo.get_hardware_devices().is_empty(), "empty: get_hardware_devices")
	check(GoZenVideo.open_hardware_devices().is_empty(), "empty: open_hardware_devices")
	GoZenVideo.set_hardware_device_types(default)
	check(GoZenVideo.get_hardware_device_types() == default, "restored default")
	var states := GoZenVideo.get_hardware_devices()
	for t in states:
		check(states[t].state == "untried", "empty list probed nothing: %s is %s" % [t, states[t].state])


func _init() -> void:
	var default := GoZenVideo.get_hardware_device_types()
	print("HWT default=%d" % default.size())
	if OS.get_environment("HWT_HYBRID") == "1":
		hybrid_section()
	elif OS.get_environment("HWT_DECODE") == "1":
		decode_section(default)
	else:
		list_section(default)
	print("HWT_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
