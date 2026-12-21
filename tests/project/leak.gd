extends SceneTree

func _rss_kb() -> int:
	var out: Array = []
	OS.execute("cat", ["/proc/%d/status" % OS.get_process_id()], out)
	for l in str(out[0]).split("\n"):
		if l.begins_with("VmRSS:"):
			return int(l.split(":")[1].strip_edges().split(" ")[0])
	return -1

func _init() -> void:
	var path := OS.get_environment("GOZEN_FILE")
	var hw := OS.get_environment("GOZEN_HW") != "0"
	var line := ""
	for i in 40:
		var v := GoZenVideo.new()
		v.hardware_decoding = hw
		v.open(path)
		while v.next_frame(false):
			pass
		v.close()
		if i in [0, 9, 19, 29, 39]:
			line += " open%d=%dMB" % [i + 1, _rss_kb() / 1024]
	print("LEAK hw=%s%s" % [hw, line])
	quit(0)
