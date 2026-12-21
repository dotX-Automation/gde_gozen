extends SceneTree
# Opens GOZEN_FILE with hardware decoding on, then seek_frame(SEEK_TO) (default 300) and 30 next_frame() calls. Meant for
# the fault shim: a hardware failure inside open()'s final seek or inside seek_frame() must fall back to software and land
# on the frame. Each frame is checked against a software decode, and the last device must equal EXPECT_DEVICE.
# EXPECT_AT is the frame the seek must land on (default SEEK_TO, the last frame for a seek past the end), AFTER the count
# of next_frame() calls after it (default 30).
func _sum(v: GoZenVideo) -> int:
	var y: PackedByteArray = v.get_y_data().get_data()
	var s := 0
	for i in range(0, y.size(), 97):
		s += y[i]
	return s
func _init() -> void:
	var path := OS.get_environment("GOZEN_FILE")
	var r := GoZenVideo.new(); r.hardware_decoding = false; r.open(path)
	var ref := [_sum(r)]
	while r.next_frame(false):
		ref.append(_sum(r))
	var v := GoZenVideo.new()
	if OS.get_environment("GOZEN_DEBUG") == "1": v.enable_debug()
	var e := v.open(path)
	var open_ok: bool = e == OK and v.get_current_frame() == 0 and _sum(v) == ref[0]
	var open_dev := v.get_hardware_device()
	var to := int(OS.get_environment("SEEK_TO")) if OS.get_environment("SEEK_TO") != "" else 300
	var land := int(OS.get_environment("EXPECT_AT")) if OS.get_environment("EXPECT_AT") != "" else to
	var after_n := int(OS.get_environment("AFTER")) if OS.get_environment("AFTER") != "" else 30
	var s := v.seek_frame(to)
	var seek_ok: bool = s == OK and v.get_current_frame() == land and _sum(v) == ref[land]
	var seek_dev := v.get_hardware_device()
	var after_ok := true
	for i in after_n:
		after_ok = after_ok and v.next_frame(false) and v.get_current_frame() == land + 1 + i and _sum(v) == ref[land + 1 + i]
	print("SEEKFAULT open=%d/%s/'%s' seek=%d/%s/'%s' current=%d after=%s device='%s'" % [e, open_ok, open_dev, s, seek_ok, seek_dev, v.get_current_frame(), after_ok, v.get_hardware_device()])
	var ok := open_ok and seek_ok and after_ok and v.get_hardware_device() == OS.get_environment("EXPECT_DEVICE")
	print("SEEKFAULT_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
