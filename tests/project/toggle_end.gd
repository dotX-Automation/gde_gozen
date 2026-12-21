extends SceneTree
# Toggles hardware_decoding after frame AT of GOZEN_FILE (default the last frame): next_frame() must continue to the last frame,
# ending on the same picture as a plain decode, then return false.
func _sum(v: GoZenVideo) -> int:
	var y: PackedByteArray = v.get_y_data().get_data()
	var s := 0
	for i in range(0, y.size(), 97):
		s += y[i]
	return s
func _init() -> void:
	var path := OS.get_environment("GOZEN_FILE")
	var a := GoZenVideo.new()
	var opened := a.open(path) == OK
	while a.next_frame(false): pass
	var last := a.get_current_frame()
	var last_sum := _sum(a)
	var at := int(OS.get_environment("AT")) if OS.get_environment("AT") != "" else last
	var v := GoZenVideo.new()
	opened = opened and v.open(path) == OK
	while v.get_current_frame() < at and v.next_frame(true): pass
	v.hardware_decoding = false
	var n := 0
	while v.next_frame(false):
		n += 1
	var ok := opened and v.get_current_frame() == last and n == last - at and (n == 0 or _sum(v) == last_sum)
	print("TOGGLE_END at=%d last=%d current=%d frames_after=%d" % [at, last, v.get_current_frame(), n])
	print("TOGGLE_END_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
