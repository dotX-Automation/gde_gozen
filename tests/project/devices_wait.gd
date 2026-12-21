extends SceneTree
var opened := []
func _init() -> void:
	var ok := true
	var p1 := Thread.new(); var p2 := Thread.new(); var t := Thread.new()
	p1.start(func(): return GoZenVideo.open_hardware_devices())
	p2.start(func(): return GoZenVideo.open_hardware_devices())
	OS.delay_msec(100)
	ok = ok and GoZenVideo.get_hardware_devices()["cuda"].state == "opening"
	var v := GoZenVideo.new()
	t.start(func(): opened.append(v.open(OS.get_environment("GOZEN_FILE"))))
	OS.delay_msec(200)
	var c0 := Time.get_ticks_msec()
	v.cancel()
	t.wait_to_finish()
	print("WAIT cancel_ms=%d" % (Time.get_ticks_msec() - c0))
	ok = ok and Time.get_ticks_msec() - c0 < 100 and opened[0] != OK
	var r1 = p1.wait_to_finish(); var r2 = p2.wait_to_finish()
	ok = ok and str(r1) == str(r2) and r1["cuda"].state == "open"
	print("WAIT_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
