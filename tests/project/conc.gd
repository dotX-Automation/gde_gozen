extends SceneTree

var results: Array = []
var lock := Mutex.new()

func _work(path: String) -> void:
	var v := GoZenVideo.new()
	if v.open(path) != OK:
		lock.lock(); results.append("fail"); lock.unlock()
		return
	var n := 0
	var sum := 0
	while v.next_frame(false):
		n += 1
		if n == 30:
			var y: PackedByteArray = v.get_y_data().get_data()
			for i in range(0, y.size(), 97):
				sum += y[i]
	lock.lock(); results.append("%s frames=%d ysum30=%d" % [v.get_pixel_format(), n, sum]); lock.unlock()
	v.close()

func _init() -> void:
	var files := OS.get_environment("GOZEN_FILES").split(",")
	var threads: Array[Thread] = []
	var t0 := Time.get_ticks_usec()
	for f in files:
		var t := Thread.new()
		t.start(_work.bind(f))
		threads.append(t)
	for t in threads:
		t.wait_to_finish()
	print("CONC %d threads in %.0f ms" % [threads.size(), (Time.get_ticks_usec() - t0) / 1000.0])
	for r in results:
		print("CONC ", r)
	quit(0)
