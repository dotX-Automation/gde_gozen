extends SceneTree
# Env: GOZEN_TEST_HW="dxva2" (device types to list, comma separated, default list when empty), DEV_EXPECT="cuda=open,vaapi=failed,vulkan=open" (types not listed are not checked), DEV_NAME_HAS="cuda=NVIDIA,vulkan=NVIDIA".
func _init() -> void:
	if OS.get_environment("GOZEN_TEST_HW") != "":
		GoZenVideo.set_hardware_device_types(OS.get_environment("GOZEN_TEST_HW").split(",", false))
	var ok := true
	var before := GoZenVideo.get_hardware_devices()
	for t in before:
		ok = ok and before[t].state == "untried"
	var a := GoZenVideo.open_hardware_devices()
	for pair in OS.get_environment("DEV_EXPECT").split(",", false):
		var kv := pair.split("=")
		ok = ok and a.has(kv[0]) and a[kv[0]].state == kv[1]
	for pair in OS.get_environment("DEV_NAME_HAS").split(",", false):
		var kv := pair.split("=")
		ok = ok and a[kv[0]].name.contains(kv[1])
	for t in a:
		print("DEV %s %s '%s'" % [t, a[t].state, a[t].name])
		ok = ok and (a[t].state != "open" or a[t].name != "" or t == "mediacodec")
	ok = ok and str(GoZenVideo.get_hardware_devices()) == str(a)
	GoZenVideo.close_hardware_devices()
	for t in GoZenVideo.get_hardware_devices():
		ok = ok and GoZenVideo.get_hardware_devices()[t].state == "untried"
	ok = ok and str(GoZenVideo.open_hardware_devices()) == str(a)
	print("DEVICES_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
