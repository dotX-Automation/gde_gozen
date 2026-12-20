#pragma once

#include "ffmpeg.hpp"
#include "ffmpeg_helpers.hpp"
#include "hw_devices.hpp"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

using namespace godot;


// Pull-based video frame decoder over FFmpeg.
//
// open() selects the first decodable video stream and decodes its first frame, frame 0.
// It tries the hardware decoders first, one per device type, then the software decoder, and keeps
// the first one that decodes that frame. Its logs stay quiet while it tries them, unless debug.
// A hardware frame is mapped or downloaded to system memory before it reaches the planes. A frame
// of another pixel format than the previous one rebuilds the conversion in place, and a frame of
// another size ends next_frame() with false. Changing hardware_decoding or calling reselect_decoder()
// repeats the selection at the next next_frame() or seek_frame(). A hardware decoder that fails in
// next_frame() or seek_frame() is replaced by the software one in the same call, and the selections
// skip the hardware decoders until reselect_decoder(), a hardware_decoding change or a format change.
// A video decoding in software without a device retries the hardware decoders once at each change of
// its pixel format or codec profile, when one of them is a wrapper decoder or has a device type that
// has not failed to open.
// Each next_frame() or seek_frame() then leaves its frame's YUV(A) 4:2:0 planes in
// get_y/u/v/a_data(), converted through swscale from any other pixel format.
// It exposes the playback and render facts only: the media catalog is GoZenMetadata's.
// A member not marked any thread belongs to the decoding thread, the one running open(), seek_frame() and next_frame().
class GoZenVideo : public Resource {
	GDCLASS(GoZenVideo, Resource);

  public:
	GoZenVideo() {}
	~GoZenVideo() { close(); }

	// Opens video_path: a file, a res:// or user:// path read whole into memory, or a network URL, and decodes
	// its first frame, frame 0, through _select_decoder(). A live source, one without a frame count or a usable
	// duration, keeps that frame, a finite one seeks back to it. A device type no thread opened yet opens on the
	// calling thread. Fails when already open, once cancel() ran, or when no decoder or seek to frame 0 succeeds.
	Error open(const String& video_path);
	// Releases the decoder and the source. Idempotent.
	void close();

	inline bool is_open() const { return loaded; }

	// Seeks to frame frame_nr, frame_nr frame durations after frame 0, and decodes it into the planes, or the next
	// frame when its packet failed to decode. A failing hardware decoder is replaced as in next_frame() and the seek
	// runs again. A seek landing on the end retries a frame earlier, up to 10 times. FAILED, current_frame unchanged,
	// when no frame decodes. Runs a requested reselection first, and one finding no decoder closes the video.
	Error seek_frame(int frame_nr);
	// Decodes the next frame into the planes, or only counts it when skip is true. False on a failed read (the
	// end, an error, a timeout or cancel()) or a frame of another size. Runs a requested reselection first, and
	// one without hardware after a hardware decoder fails: a seekable finite source then seeks to the next frame,
	// any other takes the new decoder's first frame after a keyframe wait. One finding no decoder closes the video.
	bool next_frame(bool skip = false);

	// Custom HTTP headers of a network open(), as FFmpeg's headers option.
	inline void set_headers(const String& headers_str) { headers = headers_str; }
	inline String get_headers() const { return headers; }

	// Aborts the current blocking open(), seek_frame() or next_frame() and makes every later one fail
	// at once: a cancelled instance is dead. Callable from any thread.
	inline void cancel() { interrupt.aborted.store(true, std::memory_order_relaxed); }

	// Seconds a blocking open, seek or read may stall before it fails, 0 for infinite.
	inline void set_network_timeout(double seconds) {
		network_timeout_us = seconds > 0.0 ? (int64_t)(seconds * 1'000'000.0) : 0;
	}
	inline double get_network_timeout() const { return (double)network_timeout_us / 1'000'000.0; }

	// Opens every listed hardware device type that is untried or failed, and returns
	// get_hardware_devices(). Blocks the calling thread for each probe: CUDA about 120 ms, about 2 s when
	// it wakes a sleeping laptop GPU, Vulkan up to hundreds of milliseconds. Process-wide, any thread.
	// Meanwhile a concurrent get_hardware_devices() reports the type being probed as "opening".
	static inline Dictionary open_hardware_devices() { return HwDevices::open_all(); }
	// State of each listed hardware device type, keyed by type name in list order:
	// {"state": "open", "opening", "failed" or "untried", "name": the GPU or driver name}. Empty without
	// hardware decoding. Never blocks on a probe. Process-wide, any thread.
	static inline Dictionary get_hardware_devices() { return HwDevices::snapshot(); }
	// Sets the hardware device types a video may use and their order, by FFmpeg's names ("cuda", "vaapi", ...),
	// matched case-insensitively and trimmed. A repeat keeps its first position, a type this build lacks is dropped,
	// an unknown or unsupported name logs a warning, and [] means software only. An open video applies it at its
	// next reselection. Process-wide, any thread, never blocks.
	static inline void set_hardware_device_types(const PackedStringArray& types) { HwDevices::set_types(types); }
	// Names of the listed hardware device types in order, by default those this build supports in
	// preference order. Process-wide, any thread, never blocks.
	static inline PackedStringArray get_hardware_device_types() { return HwDevices::get_types(); }
	// Returns every hardware device type to untried and drops the shared references. Blocks while a type
	// is being opened, up to a whole probe (about 2 s on a sleeping laptop GPU). A decoder keeps its
	// device until it closes. Destroying a CUDA context costs about 60 ms on the thread that drops the
	// last reference. Process-wide, any thread.
	static inline void close_hardware_devices() { HwDevices::close_all(); }

	// Tries the hardware decoders before the software one, read by open(). On by default. Setting another
	// value on an open video requests a decoder reselection under it, run by the next next_frame() or
	// seek_frame(), with the hardware decoders allowed again after a failure. Setting the current value
	// does nothing. Any thread.
	inline void set_hardware_decoding(bool enabled) {
		if (hardware_decoding.exchange(enabled) != enabled) {
			hardware_failed.store(false);
			reselect.store(true);
		}
	}
	inline bool get_hardware_decoding() const { return hardware_decoding.load(); }
	// Requests a decoder reselection under the current hardware_decoding, run by the next next_frame() or
	// seek_frame(), with the hardware decoders allowed again after a failure: the retry after
	// open_hardware_devices(). Any thread.
	inline void reselect_decoder() {
		hardware_failed.store(false);
		reselect.store(true);
	}

	// Scaling algorithm of the swscale conversion, read by open().
	inline void set_sws_flag_bilinear() { sws_flag = SWS_BILINEAR; }
	inline void set_sws_flag_bicubic() { sws_flag = SWS_BICUBIC; }

	// Planes of the current frame as FORMAT_R8 images: Y and A at the resolution, U and V at half of
	// it, rounded up. get_a_data() holds a plane only when has_alpha(). Decoding thread only.
	inline Ref<Image> get_y_data() const { return y_data; }
	inline Ref<Image> get_u_data() const { return u_data; }
	inline Ref<Image> get_v_data() const { return v_data; }
	inline Ref<Image> get_a_data() const { return a_data; }

	// Path of the last open().
	inline String get_media_path() const { return path; }

	// Decoded frame size in pixels, which is the render size.
	inline Vector2i get_resolution() const { return resolution; }

	inline int get_width() const { return resolution.x; }
	inline int get_height() const { return resolution.y; }
	// Row padding of the decoded Y plane in bytes. The exposed planes carry none. Decoding thread only.
	inline int get_padding() const { return padding; }
	// Display rotation in degrees.
	inline int get_rotation() const { return rotation; }
	// 0 for progressive, 1 for top field first, 2 for bottom field first.
	inline int get_interlaced() const { return interlaced; }

	// Container duration in µs, 0 or less when unknown.
	inline int64_t get_duration_us() const { return duration; }
	// Frame count of the stream, or estimated from the duration from frame 0 on. 0 or less when unknown,
	// as for a live source.
	inline int64_t get_frame_count() const { return frame_count; };
	// Index of the frame in the planes: the previous index plus one. On a seekable finite source, packets that failed
	// to decode since the last seek add up to as many more, toward the frame's timestamp from frame 0 in frame
	// durations. Decoding thread only.
	inline int64_t get_current_frame() const { return current_frame; }

	// Sample aspect ratio, 0 when unknown.
	inline float get_aspect_ratio() const { return sar; }
	// Frames per second, 24 when the source states none.
	inline float get_framerate() const { return framerate; }

	// Device type that decoded the frame in the planes: "cuda", "vaapi", "vulkan", "d3d11va", "d3d12va",
	// "dxva2" or "mediacodec". Empty when it was decoded in software, including by a hardware decoder
	// that fell back to software inside libavcodec. Any thread.
	inline String get_hardware_device() const {
		const char* device = frame_device.load(std::memory_order_relaxed);
		return device ? String(device) : String("");
	}

	// Pixel format name of the frames reaching the conversion, which follows a mid-stream change. Decoding thread only.
	inline String get_pixel_format() const { return pixel_format; }
	// Color primaries name, as FFmpeg spells it.
	inline String get_color_profile() const {
		const char* name = av_color_primaries_name(color_profile);
		return name ? String(name) : String("");
	}

	inline bool has_alpha() const { return alpha_layer; }

	// True for full (JPEG) range, false for limited (MPEG) range.
	inline bool is_full_color_range() const { return full_color_range; }
	// True when swscale converts every frame. Follows a mid-stream pixel format change. Decoding thread only.
	inline bool is_using_sws() const { return using_sws; }

	// Turns this instance's debug log on or off, and sets FFmpeg's global log level to verbose or info.
	inline void enable_debug() {
		av_log_set_level(AV_LOG_VERBOSE);
		debug = true;
	}
	inline void disable_debug() {
		av_log_set_level(AV_LOG_INFO);
		debug = false;
	}
	inline bool get_debug_enabled() const { return debug; }

  private:
	UniqueAVFormatCtxInput av_format_ctx;
	UniqueAVCodecCtx av_codec_ctx;
	UniqueAVIOContext avio_ctx;
	AVStream* av_stream = nullptr; // Borrowed from av_format_ctx.

	UniqueAVPacket av_packet;
	UniqueAVFrame av_frame;
	UniqueAVFrame av_sws_frame;
	UniqueAVFrame av_sw_frame; // System memory mapping or copy of a hardware frame.
	UniqueSwsCtx sws_ctx;
	std::atomic<const char*> frame_device{nullptr}; // Static name of the device of the last copied frame, or null.

	enum AVColorPrimaries color_profile = AVCOL_PRI_UNSPECIFIED;

	std::unique_ptr<BufferData> buffer_data; // AVIO opaque of a memory source, released after avio_ctx.

	InterruptState interrupt;                 // Abort and deadline of open(), seek_frame() and next_frame().
	int64_t network_timeout_us = 5'000'000;   // 0 for infinite.

	int64_t current_frame = 0;
	int padding = 0;

	int8_t rotation = 0;
	int8_t interlaced = 0; // 0 for progressive, 1 for top field first, 2 for bottom field first.

	int64_t duration = 0; // In µs.
	int64_t frame_count = 0;

	int64_t stream_start = 0;     // Start time of the stream, in 100 ns ticks, 0 when unknown.
	int64_t start_time_video = 0; // Timestamp of frame 0, the first frame open() decoded, in 100 ns ticks.
	int64_t frame_timestamp = 0;  // Target of the last seek, in 100 ns ticks from frame 0.

	double average_frame_duration = 0; // In 100 ns ticks.
	double stream_time_base_video = 0; // 100 ns ticks per stream time base unit.

	float sar = 0;
	float framerate = 0.;

	bool loaded = false; // True from a successful open() until close().
	bool debug = false;
	std::atomic<bool> hardware_decoding{true};
	std::atomic<bool> reselect{false};        // A decoder reselection is requested.
	std::atomic<bool> hardware_failed{false}; // A hardware decoder failed while decoding: selections skip hardware.
	bool decoder_failed = false; // The last decode, map or download failed in the decoder itself.
	// Packet handling of _get_frame(). A seek on a timeline source or a new decoder on an open video sets key_wait,
	// and a selected hardware decoder clears skip_failed: its failed packets then end the read as a hardware failure.
	FFmpeg::ReadState read_state;
	int64_t dropped_frames = 0; // Packets skipped since the last seek that current_frame has not yet counted.
	bool using_sws = false; // The decoded pixel format is not YUV420P, YUVJ420P or YUVA420P.
	bool full_color_range = true;

	// Decoder facts open() keeps for a reselection: the software decoder, whether hardware decoders may
	// replace it (false for libvpx alpha), a live source, a source with AVIO_SEEKABLE_NORMAL.
	const AVCodec* software_codec = nullptr;
	bool hardware_allowed = false;
	bool live = false;
	bool seekable = false;

	int sws_flag = SWS_BILINEAR;

	String path = "";
	String pixel_format = "";
	String headers = "";

	Vector2i resolution = Vector2i(0, 0);     // Decoded size, which is the render size.
	Vector2i frame_size = Vector2i(0, 0);     // Size of the first frame, in system memory.
	Vector2i sw_frame_coded = Vector2i(0, 0); // Coded size of the hardware frames av_sw_frame last held.
	int frame_format = AV_PIX_FMT_NONE;       // Pixel format of the last frame, in system memory.
	// Pixel format and codec profile of the last frame the current decoder put in the planes,
	// decoded_format AV_PIX_FMT_NONE before its first one.
	int decoded_format = AV_PIX_FMT_NONE;
	int decoded_profile = AV_PROFILE_UNKNOWN;
	Vector2i src_resolution = Vector2i(0, 0); // Display size: the decoded size scaled by the sample aspect ratio.

	Ref<Image> y_data;
	Ref<Image> u_data;
	Ref<Image> v_data;
	Ref<Image> a_data;

	bool alpha_layer = false;

	PackedByteArray file_buffer; // Bytes of a res:// or user:// source.

	// Opens decoder into av_codec_ctx, on a device from HwDevices::acquire() when it has a hardware
	// configuration, with FFmpeg's threading when threaded, else single threaded. False when the
	// context, the device or avcodec_open2 fails.
	bool _open_codec(const FFmpeg::Decoder& decoder, bool threaded);
	// Receives the next frame into av_frame through FFmpeg::get_frame, with read_state. Sets decoder_failed on an
	// error other than a failed read, AVERROR_EOF, AVERROR_EXIT or EAGAIN, else clears it.
	int _get_frame();
	// Best-effort timestamp of av_frame in stream time base units, AV_NOPTS_VALUE when it has none.
	inline int64_t _frame_pts() const {
		return av_frame->best_effort_timestamp == AV_NOPTS_VALUE ? av_frame->pts : av_frame->best_effort_timestamp;
	}
	// True for a seekable source that is not live.
	inline bool _has_timeline() const { return seekable && !live; }
	// True when the decoder holds a device or is a hardware wrapper decoder (AV_CODEC_CAP_HARDWARE).
	inline bool _hardware_decoder() const {
		return av_codec_ctx->hw_device_ctx || (av_codec_ctx->codec->capabilities & AV_CODEC_CAP_HARDWARE);
	}
	// True, after setting hardware_failed, when response is a failure of the open video's hardware decoder itself:
	// decoder_failed on a _hardware_decoder().
	bool _hardware_failure(int response);
	// Decodes the first frame into av_frame, trying up to 11 times while the decoder answers EAGAIN.
	// Returns 0 or the last FFmpeg error.
	int _decode_first_frame();
	// Tries the hardware decoders, when hardware_decoding and hardware_allowed hold and hardware_failed does not,
	// then software_codec, keeping the first that decodes a frame and setting read_state for it. Before each decoder
	// a _has_timeline() source seeks to frame frame_nr once loaded, else rewinds after a decoder that read, and any
	// other reads on. Returns the frame in system memory, or null with response set to the last error.
	AVFrame* _select_decoder(int& response, int frame_nr);
	// Replaces the decoder through _select_decoder(), after dropping av_sw_frame's buffers. Closes the
	// video and returns null when no decoder decodes a frame.
	AVFrame* _reselect_decoder(int frame_nr);
	// Decodes the next frame into the planes, or only counts it when skip is true, setting current_frame as
	// get_current_frame() states. Returns 0 or an AVERROR.
	int _decode_next(bool skip);
	// Replaces the decoder through _reselect_decoder(), then seeks a _has_timeline() source to the next frame, or
	// puts the new decoder's first frame in the planes unless skip and counts it. Returns 0 or an AVERROR.
	int _reselect_next(bool skip);
	// Returns av_frame, or when it is a hardware frame its copy in av_sw_frame: a read mapping of a VAAPI
	// frame, else a download. Null, setting decoder_failed, when that fails. Else sets frame_device to the
	// frame's device type, the wrapper name of a hardware wrapper decoder, or null for software.
	AVFrame* _software_frame();
	// Copies src, a decoded frame in system memory, into the planes, through _set_conversion() first when its
	// format changed. False, planes unchanged, when its size differs from the first frame's or the conversion
	// fails. Requests a reselection with hardware allowed when src is a software frame of a decoder without a
	// device whose pixel format or profile changed, while hardware_decoding holds and _hardware_possible().
	bool _copy_frame_data(AVFrame* src);
	// True when hardware_allowed and a hardware decoder of the stream is a wrapper decoder or has a device
	// type that has not failed to open.
	bool _hardware_possible();
	// Sets using_sws, sws_ctx, frame_format and pixel_format for frames of pixel format format. The
	// planes are copied as they are only from YUVA420P with alpha_layer, or from YUV420P and YUVJ420P
	// without, else swscale converts to YUVA420P with alpha_layer or YUV420P without. Replaces and frees
	// the previous context. False, changing nothing, when the context fails.
	bool _set_conversion(int format);

	// Flushes the decoder and seeks, on a fresh deadline, to the keyframe at or before frame_timestamp minus back, in
	// 100 ns ticks. Sets read_state.key_wait when _has_timeline(): the decoder then gets no packet before a keyframe.
	// Returns av_seek_frame's result.
	int _seek_frame(int64_t back);
	// Sets frame_timestamp, seeks through _seek_frame() and decodes into the planes the first frame from half a frame
	// before frame_nr on, setting current_frame to frame_nr plus its lateness in frames, at most the packets the decode
	// skipped, and dropped_frames to the rest. A later first frame or the end seeks 1 s, 2 s, 4 s and on earlier, to
	// over 1 s before stream_start, a failed seek going to frame_nr. Returns 0, or an AVERROR leaving current_frame.
	int _seek_decode(int frame_nr);

	// Prints message when debug is on.
	inline void _log(const String& message) {
		if (debug)
			UtilityFunctions::print("GoZenVideo: ", message, ".");
	}
	// Prints message as an error and returns FAILED.
	inline Error _log_err(const String& message) {
		UtilityFunctions::printerr("GoZenVideo: ", message, "!");
		return FAILED;
	}

  protected:
	static void _bind_methods();
};
