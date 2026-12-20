#include "gozen_video.hpp"


Error GoZenVideo::open(const String& video_path) {
	if (loaded)
		return _log_err("Already open");

	path = video_path;
	src_resolution = Vector2i(0, 0);

	if (path.begins_with("res://") || path.begins_with("user://")) {
		file_buffer = FileAccess::get_file_as_bytes(path);
		if (file_buffer.is_empty()) {
			close();
			return _log_err("Couldn't load file from path '" + path + "'");
		}
	}

	arm_deadline(interrupt, network_timeout_us);
	if (!open_format_context(path, file_buffer, headers, StreamMediaType::VIDEO, av_format_ctx, avio_ctx,
							 buffer_data, &interrupt)) {
		close();
		return _log_err("Couldn't open video");
	}

	av_stream = nullptr;

	for (unsigned int i = 0; i < av_format_ctx->nb_streams; i++) {
		AVCodecParameters* av_codec_params = av_format_ctx->streams[i]->codecpar;

		if (!av_stream && av_codec_params->codec_type == AVMEDIA_TYPE_VIDEO &&
			!(av_format_ctx->streams[i]->disposition & AV_DISPOSITION_ATTACHED_PIC) &&
			avcodec_find_decoder(av_codec_params->codec_id)) {
			av_stream = av_format_ctx->streams[i];
			src_resolution.x = av_codec_params->width;
			src_resolution.y = av_codec_params->height;
			color_profile = av_codec_params->color_primaries;

			AVDictionaryEntry* rotate_tag = av_dict_get(av_stream->metadata, "rotate", nullptr, 0);
			rotation = rotate_tag ? atoi(rotate_tag->value) : 0;

			if (rotation == 0) {
				for (int j = 0; j < av_stream->codecpar->nb_coded_side_data; ++j) {
					const AVPacketSideData* side_data = &av_stream->codecpar->coded_side_data[j];
					if (side_data->type == AV_PKT_DATA_DISPLAYMATRIX &&
						side_data->size == sizeof(int32_t) * 9) {
						double rot_d = av_display_rotation_get(reinterpret_cast<const int32_t*>(side_data->data));
						if (!std::isnan(rot_d))
							rotation = (int8_t)std::round(rot_d);
					}
				}
			}
			continue;
		}

		av_format_ctx->streams[i]->discard = AVDISCARD_ALL;
	}

	if (!av_stream) {
		close();
		return _log_err("Couldn't find a decodable video stream");
	}

	stream_time_base_video = av_q2d(av_stream->time_base) * 1000.0 * 10000.0;

	if (av_stream->start_time != AV_NOPTS_VALUE)
		stream_start = (int64_t)(av_stream->start_time * stream_time_base_video);
	else
		stream_start = 0;
	start_time_video = stream_start;

	software_codec = nullptr;

	if (av_stream->codecpar->codec_id == AV_CODEC_ID_VP9 || av_stream->codecpar->codec_id == AV_CODEC_ID_VP8) {
		AVDictionaryEntry* alpha_entry = av_dict_get(av_stream->metadata, "alpha_mode", nullptr, 0);
		if (alpha_entry && String(alpha_entry->value).strip_edges() == "1") {
			const char* libvpx_name = (av_stream->codecpar->codec_id == AV_CODEC_ID_VP9) ? "libvpx-vp9" : "libvpx";
			software_codec = avcodec_find_decoder_by_name(libvpx_name);
			if (!software_codec)
				_log_err(String("Detected alpha_mode but '") + libvpx_name + "' decoder is missing!");
		}
	}
	hardware_allowed = software_codec == nullptr;
	if (!software_codec)
		software_codec = avcodec_find_decoder(av_stream->codecpar->codec_id);
	if (!software_codec) {
		close();
		return _log_err("Couldn't find decoder");
	}

	bool duration_from_bitrate = av_format_ctx->duration_estimation_method == AVFMT_DURATION_FROM_BITRATE;
	live = av_stream->nb_frames <= 0 && (av_format_ctx->duration <= 0 || duration_from_bitrate);

	sar = av_q2d(av_stream->codecpar->sample_aspect_ratio);
	resolution = src_resolution;

	if (sar > 1.0)
		src_resolution.x *= sar;
	else if (sar != 0.0 && sar != 1.0)
		src_resolution.x /= sar;

	av_packet = make_unique_avpacket();
	av_frame = make_unique_avframe();
	av_sws_frame = make_unique_avframe();
	av_sw_frame = make_unique_avframe();

	if (!av_packet || !av_frame || !av_sws_frame || !av_sw_frame) {
		close();
		return _log_err("Couldn't alloc packet/frames");
	}

	seekable = av_format_ctx->pb && (av_format_ctx->pb->seekable & AVIO_SEEKABLE_NORMAL);
	reselect.store(false);
	hardware_failed.store(false);
	int response = 0;
	AVFrame* first_frame = _select_decoder(response, 0);

	if (!first_frame && interrupt.aborted.load()) {
		_log("Open cancelled");
		close();
		return FAILED;
	}
	if (!first_frame) {
		FFmpeg::print_av_error("Failed to decode the first frame: ", response);
		close();
		return _log_err("Couldn't decode video");
	}
	int64_t first_pts = _frame_pts();
	if (first_pts != AV_NOPTS_VALUE)
		start_time_video = (int64_t)(first_pts * stream_time_base_video);
	frame_size = Vector2i(first_frame->width, first_frame->height);

	if (av_frame->flags & AV_FRAME_FLAG_INTERLACED)
		interlaced = av_frame->flags & AV_FRAME_FLAG_TOP_FIELD_FIRST ? 1 : 2;

	full_color_range = av_frame->color_range == AVCOL_RANGE_JPEG;

	if (av_stream->avg_frame_rate.num > 0 && av_stream->avg_frame_rate.den > 0) {
		double avg_rate = av_q2d(av_stream->avg_frame_rate);
		if (avg_rate > 0.1)
			framerate = avg_rate;
	}
	if (framerate <= 0.1 && av_stream->r_frame_rate.num > 0 && av_stream->r_frame_rate.den > 0) {
		double r_rate = av_q2d(av_stream->r_frame_rate);
		if (r_rate > 0.1)
			framerate = r_rate;
	}
	if (framerate <= 0.1) {
		AVRational guessed_rate_q = av_guess_frame_rate(av_format_ctx.get(), av_stream, av_frame.get());
		double guessed_rate = av_q2d(guessed_rate_q);
		if (guessed_rate > 0.1)
			framerate = guessed_rate;
	}
	if (std::abs(framerate - 1000.0) < 0.001) {
		if (av_stream->r_frame_rate.num > 0 && av_stream->r_frame_rate.den > 0) {
			double r_rate = av_q2d(av_stream->r_frame_rate);
			if (r_rate > 0.1 && r_rate < 990.0)
				framerate = r_rate;
		}
	}
	if (framerate <= 0) {
		_log("Framerate could not be determined, defaulting to 24 FPS");
		framerate = 24.0;
	}

	average_frame_duration = 10000000.0 / framerate;

	const AVPixFmtDescriptor* desc = av_pix_fmt_desc_get((AVPixelFormat)first_frame->format);
	alpha_layer = desc && (desc->flags & AV_PIX_FMT_FLAG_ALPHA);
	if (first_frame->format == AV_PIX_FMT_PAL8)
		alpha_layer = true;

	if (!_set_conversion(first_frame->format)) {
		close();
		return _log_err("Failed to create sws context");
	}
	_log(String("Selected pixel format is: ") + pixel_format +
		 (av_frame->hw_frames_ctx ? ", downloaded from hardware frames" : ""));

	int uv_width = (resolution.x + 1) / 2;
	int uv_height = (resolution.y + 1) / 2;
	y_data = Image::create_empty(resolution.x, resolution.y, false, Image::FORMAT_R8);
	u_data = Image::create_empty(uv_width, uv_height, false, Image::FORMAT_R8);
	v_data = Image::create_empty(uv_width, uv_height, false, Image::FORMAT_R8);
	if (alpha_layer)
		a_data = Image::create_empty(resolution.x, resolution.y, false, Image::FORMAT_R8);

	if (using_sws) {
		if (sws_scale_frame(sws_ctx.get(), av_sws_frame.get(), first_frame) < 0) {
			close();
			return _log_err("Failed to scale first frame");
		}
		padding = av_sws_frame->linesize[0] - resolution.x;
		av_frame_unref(av_sws_frame.get());
	} else {
		padding = first_frame->linesize[0] - resolution.x;
	}

	duration = av_format_ctx->duration;
	if (av_stream->duration == AV_NOPTS_VALUE || duration_from_bitrate) {
		if (duration == AV_NOPTS_VALUE || duration_from_bitrate) {
			_log("Invalid video duration, assuming continuous stream (Common for GIF/WebP)");
			duration = 0;
		}
		av_stream->duration = av_rescale_q_rnd(duration, AVRational{1, AV_TIME_BASE}, av_stream->time_base,
											   AV_ROUND_UP);
	}

	int64_t frames_duration = duration > 0 ? duration - (start_time_video - stream_start) / 10 : 0;
	if (av_stream->nb_frames > 0)
		frame_count = av_stream->nb_frames;
	else
		frame_count = static_cast<int64_t>(
			std::round((static_cast<double>(frames_duration) / static_cast<double>(AV_TIME_BASE)) * framerate));

	if (live)
		_copy_frame_data(first_frame);
	if (av_packet)
		av_packet_unref(av_packet.get());
	if (av_frame)
		av_frame_unref(av_frame.get());
	av_frame_unref(av_sw_frame.get());

	loaded = true;
	if (live)
		current_frame = 0;
	else if (seek_frame(0) != OK) {
		close();
		return FAILED;
	}

	return OK;
}

void GoZenVideo::close() {
	_log("Closing video");

	loaded = false;
	current_frame = -1;

	av_packet.reset();
	av_frame.reset();
	av_sws_frame.reset();
	av_sw_frame.reset();
	sws_ctx.reset();

	if (av_codec_ctx) {
		avcodec_flush_buffers(av_codec_ctx.get());
	}

	av_codec_ctx.reset();
	av_format_ctx.reset();
	av_stream = nullptr;

	avio_ctx.reset();
	buffer_data.reset();
	file_buffer.clear();

	using_sws = false;
	alpha_layer = false;
	frame_device.store(nullptr, std::memory_order_relaxed);
}

Error GoZenVideo::seek_frame(int frame_nr) {
	if (!loaded)
		return _log_err("Video is not open");
	if (reselect.exchange(false) && !_reselect_decoder(frame_nr))
		return FAILED;

	int response = _seek_decode(frame_nr);
	for (int eof_attempts = 0;; eof_attempts++) {
		if (_hardware_failure(response)) {
			if (!_reselect_decoder(frame_nr))
				return FAILED;
			response = _seek_decode(frame_nr);
		}
		if (response != AVERROR_EOF || eof_attempts == 10)
			break;
		_log_err("End of file reached! Going back 1 frame!");
		if (frame_nr > 0)
			frame_nr--;
		response = _seek_decode(frame_nr);
	}
	if (response < 0 && interrupt.aborted.load())
		_log("Seek cancelled");
	else if (response < 0)
		FFmpeg::print_av_error("Couldn't seek video: ", response);
	return response < 0 ? FAILED : OK;
}

int GoZenVideo::_seek_decode(int frame_nr) {
	frame_timestamp = (int64_t)(frame_nr * average_frame_duration);
	double half_frame = average_frame_duration / 2.0;
	int64_t back = 0;
	int64_t skipped = 0;
	int64_t missing = 0;
	bool first = true;

	int response = _seek_frame(back);
	for (int attempts = 0; response >= 0;) {
		response = _get_frame();
		skipped += read_state.skipped;
		if (response == AVERROR(EAGAIN) || response == AVERROR(EWOULDBLOCK)) {
			if (attempts++ < 10)
				response = 0;
			continue;
		}
		double offset = 0.0;
		if (response == 0) {
			int64_t pts = _frame_pts();
			if (pts == AV_NOPTS_VALUE)
				continue;
			offset = pts * stream_time_base_video - start_time_video - frame_timestamp;
		}
		bool overshoot = response == AVERROR_EOF || (response == 0 && offset > half_frame);
		if (first && overshoot && start_time_video + frame_timestamp - back >= stream_start - 10'000'000) {
			back = back ? back * 2 : 10'000'000;
			skipped = 0;
			if ((response = _seek_frame(back)) < 0) {
				first = false;
				response = _seek_frame(0);
			}
			continue;
		}
		if (response < 0)
			break;
		first = false;
		if (offset >= -half_frame) {
			missing = std::clamp<int64_t>(std::llround(offset / average_frame_duration), 0, skipped);
			AVFrame* src = _software_frame();
			response = src && _copy_frame_data(src) ? 0 : AVERROR_EXTERNAL;
			break;
		}
	}
	if (response == 0) {
		current_frame = frame_nr + missing;
		dropped_frames = skipped - missing;
	}

	av_frame_unref(av_frame.get());
	av_packet_unref(av_packet.get());
	return response;
}

bool GoZenVideo::next_frame(bool skip) {
	if (!loaded)
		return false;

	int response = reselect.exchange(false) ? _reselect_next(skip) : _decode_next(skip);
	if (_hardware_failure(response))
		response = _reselect_next(skip);
	if (loaded) {
		av_frame_unref(av_frame.get());
		av_packet_unref(av_packet.get());
	}
	return response == 0;
}

int GoZenVideo::_decode_next(bool skip) {
	arm_deadline(interrupt, network_timeout_us);
	int response = _get_frame();
	if (response < 0)
		return response;
	if (!skip) {
		AVFrame* src = _software_frame();
		if (!src || !_copy_frame_data(src))
			return AVERROR_EXTERNAL;
	}
	current_frame++;
	if (!_has_timeline())
		return 0;
	dropped_frames += read_state.skipped;
	int64_t pts = _frame_pts();
	if (dropped_frames > 0 && pts != AV_NOPTS_VALUE) {
		double index = (pts * stream_time_base_video - start_time_video) / average_frame_duration;
		int64_t ahead = std::clamp<int64_t>(std::llround(index) - current_frame, 0, dropped_frames);
		current_frame += ahead;
		dropped_frames -= ahead;
	}
	return 0;
}

bool GoZenVideo::_hardware_failure(int response) {
	if (response >= 0 || !loaded || !decoder_failed || !_hardware_decoder())
		return false;
	_log("Hardware decoder failed, reselecting without hardware decoders");
	hardware_failed.store(true);
	return true;
}

int GoZenVideo::_reselect_next(bool skip) {
	AVFrame* frame = _reselect_decoder(current_frame + 1);
	if (!frame)
		return AVERROR_DECODER_NOT_FOUND;
	if (_has_timeline())
		return _seek_decode(current_frame + 1);
	if (!skip && !_copy_frame_data(frame))
		return AVERROR_EXTERNAL;
	current_frame++;
	return 0;
}

bool GoZenVideo::_open_codec(const FFmpeg::Decoder& decoder, bool threaded) {
	av_codec_ctx = make_unique_ffmpeg<AVCodecContext, AVCodecCtxDeleter>(avcodec_alloc_context3(decoder.codec));
	if (!av_codec_ctx || avcodec_parameters_to_context(av_codec_ctx.get(), av_stream->codecpar) < 0)
		return false;

	if (decoder.hw_config &&
		!(av_codec_ctx->hw_device_ctx = HwDevices::acquire(decoder.hw_config->device_type, &interrupt)))
		return false;
	if (threaded)
		FFmpeg::enable_multithreading(av_codec_ctx.get(), decoder.codec, live || decoder.hw_config);

	if (avcodec_open2(av_codec_ctx.get(), decoder.codec, nullptr) < 0)
		return false;

	String device = decoder.hw_config ? av_hwdevice_get_type_name(decoder.hw_config->device_type) : "none";
	_log(vformat("Decoder %s, device %s: live=%s thread_type=%d thread_count=%d delay=%d", decoder.codec->name,
				 device, live, av_codec_ctx->thread_type, av_codec_ctx->thread_count, av_codec_ctx->delay));
	return true;
}

int GoZenVideo::_get_frame() {
	int response = FFmpeg::get_frame(av_format_ctx.get(), av_codec_ctx.get(), av_stream->index, av_frame.get(),
									 av_packet.get(), &read_state);
	decoder_failed = response < 0 && !read_state.read_failed && response != AVERROR_EOF &&
					 response != AVERROR_EXIT && response != AVERROR(EAGAIN);
	return response;
}

int GoZenVideo::_decode_first_frame() {
	arm_deadline(interrupt, network_timeout_us);

	int response = 0;
	for (int attempts = 0; attempts < 11; attempts++) {
		response = _get_frame();
		if (response != AVERROR(EAGAIN) && response != AVERROR(EWOULDBLOCK))
			break;
	}

	return response;
}

AVFrame* GoZenVideo::_select_decoder(int& response, int frame_nr) {
	std::vector<FFmpeg::Decoder> decoders;
	if (hardware_decoding.load() && hardware_allowed && !hardware_failed.load())
		decoders = FFmpeg::get_hardware_decoders(software_codec->id, &interrupt);
	decoders.push_back({software_codec, nullptr});

	AVFrame* first_frame = nullptr;
	response = AVERROR_DECODER_NOT_FOUND;
	frame_timestamp = (int64_t)(frame_nr * average_frame_duration);
	decoded_format = AV_PIX_FMT_NONE;
	bool read = false;
	bool rewind = _has_timeline();
	for (size_t i = 0; i < decoders.size() && !first_frame && !interrupt.aborted.load(); i++) {
		FFmpeg::quiet = i + 1 < decoders.size();
		if (!_open_codec(decoders[i], !decoders[i].hw_config || !rewind)) {
			av_codec_ctx.reset();
			continue;
		}
		read_state.key_wait = _has_timeline() || loaded;
		read_state.skip_failed = true;
		if (rewind && loaded)
			_seek_frame(0);
		else if (rewind && read && _seek_frame(10'000'000) < 0)
			_seek_frame(0);
		response = _decode_first_frame();
		read = true;
		if (response == AVERROR_EOF && frame_timestamp > 0 && rewind && _seek_frame(frame_timestamp) >= 0)
			response = _decode_first_frame();
		if (response == 0 && rewind && decoders[i].hw_config && av_frame->format != decoders[i].hw_config->pix_fmt)
			response = AVERROR(ENOTSUP);
		if (response == 0 && !(first_frame = _software_frame()))
			response = AVERROR_EXTERNAL;
		if (!first_frame)
			_log(String("Decoder ") + decoders[i].codec->name + " failed on the first frame");
		if (response == AVERROR_EXIT && i + 2 < decoders.size())
			i = decoders.size() - 2;
	}
	FFmpeg::quiet = false;
	if (first_frame)
		read_state.skip_failed = !_hardware_decoder();
	return first_frame;
}

AVFrame* GoZenVideo::_reselect_decoder(int frame_nr) {
	av_frame_unref(av_sw_frame.get());
	int response = 0;
	if (AVFrame* frame = _select_decoder(response, frame_nr))
		return frame;

	if (interrupt.aborted.load()) {
		_log("Decoder reselection cancelled");
	} else {
		FFmpeg::print_av_error("Failed to decode the first frame: ", response);
		_log_err("Couldn't reselect a decoder");
	}
	close();
	return nullptr;
}

AVFrame* GoZenVideo::_software_frame() {
	if (!av_frame->hw_frames_ctx) {
		const AVCodec* codec = av_codec_ctx->codec;
		frame_device.store(codec->capabilities & AV_CODEC_CAP_HARDWARE ? codec->wrapper_name : nullptr,
						   std::memory_order_relaxed);
		return av_frame.get();
	}

	AVHWFramesContext* frames = (AVHWFramesContext*)av_frame->hw_frames_ctx->data;
	bool map = frames->device_ctx->type == AV_HWDEVICE_TYPE_VAAPI;
	Vector2i coded = Vector2i(frames->width, frames->height);
	if (map || av_sw_frame->format != frames->sw_format || av_sw_frame->width != av_frame->width ||
		av_sw_frame->height != av_frame->height || sw_frame_coded != coded)
		av_frame_unref(av_sw_frame.get());
	sw_frame_coded = coded;

	int response = map ? av_hwframe_map(av_sw_frame.get(), av_frame.get(), AV_HWFRAME_MAP_READ)
					   : av_hwframe_transfer_data(av_sw_frame.get(), av_frame.get(), 0);
	if (response < 0) {
		decoder_failed = true;
		return nullptr;
	}
	frame_device.store(av_hwdevice_get_type_name(frames->device_ctx->type), std::memory_order_relaxed);
	return av_sw_frame.get();
}

bool GoZenVideo::_copy_frame_data(AVFrame* src) {
	if (src->width != frame_size.x || src->height != frame_size.y) {
		_log_err("Frame size changed since open");
		return false;
	}
	bool changed = decoded_format != AV_PIX_FMT_NONE &&
				   (src->format != decoded_format || av_codec_ctx->profile != decoded_profile);
	decoded_format = src->format;
	decoded_profile = av_codec_ctx->profile;
	if (changed && !frame_device.load(std::memory_order_relaxed) && !av_codec_ctx->hw_device_ctx &&
		hardware_decoding.load() && _hardware_possible()) {
		_log("Stream format changed, retrying the hardware decoders");
		hardware_failed.store(false);
		reselect.store(true);
	}
	if (src->format != frame_format && !_set_conversion(src->format)) {
		_log_err("Failed to create sws context");
		return false;
	}
	if (src->data[0] == nullptr) {
		_log("Frame is empty");
		return true;
	}

	int uv_width = (resolution.x + 1) / 2;
	int uv_height = (resolution.y + 1) / 2;

	if (using_sws) {
		if (sws_scale_frame(sws_ctx.get(), av_sws_frame.get(), src) < 0) {
			_log_err("Failed to scale frame");
			return false;
		}
		src = av_sws_frame.get();
	}

	uint8_t* y = y_data->ptrw();
	for (int i = 0; i < resolution.y; i++)
		memcpy(y + i * resolution.x, src->data[0] + i * src->linesize[0], resolution.x);

	uint8_t* u = u_data->ptrw();
	uint8_t* v = v_data->ptrw();
	for (int i = 0; i < uv_height; i++) {
		memcpy(u + i * uv_width, src->data[1] + i * src->linesize[1], uv_width);
		memcpy(v + i * uv_width, src->data[2] + i * src->linesize[2], uv_width);
	}

	if (alpha_layer) {
		uint8_t* a = a_data->ptrw();
		for (int i = 0; i < resolution.y; i++)
			memcpy(a + i * resolution.x, src->data[3] + i * src->linesize[3], resolution.x);
	}

	padding = src->linesize[0] - resolution.x;

	if (using_sws)
		av_frame_unref(av_sws_frame.get());
	return true;
}

bool GoZenVideo::_hardware_possible() {
	if (!hardware_allowed)
		return false;
	for (const FFmpeg::Decoder& decoder : FFmpeg::get_hardware_decoders(software_codec->id, &interrupt))
		if (!decoder.hw_config || !HwDevices::is_failed(decoder.hw_config->device_type))
			return true;
	return false;
}

bool GoZenVideo::_set_conversion(int format) {
	bool native = alpha_layer ? format == AV_PIX_FMT_YUVA420P
							  : (format == AV_PIX_FMT_YUV420P || format == AV_PIX_FMT_YUVJ420P);
	UniqueSwsCtx ctx;
	if (!native) {
		ctx = make_unique_ffmpeg<SwsContext, SwsCtxDeleter>(
			sws_getContext(resolution.x, resolution.y, (AVPixelFormat)format, resolution.x, resolution.y,
						   alpha_layer ? AV_PIX_FMT_YUVA420P : AV_PIX_FMT_YUV420P, sws_flag, nullptr, nullptr,
						   nullptr));
		if (!ctx)
			return false;
	}
	sws_ctx = std::move(ctx);
	using_sws = !native;
	frame_format = format;
	pixel_format = av_get_pix_fmt_name((AVPixelFormat)format);
	return true;
}

int GoZenVideo::_seek_frame(int64_t back) {
	arm_deadline(interrupt, network_timeout_us);
	avcodec_flush_buffers(av_codec_ctx.get());
	read_state.key_wait = _has_timeline();
	return av_seek_frame(av_format_ctx.get(), -1, (start_time_video + frame_timestamp - back) / 10,
						 AVSEEK_FLAG_BACKWARD);
}

void GoZenVideo::_bind_methods() {
	ClassDB::bind_method(D_METHOD("open", "video_path"), &GoZenVideo::open);
	ClassDB::bind_method(D_METHOD("close"), &GoZenVideo::close);

	ClassDB::bind_method(D_METHOD("seek_frame", "frame_nr"), &GoZenVideo::seek_frame);
	ClassDB::bind_method(D_METHOD("next_frame", "skip"), &GoZenVideo::next_frame);

	ClassDB::bind_method(D_METHOD("cancel"), &GoZenVideo::cancel);

	ClassDB::bind_method(D_METHOD("enable_debug"), &GoZenVideo::enable_debug);
	ClassDB::bind_method(D_METHOD("disable_debug"), &GoZenVideo::disable_debug);

	ClassDB::bind_method(D_METHOD("is_open"), &GoZenVideo::is_open);
	ClassDB::bind_method(D_METHOD("get_media_path"), &GoZenVideo::get_media_path);

	ClassDB::bind_method(D_METHOD("get_y_data"), &GoZenVideo::get_y_data);
	ClassDB::bind_method(D_METHOD("get_u_data"), &GoZenVideo::get_u_data);
	ClassDB::bind_method(D_METHOD("get_v_data"), &GoZenVideo::get_v_data);
	ClassDB::bind_method(D_METHOD("get_a_data"), &GoZenVideo::get_a_data);

	ClassDB::bind_method(D_METHOD("get_resolution"), &GoZenVideo::get_resolution);
	ClassDB::bind_method(D_METHOD("get_width"), &GoZenVideo::get_width);
	ClassDB::bind_method(D_METHOD("get_height"), &GoZenVideo::get_height);
	ClassDB::bind_method(D_METHOD("get_padding"), &GoZenVideo::get_padding);
	ClassDB::bind_method(D_METHOD("get_rotation"), &GoZenVideo::get_rotation);
	ClassDB::bind_method(D_METHOD("get_interlaced"), &GoZenVideo::get_interlaced);
	ClassDB::bind_method(D_METHOD("get_aspect_ratio"), &GoZenVideo::get_aspect_ratio);
	ClassDB::bind_method(D_METHOD("get_hardware_device"), &GoZenVideo::get_hardware_device);
	ClassDB::bind_method(D_METHOD("get_pixel_format"), &GoZenVideo::get_pixel_format);
	ClassDB::bind_method(D_METHOD("get_color_profile"), &GoZenVideo::get_color_profile);
	ClassDB::bind_method(D_METHOD("has_alpha"), &GoZenVideo::has_alpha);
	ClassDB::bind_method(D_METHOD("is_full_color_range"), &GoZenVideo::is_full_color_range);
	ClassDB::bind_method(D_METHOD("is_using_sws"), &GoZenVideo::is_using_sws);

	ClassDB::bind_method(D_METHOD("get_duration_us"), &GoZenVideo::get_duration_us);
	ClassDB::bind_method(D_METHOD("get_frame_count"), &GoZenVideo::get_frame_count);
	ClassDB::bind_method(D_METHOD("get_current_frame"), &GoZenVideo::get_current_frame);
	ClassDB::bind_method(D_METHOD("get_framerate"), &GoZenVideo::get_framerate);

	ClassDB::bind_method(D_METHOD("get_headers"), &GoZenVideo::get_headers);
	ClassDB::bind_method(D_METHOD("get_debug_enabled"), &GoZenVideo::get_debug_enabled);

	ClassDB::bind_method(D_METHOD("set_headers", "headers"), &GoZenVideo::set_headers);

	ClassDB::bind_method(D_METHOD("set_network_timeout", "seconds"), &GoZenVideo::set_network_timeout);
	ClassDB::bind_method(D_METHOD("get_network_timeout"), &GoZenVideo::get_network_timeout);

	ClassDB::bind_method(D_METHOD("set_hardware_decoding", "enabled"), &GoZenVideo::set_hardware_decoding);
	ClassDB::bind_method(D_METHOD("get_hardware_decoding"), &GoZenVideo::get_hardware_decoding);
	ClassDB::bind_method(D_METHOD("reselect_decoder"), &GoZenVideo::reselect_decoder);

	ClassDB::bind_method(D_METHOD("set_sws_flag_bilinear"), &GoZenVideo::set_sws_flag_bilinear);
	ClassDB::bind_method(D_METHOD("set_sws_flag_bicubic"), &GoZenVideo::set_sws_flag_bicubic);

	ClassDB::bind_static_method(get_class_static(), D_METHOD("open_hardware_devices"),
								&GoZenVideo::open_hardware_devices);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("get_hardware_devices"),
								&GoZenVideo::get_hardware_devices);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("set_hardware_device_types", "types"),
								&GoZenVideo::set_hardware_device_types);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("get_hardware_device_types"),
								&GoZenVideo::get_hardware_device_types);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("close_hardware_devices"),
								&GoZenVideo::close_hardware_devices);

	ClassDB::add_property(get_class_static(), PropertyInfo(Variant::STRING, "headers"), "set_headers", "get_headers");
	ClassDB::add_property(get_class_static(), PropertyInfo(Variant::FLOAT, "network_timeout"),
						 "set_network_timeout", "get_network_timeout");
	ClassDB::add_property(get_class_static(), PropertyInfo(Variant::BOOL, "hardware_decoding"),
						 "set_hardware_decoding", "get_hardware_decoding");
}
