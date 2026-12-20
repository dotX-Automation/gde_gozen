#pragma once

extern "C" {
#include <libavutil/buffer.h>
#include <libavutil/hwcontext.h>
}

#include "ffmpeg_helpers.hpp"

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

#include <vector>

using namespace godot;


// Every device type of hardware decoding in the default order, best first.
inline constexpr AVHWDeviceType HW_DEVICE_ORDER[] = {
	AV_HWDEVICE_TYPE_CUDA,  AV_HWDEVICE_TYPE_D3D11VA, AV_HWDEVICE_TYPE_D3D12VA,   AV_HWDEVICE_TYPE_DXVA2,
	AV_HWDEVICE_TYPE_VAAPI, AV_HWDEVICE_TYPE_VULKAN,  AV_HWDEVICE_TYPE_MEDIACODEC};


// Process-wide registry of the shared hardware devices, one per device type.
//
// A type is untried until a thread opens it, opening while that thread probes it, then open with a
// device and the name of its GPU or driver, or failed. The registry lock is never held while a type
// opens, and every probe runs with FFmpeg::quiet set on its thread. The listed types are a process-wide
// list that starts as the types of HW_DEVICE_ORDER this FFmpeg build supports and that set_types()
// replaces. Every method is callable from any thread.
class HwDevices {
  public:
	// Replaces the list with the types named in names, in that order. A name matches case-insensitively
	// with surrounding spaces ignored. An unknown name and a type outside HW_DEVICE_ORDER log a warning,
	// a type of HW_DEVICE_ORDER this build does not support is dropped silently, and a repeat keeps
	// its first position. An empty array lists no type.
	static void set_types(const PackedStringArray& names);
	// Names of the listed types in order, as FFmpeg spells them.
	static PackedStringArray get_types();
	// Copy of the listed types in order.
	static std::vector<AVHWDeviceType> types();
	// Returns a new reference to the open device of type, null when type failed or interrupt is
	// cancelled. Opens an untried type on the calling thread, blocking for the driver call, and waits
	// for a type another thread is opening, a wait a cancel of interrupt ends within 10 ms. Never
	// retries a failed type.
	static AVBufferRef* acquire(enum AVHWDeviceType type, const InterruptState* interrupt);
	// Opens every listed type that is untried or failed, waiting for those another thread is opening,
	// and returns snapshot(). Blocks for each probe.
	static Dictionary open_all();
	// State of each listed type, keyed by type name in list order: {"state": "open", "opening",
	// "failed" or "untried", "name": the GPU or driver name, empty when unknown}. Never waits on a probe.
	static Dictionary snapshot();
	// True when type failed to open. Never waits on a probe.
	static bool is_failed(enum AVHWDeviceType type);
	// Returns every type to untried and drops the registry's references, after waiting for the types
	// being opened. A decoder keeps its device until it closes.
	static void close_all();
	// True when the MediaCodec check found Android's default decoder for codec_id to be a software one.
	// Runs the check through acquire() of MediaCodec when untried. False when the decoder is hardware
	// or unknown, when interrupt is cancelled, and on every platform but Android.
	static bool is_software_mediacodec(enum AVCodecID codec_id, const InterruptState* interrupt);
};
