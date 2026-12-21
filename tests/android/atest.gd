extends Node
# Runs the hardware decoding checks on Android and prints ATEST lines to logcat, then quits.

const FILES := ["perf_h264.mp4", "perf_hevc.mp4", "hevc.mp4", "hevc10.mp4", "h264_high10.mp4", "av1.mkv", "vp9.webm", "h264.mp4", "switch.ts", "flip.ts", "flip10.ts"]
const FRAMES := 800


func _ready() -> void:
	var before := GoZenVideo.get_hardware_devices()
	print("ATEST before %s" % str(before))
	var t0 := Time.get_ticks_msec()
	var d := GoZenVideo.open_hardware_devices()
	print("ATEST open_ms=%d" % (Time.get_ticks_msec() - t0))
	for t in d:
		print("ATEST DEV %s %s '%s'" % [t, d[t].state, d[t].name])
	for f in FILES:
		for hw in [false, true]:
			_run(f, hw)
	print("ATEST_DONE")
	get_tree().quit()


func _run(file: String, hw: bool) -> void:
	var v := GoZenVideo.new()
	v.hardware_decoding = hw
	if OS.is_debug_build():
		v.enable_debug()
	var t0 := Time.get_ticks_usec()
	if v.open(file if "://" in file else "res://media/" + file) != OK:
		print("ATEST RESULT %s hw=%s fail open" % [file, hw])
		return
	var t1 := Time.get_ticks_usec()
	var n := 0
	var sum := 0
	var last_dev := v.get_hardware_device()
	var segments := ["%s@0" % last_dev]
	while n < FRAMES and v.next_frame(false):
		n += 1
		if v.get_hardware_device() != last_dev:
			last_dev = v.get_hardware_device()
			segments.append("%s@%d" % [last_dev, v.get_current_frame()])
		if n == 30:
			var y: PackedByteArray = v.get_y_data().get_data()
			for i in range(0, y.size(), 97):
				sum += y[i]
	var t2 := Time.get_ticks_usec()
	var dev: String = v.call("get_hardware_device") if v.has_method("get_hardware_device") else "?"
	print("ATEST RESULT %s hw=%s fmt=%s open_ms=%.1f frames=%d fps=%.1f ysum30=%d device='%s' devices=%s" % [file, hw, v.get_pixel_format(), (t1 - t0) / 1000.0, n, n / max((t2 - t1) / 1e6, 1e-6), sum, dev, " ".join(segments)])
	v.disable_debug()
	v.close()
