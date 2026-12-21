extends SceneTree

func _init() -> void:
	var ok := true
	var expected := {"GoZenVideo": 45, "AudioStreamFFmpeg": 11, "GoZenAudio": 2, "GoZenMetadata": 33}
	for c in expected:
		var n := ClassDB.class_get_method_list(c, true).size()
		print("CHECK %s methods=%d expected=%d" % [c, n, expected[c]])
		ok = ok and n == expected[c]
	var v := GoZenVideo.new()
	print("CHECK hardware_decoding default=%s" % v.hardware_decoding)
	ok = ok and v.hardware_decoding
	var mp = load("res://addons/gde_gozen/media_playback.gd").new()
	var props := (mp.get_property_list() as Array).map(func(p): return p.name)
	print("CHECK media_playback video_hardware_decoding=%s set_audio_stream=%s resync_audio=%s" % [props.has("video_hardware_decoding"), mp.has_method("set_audio_stream"), mp.has_method("resync_audio")])
	ok = ok and props.has("video_hardware_decoding") and mp.has_method("set_audio_stream") and mp.has_method("resync_audio")
	print("CHECK media_playback reselect_video_decoder=%s get_video_hardware_device=%s" % [mp.has_method("reselect_video_decoder"), mp.has_method("get_video_hardware_device")])
	ok = ok and mp.has_method("reselect_video_decoder") and mp.has_method("get_video_hardware_device")
	print("CHECK media_playback metadata=%s video_streams=%s get_chapter=%s" % [props.has("metadata"), props.has("video_streams"), mp.has_method("get_chapter")])
	ok = ok and props.has("metadata") and not props.has("video_streams") and not mp.has_method("get_chapter")
	mp.free()
	print("CHECK_RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
