#ifdef _WIN32
// Makes d3d12.h declare the struct-returning ID3D12Device methods with the hidden return pointer of the Windows COM ABI.
#define WIDL_EXPLICIT_AGGREGATE_RETURNS
#endif

#include "hw_devices.hpp"
#include "ffmpeg.hpp"

#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#ifdef __ANDROID__
#include <dlfcn.h>
#include <media/NdkMediaCodec.h>
#endif
#ifdef _WIN32
#include <windows.h>
#include <d3d11.h>
#include <d3d12.h>
#include <d3d9.h>
#include <dxgi1_4.h>
#include <dxva2api.h>
extern "C" {
#include <libavutil/hwcontext_d3d11va.h>
#include <libavutil/hwcontext_d3d12va.h>
#include <libavutil/hwcontext_dxva2.h>
}
#endif
#if __has_include(<ffnvcodec/dynlink_loader.h>)
#define FFNV_LOG_FUNC(logctx, msg, ...) av_log(logctx, AV_LOG_ERROR, msg, __VA_ARGS__)
#define FFNV_DEBUG_LOG_FUNC(logctx, msg, ...) av_log(logctx, AV_LOG_DEBUG, msg, __VA_ARGS__)
#include <ffnvcodec/dynlink_loader.h>
extern "C" {
#include <libavutil/hwcontext_cuda.h>
}
#endif
#if __has_include(<va/va.h>)
extern "C" {
#include <libavutil/hwcontext_vaapi.h>
}
#endif
#if __has_include(<vulkan/vulkan.h>)
extern "C" {
#include <libavutil/hwcontext_vulkan.h>
}
#endif


// State of a device type with a registry entry. An untried type has none.
enum class DeviceState { OPENING, OPEN, FAILED };

// Name of each DeviceState, as snapshot() reports it.
static const char* const STATE_NAMES[] = {"opening", "open", "failed"};

// Registry entry of a device type: its state, the registry's reference to its device when open, and
// the name of its GPU or driver.
struct DeviceEntry {
	DeviceState state = DeviceState::OPENING;
	AVBufferRef* device = nullptr;
	std::string name;
};

static std::mutex registry_mutex;                // Guards registry, never held while a type opens.
static std::condition_variable registry_changed; // Notified each time a type ends opening.
static std::map<AVHWDeviceType, DeviceEntry> registry; // Entry of each type opening or tried.

// What the MediaCodec check found Android's default decoder of a codec to be.
enum class DecoderKind { UNKNOWN, HARDWARE, SOFTWARE };

// Result of the MediaCodec check per codec, guarded by registry_mutex and forgotten by close_all().
static std::map<AVCodecID, DecoderKind> mediacodec_kinds;


// True when this FFmpeg build supports device type.
static bool is_supported(enum AVHWDeviceType type) {
	for (AVHWDeviceType t = AV_HWDEVICE_TYPE_NONE; (t = av_hwdevice_iterate_types(t)) != AV_HWDEVICE_TYPE_NONE;)
		if (t == type)
			return true;
	return false;
}


// Default order of the supported device types.
static std::vector<AVHWDeviceType> default_types() {
	std::vector<AVHWDeviceType> list;
	for (AVHWDeviceType type : HW_DEVICE_ORDER)
		if (is_supported(type))
			list.push_back(type);
	return list;
}

// The listed device types, guarded by types_mutex.
static std::vector<AVHWDeviceType> listed_types = default_types();

// Guards listed_types and is never held together with registry_mutex.
static std::mutex types_mutex;


void HwDevices::set_types(const PackedStringArray& names) {
	std::vector<AVHWDeviceType> list;
	for (const String& name : names) {
		AVHWDeviceType type = av_hwdevice_find_type_by_name(name.strip_edges().to_lower().utf8().get_data());
		if (type == AV_HWDEVICE_TYPE_NONE) {
			UtilityFunctions::push_warning("GoZenVideo: unknown hardware device type \"" + name + "\"");
			continue;
		}
		if (std::find(std::begin(HW_DEVICE_ORDER), std::end(HW_DEVICE_ORDER), type) == std::end(HW_DEVICE_ORDER)) {
			UtilityFunctions::push_warning("GoZenVideo: unsupported hardware device type \"" + name + "\"");
			continue;
		}
		if (is_supported(type) && std::find(list.begin(), list.end(), type) == list.end())
			list.push_back(type);
	}
	std::lock_guard<std::mutex> lock(types_mutex);
	listed_types = list;
}


PackedStringArray HwDevices::get_types() {
	PackedStringArray names;
	for (AVHWDeviceType type : types())
		names.push_back(av_hwdevice_get_type_name(type));
	return names;
}


std::vector<AVHWDeviceType> HwDevices::types() {
	std::lock_guard<std::mutex> lock(types_mutex);
	return listed_types;
}


#if __has_include(<ffnvcodec/dynlink_loader.h>)
// Name of the GPU of the CUDA context in cuda, empty when the driver does not answer.
static std::string cuda_device_name(AVCUDADeviceContext* cuda) {
	CudaFunctions* cu = nullptr;
	char name[256] = "";
	CUdevice device;
	CUcontext popped;
	if (cuda_load_functions(&cu, nullptr) == 0 && cu->cuCtxPushCurrent(cuda->cuda_ctx) == CUDA_SUCCESS) {
		if (cu->cuCtxGetDevice(&device) != CUDA_SUCCESS || cu->cuDeviceGetName(name, sizeof(name), device) != CUDA_SUCCESS)
			name[0] = '\0';
		cu->cuCtxPopCurrent(&popped);
	}
	cuda_free_functions(&cu);
	return name;
}
#endif

#ifdef _WIN32
// Owning pointer to a COM interface, released on destruction.
template <typename T>
struct ComPtr {
	T* ptr = nullptr;
	ComPtr() = default;
	ComPtr(const ComPtr&) = delete;
	ComPtr& operator=(const ComPtr&) = delete;
	~ComPtr() {
		if (ptr)
			ptr->Release();
	}
	T** operator&() { return &ptr; }
	T* operator->() const { return ptr; }
	explicit operator bool() const { return ptr != nullptr; }
};

// UTF-8 form of the null-terminated UTF-16 string wide.
static std::string utf8_from_wide(const wchar_t* wide) {
	int size = WideCharToMultiByte(CP_UTF8, 0, wide, -1, nullptr, 0, nullptr, nullptr);
	if (size <= 1)
		return "";
	std::string utf8(size - 1, '\0');
	WideCharToMultiByte(CP_UTF8, 0, wide, -1, &utf8[0], size, nullptr, nullptr);
	return utf8;
}

// Description of adapter, empty when it does not answer.
static std::string adapter_name(IDXGIAdapter* adapter) {
	DXGI_ADAPTER_DESC desc;
	return SUCCEEDED(adapter->GetDesc(&desc)) ? utf8_from_wide(desc.Description) : "";
}

// Adapter name of the D3D11 device in d3d11, empty when it cannot be read.
static std::string d3d11va_device_name(AVD3D11VADeviceContext* d3d11) {
	ComPtr<IDXGIDevice> dxgi_device;
	ComPtr<IDXGIAdapter> adapter;
	if (FAILED(d3d11->device->QueryInterface(__uuidof(IDXGIDevice), (void**)&dxgi_device)) ||
		FAILED(dxgi_device->GetAdapter(&adapter)))
		return "";
	return adapter_name(adapter.ptr);
}

// Adapter name of the D3D12 device in d3d12, empty when it cannot be read.
static std::string d3d12va_device_name(AVD3D12VADeviceContext* d3d12) {
	typedef HRESULT(WINAPI * CreateFactory)(REFIID, void**);
	std::unique_ptr<std::remove_pointer_t<HMODULE>, decltype(&FreeLibrary)> dxgi(
		LoadLibraryExW(L"dxgi.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32), FreeLibrary);
	auto create_factory = dxgi ? (CreateFactory)(void*)GetProcAddress(dxgi.get(), "CreateDXGIFactory1") : nullptr;
	if (!create_factory)
		return "";
	LUID luid;
	d3d12->device->GetAdapterLuid(&luid);
	ComPtr<IDXGIFactory4> factory;
	ComPtr<IDXGIAdapter> adapter;
	if (FAILED(create_factory(__uuidof(IDXGIFactory4), (void**)&factory)) ||
		FAILED(factory->EnumAdapterByLuid(luid, __uuidof(IDXGIAdapter), (void**)&adapter)))
		return "";
	return adapter_name(adapter.ptr);
}

// Adapter name of the Direct3D 9 device behind the device manager in dxva2, empty when it cannot be read.
static std::string dxva2_device_name(AVDXVA2DeviceContext* dxva2) {
	HANDLE handle;
	if (FAILED(dxva2->devmgr->OpenDeviceHandle(&handle)))
		return "";
	std::string name;
	IDirect3DDevice9* device = nullptr;
	if (SUCCEEDED(dxva2->devmgr->LockDevice(handle, &device, TRUE))) {
		ComPtr<IDirect3D9> d3d;
		D3DDEVICE_CREATION_PARAMETERS parameters;
		D3DADAPTER_IDENTIFIER9 identifier;
		if (SUCCEEDED(device->GetCreationParameters(&parameters)) && SUCCEEDED(device->GetDirect3D(&d3d)) &&
			SUCCEEDED(d3d->GetAdapterIdentifier(parameters.AdapterOrdinal, 0, &identifier)))
			name = identifier.Description;
		device->Release();
		dxva2->devmgr->UnlockDevice(handle, FALSE);
	}
	dxva2->devmgr->CloseDeviceHandle(handle);
	return name;
}
#endif

#if __has_include(<va/va.h>)
// Vendor string of the driver of the VAAPI display in vaapi, followed by its render node.
static std::string vaapi_device_name(AVVAAPIDeviceContext* vaapi, const std::string& node) {
	const char* vendor = vaQueryVendorString(vaapi->display);
	return std::string(vendor ? vendor : "") + " (" + node + ")";
}
#endif

#if __has_include(<vulkan/vulkan.h>)
// True when the Vulkan device vk enabled the video decode queue extension.
static bool vulkan_decodes(AVVulkanDeviceContext* vk) {
	for (int e = 0; e < vk->nb_enabled_dev_extensions; e++)
		if (!strcmp(vk->enabled_dev_extensions[e], VK_KHR_VIDEO_DECODE_QUEUE_EXTENSION_NAME))
			return true;
	return false;
}

// Name of the physical device of vk, followed by its driver name and info.
static std::string vulkan_device_name(AVVulkanDeviceContext* vk) {
	auto get_properties = (PFN_vkGetPhysicalDeviceProperties2)vk->get_proc_addr(vk->inst,
																				  "vkGetPhysicalDeviceProperties2");
	if (!get_properties)
		return "";
	VkPhysicalDeviceDriverProperties driver = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES};
	VkPhysicalDeviceProperties2 properties = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, &driver};
	get_properties(vk->phys_dev, &properties);
	return std::string(properties.properties.deviceName) + " (" + driver.driverName + " " + driver.driverInfo + ")";
}
#endif


// Name of the GPU or driver of device, a device of type opened on node, empty when it cannot be read.
static std::string device_name(enum AVHWDeviceType type, AVBufferRef* device, const std::string& node) {
	void* hwctx = ((AVHWDeviceContext*)device->data)->hwctx;
	switch (type) {
#ifdef _WIN32
	case AV_HWDEVICE_TYPE_D3D11VA:
		return d3d11va_device_name((AVD3D11VADeviceContext*)hwctx);
	case AV_HWDEVICE_TYPE_D3D12VA:
		return d3d12va_device_name((AVD3D12VADeviceContext*)hwctx);
	case AV_HWDEVICE_TYPE_DXVA2:
		return dxva2_device_name((AVDXVA2DeviceContext*)hwctx);
#endif
#if __has_include(<ffnvcodec/dynlink_loader.h>)
	case AV_HWDEVICE_TYPE_CUDA:
		return cuda_device_name((AVCUDADeviceContext*)hwctx);
#endif
#if __has_include(<va/va.h>)
	case AV_HWDEVICE_TYPE_VAAPI:
		return vaapi_device_name((AVVAAPIDeviceContext*)hwctx, node);
#endif
#if __has_include(<vulkan/vulkan.h>)
	case AV_HWDEVICE_TYPE_VULKAN:
		return vulkan_device_name((AVVulkanDeviceContext*)hwctx);
#endif
	default:
		return "";
	}
}

#ifdef __ANDROID__
// Codec and MIME type of each MediaCodec wrapper FFmpeg offers.
static const struct {
	AVCodecID codec;
	const char* mime;
} MEDIACODEC_MIMES[] = {{AV_CODEC_ID_H264, "video/avc"},
						{AV_CODEC_ID_HEVC, "video/hevc"},
						{AV_CODEC_ID_VP8, "video/x-vnd.on2.vp8"},
						{AV_CODEC_ID_VP9, "video/x-vnd.on2.vp9"},
						{AV_CODEC_ID_AV1, "video/av01"},
						{AV_CODEC_ID_MPEG2VIDEO, "video/mpeg2"},
						{AV_CODEC_ID_MPEG4, "video/mp4v-es"}};

// True when the Android decoder component name is a software one, by the filter of FFmpeg's own
// MediaCodec wrapper plus the c2.android. prefix of Codec2.
static bool is_software_decoder_name(const std::string& name) {
	return name.find("OMX.google") != std::string::npos || name.find("OMX.ffmpeg") != std::string::npos ||
		   (name.find("OMX.SEC") != std::string::npos && name.find(".sw.") != std::string::npos) ||
		   name == "OMX.qcom.video.decoder.hevcswvdec" || name.rfind("c2.android.", 0) == 0;
}

// Creates Android's default decoder of each MIME type of MEDIACODEC_MIMES, records its kind per
// codec in kinds, and sets name to the decoders found, hardware first, as "<codec>: <decoder>"
// joined by ", ". Returns true when a type is hardware or unknown with a decoder created. The
// component name needs AMediaCodec_getName, API 28, resolved at run time: older Android leaves it unknown.
static bool check_mediacodec(std::map<AVCodecID, DecoderKind>& kinds, std::string& name) {
	typedef media_status_t (*GetName)(AMediaCodec*, char**);
	typedef void (*ReleaseName)(AMediaCodec*, char*);
	static void* media = dlopen("libmediandk.so", RTLD_NOW);
	auto get_name = media ? (GetName)dlsym(media, "AMediaCodec_getName") : nullptr;
	auto release_name = media ? (ReleaseName)dlsym(media, "AMediaCodec_releaseName") : nullptr;
	std::string hardware, software;
	bool usable = false;

	for (const auto& entry : MEDIACODEC_MIMES) {
		DecoderKind kind = DecoderKind::UNKNOWN;
		std::string decoder;
		AMediaCodec* codec = AMediaCodec_createDecoderByType(entry.mime);
		if (codec) {
			char* component = nullptr;
			if (get_name && release_name && get_name(codec, &component) == AMEDIA_OK && component) {
				decoder = component;
				kind = is_software_decoder_name(decoder) ? DecoderKind::SOFTWARE : DecoderKind::HARDWARE;
				release_name(codec, component);
			}
			AMediaCodec_delete(codec);
			usable = usable || kind != DecoderKind::SOFTWARE;
		}
		kinds[entry.codec] = kind;
		if (!decoder.empty()) {
			std::string& list = kind == DecoderKind::HARDWARE ? hardware : software;
			list += (list.empty() ? "" : ", ") + std::string(avcodec_get_name(entry.codec)) + ": " + decoder;
		}
	}
	name = hardware + (hardware.empty() || software.empty() ? "" : ", ") + software;
	return usable;
}
#endif


// Opens a device of type on its default device, on each render node in turn for VAAPI, or on each
// physical device in turn for Vulkan, keeping the first with the video decode queue extension, and
// sets name to its device_name(). For MediaCodec runs check_mediacodec() first, which sets name, and
// opens only when it found a usable decoder, on no window. Null when none opens.
static AVBufferRef* create_device(enum AVHWDeviceType type, std::string& name) {
	bool vaapi = type == AV_HWDEVICE_TYPE_VAAPI, vulkan = type == AV_HWDEVICE_TYPE_VULKAN;
#ifdef __ANDROID__
	if (type == AV_HWDEVICE_TYPE_MEDIACODEC) {
		std::map<AVCodecID, DecoderKind> kinds;
		bool usable = check_mediacodec(kinds, name);
		{
			std::lock_guard<std::mutex> lock(registry_mutex);
			mediacodec_kinds = kinds;
		}
		if (!usable)
			return nullptr;
	}
#endif

	for (int i = 0; i < (vaapi || vulkan ? 8 : 1); i++) {
		std::string node = vaapi ? "/dev/dri/renderD" + std::to_string(128 + i) : std::to_string(i);
		AVBufferRef* device = nullptr;

		int response = av_hwdevice_ctx_create(&device, type, vaapi || vulkan ? node.c_str() : nullptr, nullptr, 0);
		if (response == AVERROR(ENODEV) && vulkan)
			break;
		if (response < 0)
			continue;
#if __has_include(<vulkan/vulkan.h>)
		if (vulkan && !vulkan_decodes((AVVulkanDeviceContext*)((AVHWDeviceContext*)device->data)->hwctx)) {
			av_buffer_unref(&device);
			continue;
		}
#endif
		if (type != AV_HWDEVICE_TYPE_MEDIACODEC)
			name = device_name(type, device, node);
		return device;
	}

	return nullptr;
}


AVBufferRef* HwDevices::acquire(enum AVHWDeviceType type, const InterruptState* interrupt) {
	std::unique_lock<std::mutex> lock(registry_mutex);
	while (true) {
		if (interrupt && interrupt->aborted.load(std::memory_order_relaxed))
			return nullptr;
		auto entry = registry.find(type);
		if (entry == registry.end()) {
			registry[type] = DeviceEntry{};
			lock.unlock();
			bool was_quiet = FFmpeg::quiet;
			FFmpeg::quiet = true;
			std::string name;
			AVBufferRef* device = create_device(type, name);
			FFmpeg::quiet = was_quiet;
			lock.lock();
			registry[type] = {device ? DeviceState::OPEN : DeviceState::FAILED, device, name};
			registry_changed.notify_all();
		} else if (entry->second.state == DeviceState::OPEN) {
			return av_buffer_ref(entry->second.device);
		} else if (entry->second.state == DeviceState::FAILED) {
			return nullptr;
		} else {
			registry_changed.wait_for(lock, std::chrono::milliseconds(10));
		}
	}
}


Dictionary HwDevices::open_all() {
	{
		std::lock_guard<std::mutex> lock(registry_mutex);
		for (auto entry = registry.begin(); entry != registry.end();)
			entry = entry->second.state == DeviceState::FAILED ? registry.erase(entry) : std::next(entry);
	}
	for (AVHWDeviceType type : types()) {
		AVBufferRef* device = acquire(type, nullptr);
		av_buffer_unref(&device);
	}
	return snapshot();
}


Dictionary HwDevices::snapshot() {
	Dictionary devices;
	std::vector<AVHWDeviceType> list = types();
	std::lock_guard<std::mutex> lock(registry_mutex);
	for (AVHWDeviceType type : list) {
		auto entry = registry.find(type);
		bool untried = entry == registry.end();
		Dictionary device;
		device["state"] = untried ? "untried" : STATE_NAMES[(int)entry->second.state];
		device["name"] = untried ? String() : String::utf8(entry->second.name.c_str());
		devices[av_hwdevice_get_type_name(type)] = device;
	}
	return devices;
}


bool HwDevices::is_failed(enum AVHWDeviceType type) {
	std::lock_guard<std::mutex> lock(registry_mutex);
	auto entry = registry.find(type);
	return entry != registry.end() && entry->second.state == DeviceState::FAILED;
}


void HwDevices::close_all() {
	std::map<AVHWDeviceType, DeviceEntry> dropped;
	{
		std::unique_lock<std::mutex> lock(registry_mutex);
		registry_changed.wait(lock, [] {
			return std::none_of(registry.begin(), registry.end(),
								[](const auto& entry) { return entry.second.state == DeviceState::OPENING; });
		});
		dropped.swap(registry);
		mediacodec_kinds.clear();
	}
	for (auto& [type, entry] : dropped)
		av_buffer_unref(&entry.device);
}


bool HwDevices::is_software_mediacodec(enum AVCodecID codec_id, const InterruptState* interrupt) {
#ifdef __ANDROID__
	AVBufferRef* device = acquire(AV_HWDEVICE_TYPE_MEDIACODEC, interrupt);
	av_buffer_unref(&device);
	std::lock_guard<std::mutex> lock(registry_mutex);
	auto kind = mediacodec_kinds.find(codec_id);
	return kind != mediacodec_kinds.end() && kind->second == DecoderKind::SOFTWARE;
#else
	return false;
#endif
}
