extends SceneTree
# GOZEN_FILE is a comma separated list of RTSP URLs, one reader thread each (hardware on), every reader decodes GOZEN_FRAMES frames (default 150).
# A first open warms the device registry, then get_hardware_devices() must be identical before and after the run and every reader must report HW_DEVICE.
var _results: Array = []
var _lock := Mutex.new()

func _work(url: String, frames: int) -> void:
	var v := GoZenVideo.new()
	var n := 0
	var dev := ""
	if v.open(url) == OK:
		dev = v.get_hardware_device()
		while n < frames and v.next_frame(false):
			n += 1
		v.close()
	_lock.lock()
	_results.append([n, dev])
	_lock.unlock()

func _init() -> void:
	var urls := OS.get_environment("GOZEN_FILE").split(",")
	var frames := int(OS.get_environment("GOZEN_FRAMES")) if OS.get_environment("GOZEN_FRAMES") != "" else 150
	var warm := GoZenVideo.new()
	var ok := warm.open(urls[0]) == OK
	warm.close()
	var before := str(GoZenVideo.get_hardware_devices())
	var t0 := Time.get_ticks_msec()
	var threads: Array[Thread] = []
	for u in urls:
		var t := Thread.new()
		t.start(_work.bind(u, frames))
		threads.append(t)
	for t in threads:
		t.wait_to_finish()
	var after := str(GoZenVideo.get_hardware_devices())
	var hw := OS.get_environment("HW_DEVICE")
	var all_ok := _results.size() == urls.size()
	for r in _results:
		all_ok = all_ok and r[0] == frames and r[1] == hw
	print("RTSP_CAMS readers=%d results=%s devices_unchanged=%s ms=%d" % [urls.size(), _results, before == after, Time.get_ticks_msec() - t0])
	ok = ok and all_ok and before == after
	print("RTSP_CAMS_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
