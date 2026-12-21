extends SceneTree
# One RTSP connection (GOZEN_FILE) opened with hardware on. FAULT=0: decodes 60 frames, reselect_decoder(), then 90 more, the device must stay HW_DEVICE throughout.
# FAULT=1 (the fault shim fails NVDEC from FAULT_AT on): the device must fall to "" within MAX_FRAMES frames, frames keep coming and it stays "" for 90 frames,
# FAULT_OFF=1 means the shim stopped failing (FAULT_COUNT), then reselect_decoder() must bring HW_DEVICE back within MAX_FRAMES frames and keep it for 30.
const MAX_FRAMES := 300
const MAX_GAP_MS := 3000

var _v: GoZenVideo
var _max_gap := 0

func _frames(n: int) -> bool:
	var last := Time.get_ticks_msec()
	for i in n:
		if not _v.next_frame(false):
			return false
		_max_gap = maxi(_max_gap, Time.get_ticks_msec() - last)
		last = Time.get_ticks_msec()
	return true

func _until(device: String) -> int:
	for i in MAX_FRAMES:
		if not _frames(1):
			return -1
		if _v.get_hardware_device() == device:
			return i + 1
	return -1

func _init() -> void:
	var hw := OS.get_environment("HW_DEVICE")
	var fault := OS.get_environment("FAULT") == "1"
	_v = GoZenVideo.new()
	if OS.get_environment("GOZEN_DEBUG") == "1":
		_v.enable_debug()
	var ok := _v.open(OS.get_environment("GOZEN_FILE")) == OK
	var info := ""
	if not fault:
		ok = ok and _frames(60) and _v.get_hardware_device() == hw
		_v.reselect_decoder()
		var same := true
		for i in 90:
			ok = ok and _frames(1)
			same = same and _v.get_hardware_device() == hw
		info = "same_device=%s" % same
		ok = ok and same
	else:
		var fell := _until("")
		var stay := _frames(90) and _v.get_hardware_device() == ""
		_v.reselect_decoder()
		var back := _until(hw)
		var kept := _frames(30) and _v.get_hardware_device() == hw
		info = "fell_after=%d stayed_sw=%s back_after=%d kept=%s" % [fell, stay, back, kept]
		ok = ok and fell >= 0 and stay and back >= 0 and kept
	print("RTSP_STICKY fault=%s %s max_gap_ms=%d" % [fault, info, _max_gap])
	ok = ok and _max_gap < MAX_GAP_MS
	_v.close()
	print("RTSP_STICKY_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
