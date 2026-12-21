extends SceneTree
# Opens GOZEN_FILE with hardware decoding on a thread and calls cancel() once the fault shim in stall mode created the
# file FAULT_MARK (waits up to 20 s). The stall must have been reached, and open() must fail and leave the video closed.
var v := GoZenVideo.new()
var result := -1
func _open() -> void:
	result = v.open(OS.get_environment("GOZEN_FILE"))
func _init() -> void:
	if OS.get_environment("GOZEN_DEBUG") == "1": v.enable_debug()
	var mark := OS.get_environment("FAULT_MARK")
	DirAccess.remove_absolute(mark)
	var t := Thread.new()
	t.start(_open)
	var waited := 0
	while not FileAccess.file_exists(mark) and waited < 20000:
		OS.delay_msec(5)
		waited += 5
	var reached := FileAccess.file_exists(mark)
	v.cancel()
	t.wait_to_finish()
	print("OPENCANCEL stall_reached=%s after_ms=%d open=%d current=%d is_open=%s" % [reached, waited, result, v.get_current_frame(), v.is_open()])
	var ok := reached and result != OK and not v.is_open()
	print("OPENCANCEL_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
