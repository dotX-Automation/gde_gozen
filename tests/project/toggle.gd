extends SceneTree
# Env: GOZEN_FILE, GOZEN_DEBUG, HW_DEVICE, GOZEN_TEST_HW="dxva2" (device types to list, comma separated, default list when empty).
# Decodes GOZEN_FILE to frame 90 with a reference decoder, then again switching at frames 30 and 60.
func _sum(v: GoZenVideo) -> int:
	var y: PackedByteArray = v.get_y_data().get_data()
	var s := 0
	for i in range(0, y.size(), 97):
		s += y[i]
	return s
func _init() -> void:
	if OS.get_environment("GOZEN_TEST_HW") != "":
		GoZenVideo.set_hardware_device_types(OS.get_environment("GOZEN_TEST_HW").split(",", false))
	var ok := true
	var path := OS.get_environment("GOZEN_FILE")
	var r := GoZenVideo.new(); r.hardware_decoding = false; r.open(path)
	var ref_at := {}
	for i in 90:
		r.next_frame(false)
		ref_at[r.get_current_frame()] = _sum(r)
	var ref := _sum(r)
	var v := GoZenVideo.new()
	var debug := OS.get_environment("GOZEN_DEBUG") == "1"
	if debug: v.enable_debug()
	ok = ok and v.open(path) == OK
	var devices := []
	for i in 90:
		if debug: print("TOGGLE_FRAME %d" % i)
		if i == 30: v.hardware_decoding = false
		if i == 45: v.hardware_decoding = false
		if i == 60: v.hardware_decoding = true
		if i == 75: v.reselect_decoder()
		ok = ok and v.next_frame(false)
		devices.append(v.get_hardware_device())
	ok = ok and v.get_current_frame() == r.get_current_frame() and _sum(v) == ref
	ok = ok and devices[29] == OS.get_environment("HW_DEVICE") and devices[30] == "" and devices[59] == ""
	ok = ok and devices[60] == OS.get_environment("HW_DEVICE") and devices[89] == OS.get_environment("HW_DEVICE")
	print("TOGGLE devices@29,30,60,89=%s,%s,%s,%s frame=%d" % [devices[29], devices[30], devices[60], devices[89], v.get_current_frame()])
	GoZenVideo.close_hardware_devices()
	v.reselect_decoder()
	ok = ok and v.next_frame(false) and v.get_hardware_device() == OS.get_environment("HW_DEVICE")
	v.hardware_decoding = false
	var seek_sw: bool = v.seek_frame(40) == OK and v.get_current_frame() == 40 and _sum(v) == ref_at[40] and v.get_hardware_device() == ""
	v.hardware_decoding = true
	var seek_hw: bool = v.seek_frame(50) == OK and v.get_current_frame() == 50 and _sum(v) == ref_at[50] and v.get_hardware_device() == OS.get_environment("HW_DEVICE")
	print("TOGGLE seek_sw@40=%s seek_hw@50=%s" % [seek_sw, seek_hw])
	ok = ok and seek_sw and seek_hw
	print("TOGGLE_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
