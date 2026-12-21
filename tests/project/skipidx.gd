extends SceneTree
# Decodes GOZEN_FILE in software, a copy of REF_FILE with packets the decoder fails: every frame shown must equal the
# REF_FILE frame of its get_current_frame(), the last index must be REF_FILE's last, and EXPECT_DECODED frames must decode.
# GOZEN_HW=1 decodes GOZEN_FILE with hardware decoding on: its device trajectory must then equal EXPECT_DEVICES.
func _sum(v: GoZenVideo) -> int:
	var y: PackedByteArray = v.get_y_data().get_data()
	var s := 0
	for i in range(0, y.size(), 97):
		s += y[i]
	return s
func _init() -> void:
	var r := GoZenVideo.new(); r.hardware_decoding = false; r.open(OS.get_environment("REF_FILE"))
	var ref := [_sum(r)]
	while r.next_frame(false):
		ref.append(_sum(r))
	var v := GoZenVideo.new(); v.hardware_decoding = OS.get_environment("GOZEN_HW") == "1"
	var ok := v.open(OS.get_environment("GOZEN_FILE")) == OK
	var segments := ["%s@0" % v.get_hardware_device()]
	var misses := []
	var decoded := 0
	while true:
		decoded += 1
		var n := v.get_current_frame()
		if n >= ref.size() or _sum(v) != ref[n]: misses.append(n)
		if v.get_hardware_device() != segments[-1].get_slice("@", 0): segments.append("%s@%d" % [v.get_hardware_device(), n])
		if not v.next_frame(false): break
	print("SKIPIDX decoded=%d last_index=%d ref_last=%d devices=%s misses=%d first_misses=%s" % [decoded, v.get_current_frame(), ref.size() - 1, " ".join(segments), misses.size(), misses.slice(0, 8)])
	ok = ok and misses.is_empty() and v.get_current_frame() == ref.size() - 1 and decoded == int(OS.get_environment("EXPECT_DECODED"))
	if OS.get_environment("GOZEN_HW") == "1": ok = ok and " ".join(segments) == OS.get_environment("EXPECT_DEVICES")
	print("SKIPIDX_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
