extends SceneTree
# One RTSP connection (GOZEN_FILE) opened with hardware on: hardware_decoding is switched off then on again, then reselect_decoder() is called, all without reopening.
# Each phase must see frames keep coming (a frame within MAX_GAP_MS wall time) and reach its device within MAX_FRAMES frames, after which it decodes SETTLE more frames.
# HW_DEVICE is the device the host decodes with (empty for software only), the trajectory must be HW_DEVICE, "", HW_DEVICE. GOZEN_DEBUG=1 turns the log on.
const MAX_FRAMES := 150
const SETTLE := 30
const MAX_GAP_MS := 3000

var _v: GoZenVideo
var _max_gap := 0
var _total := 0

func _until(device: String) -> int:
	var n := 0
	var last := Time.get_ticks_msec()
	while true:
		if n >= MAX_FRAMES or not _v.next_frame(false):
			return -1
		_max_gap = maxi(_max_gap, Time.get_ticks_msec() - last)
		last = Time.get_ticks_msec()
		n += 1
		_total += 1
		if _v.get_hardware_device() == device:
			break
	for i in SETTLE:
		if not _v.next_frame(false) or _v.get_hardware_device() != device:
			return -1
		_total += 1
	return n

func _init() -> void:
	var hw := OS.get_environment("HW_DEVICE")
	_v = GoZenVideo.new()
	if OS.get_environment("GOZEN_DEBUG") == "1":
		_v.enable_debug()
	var ok := _v.open(OS.get_environment("GOZEN_FILE")) == OK
	var traj := [_v.get_hardware_device()]
	var a := _until(hw)
	_v.hardware_decoding = false
	var b := _until("")
	traj.append(_v.get_hardware_device())
	_v.hardware_decoding = true
	var c := _until(hw)
	traj.append(_v.get_hardware_device())
	_v.reselect_decoder()
	var d := _until(hw)
	print("RTSP_TOGGLE traj=%s frames_to_device=hw:%d sw:%d hw:%d reselect:%d total=%d max_gap_ms=%d" % [traj, a, b, c, d, _total, _max_gap])
	ok = ok and a >= 0 and b >= 0 and c >= 0 and d >= 0 and _max_gap < MAX_GAP_MS and traj == [hw, "", hw]
	_v.close()
	print("RTSP_TOGGLE_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
