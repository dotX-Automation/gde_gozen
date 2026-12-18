// Loader of the system libva for FFmpeg's VAAPI hardware decoding.
//
// It defines the libva and libva-drm functions FFmpeg calls, each forwarding to the system's
// libva.so.2 and libva-drm.so.2, loaded on the first call. Without them every call fails and
// vaGetDisplayDRM returns null. vaMapBuffer2 falls back to vaMapBuffer on a libva older than 2.21.
// Built with -fvisibility=hidden, the functions stay inside the library that links it.

#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <va/va.h>
#include <va/va_drm.h>

// Each forwarded function: return type, failure value, name, parameters, arguments, library.
#define VA_FUNCTIONS(X)                                                                                          \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaBeginPicture,                                                   \
	  (VADisplay dpy, VAContextID context, VASurfaceID render_target), (dpy, context, render_target), va)        \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaCreateBuffer,                                                   \
	  (VADisplay dpy, VAContextID context, VABufferType type, unsigned int size, unsigned int num_elements,      \
	   void* data, VABufferID* buf_id), (dpy, context, type, size, num_elements, data, buf_id), va)              \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaCreateConfig,                                                   \
	  (VADisplay dpy, VAProfile profile, VAEntrypoint entrypoint, VAConfigAttrib* attrib_list, int num_attribs,  \
	   VAConfigID* config_id), (dpy, profile, entrypoint, attrib_list, num_attribs, config_id), va)              \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaCreateContext,                                                  \
	  (VADisplay dpy, VAConfigID config_id, int picture_width, int picture_height, int flag,                     \
	   VASurfaceID* render_targets, int num_render_targets, VAContextID* context), (dpy, config_id,              \
	   picture_width, picture_height, flag, render_targets, num_render_targets, context), va)                    \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaCreateImage,                                                    \
	  (VADisplay dpy, VAImageFormat* format, int width, int height, VAImage* image), (dpy, format, width,        \
	   height, image), va)                                                                                       \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaCreateSurfaces,                                                 \
	  (VADisplay dpy, unsigned int format, unsigned int width, unsigned int height, VASurfaceID* surfaces,       \
	   unsigned int num_surfaces, VASurfaceAttrib* attrib_list, unsigned int num_attribs), (dpy, format, width,  \
	   height, surfaces, num_surfaces, attrib_list, num_attribs), va)                                            \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaDeriveImage,                                                    \
	  (VADisplay dpy, VASurfaceID surface, VAImage* image), (dpy, surface, image), va)                           \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaDestroyBuffer,                                                  \
	  (VADisplay dpy, VABufferID buffer_id), (dpy, buffer_id), va)                                               \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaDestroyConfig,                                                  \
	  (VADisplay dpy, VAConfigID config_id), (dpy, config_id), va)                                               \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaDestroyContext,                                                 \
	  (VADisplay dpy, VAContextID context), (dpy, context), va)                                                  \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaDestroyImage,                                                   \
	  (VADisplay dpy, VAImageID image), (dpy, image), va)                                                        \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaDestroySurfaces,                                                \
	  (VADisplay dpy, VASurfaceID* surfaces, int num_surfaces), (dpy, surfaces, num_surfaces), va)               \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaEndPicture,                                                     \
	  (VADisplay dpy, VAContextID context), (dpy, context), va)                                                  \
	X(const char*, "unknown libva error", vaErrorStr, (VAStatus error_status), (error_status), va)               \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaGetDisplayAttributes,                                           \
	  (VADisplay dpy, VADisplayAttribute* attr_list, int num_attributes), (dpy, attr_list, num_attributes), va)  \
	X(VADisplay, NULL, vaGetDisplayDRM, (int fd), (fd), va_drm)                                                  \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaGetImage,                                                       \
	  (VADisplay dpy, VASurfaceID surface, int x, int y, unsigned int width, unsigned int height,                \
	   VAImageID image), (dpy, surface, x, y, width, height, image), va)                                         \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaInitialize,                                                     \
	  (VADisplay dpy, int* major_version, int* minor_version), (dpy, major_version, minor_version), va)          \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaMapBuffer,                                                      \
	  (VADisplay dpy, VABufferID buf_id, void** pbuf), (dpy, buf_id, pbuf), va)                                  \
	X(int, 0, vaMaxNumImageFormats, (VADisplay dpy), (dpy), va)                                                  \
	X(int, 0, vaMaxNumProfiles, (VADisplay dpy), (dpy), va)                                                      \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaPutImage,                                                       \
	  (VADisplay dpy, VASurfaceID surface, VAImageID image, int src_x, int src_y, unsigned int src_width,        \
	   unsigned int src_height, int dest_x, int dest_y, unsigned int dest_width, unsigned int dest_height),      \
	  (dpy, surface, image, src_x, src_y, src_width, src_height, dest_x, dest_y, dest_width, dest_height), va)   \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaQueryConfigProfiles,                                            \
	  (VADisplay dpy, VAProfile* profile_list, int* num_profiles), (dpy, profile_list, num_profiles), va)        \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaQueryImageFormats,                                              \
	  (VADisplay dpy, VAImageFormat* format_list, int* num_formats), (dpy, format_list, num_formats), va)        \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaQuerySurfaceAttributes,                                         \
	  (VADisplay dpy, VAConfigID config, VASurfaceAttrib* attrib_list, unsigned int* num_attribs), (dpy, config, \
	   attrib_list, num_attribs), va)                                                                            \
	X(const char*, "unknown libva error", vaQueryVendorString, (VADisplay dpy), (dpy), va)                       \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaRenderPicture,                                                  \
	  (VADisplay dpy, VAContextID context, VABufferID* buffers, int num_buffers), (dpy, context, buffers,        \
	   num_buffers), va)                                                                                         \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaSetDriverName,                                                  \
	  (VADisplay dpy, char* driver_name), (dpy, driver_name), va)                                                \
	X(VAMessageCallback, NULL, vaSetErrorCallback,                                                               \
	  (VADisplay dpy, VAMessageCallback callback, void* user_context), (dpy, callback, user_context), va)        \
	X(VAMessageCallback, NULL, vaSetInfoCallback,                                                                \
	  (VADisplay dpy, VAMessageCallback callback, void* user_context), (dpy, callback, user_context), va)        \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaSyncSurface,                                                    \
	  (VADisplay dpy, VASurfaceID render_target), (dpy, render_target), va)                                      \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaTerminate, (VADisplay dpy), (dpy), va)                          \
	X(VAStatus, VA_STATUS_ERROR_UNIMPLEMENTED, vaUnmapBuffer,                                                    \
	  (VADisplay dpy, VABufferID buf_id), (dpy, buf_id), va)

// The system function of each forwarded function, null when missing, and of vaMapBuffer2.
#define VA_POINTER(type, failure, name, params, args, lib) static type(*real_##name) params;
VA_FUNCTIONS(VA_POINTER)
static VAStatus (*real_vaMapBuffer2)(VADisplay, VABufferID, void**, uint32_t);

static pthread_once_t loaded = PTHREAD_ONCE_INIT;

// Resolves a forwarded function in its library, when loaded.
#define VA_RESOLVE(type, failure, name, params, args, lib) \
	if (lib)                                                \
		*(void**)&real_##name = dlsym(lib, #name);

// Loads libva.so.2 and libva-drm.so.2 and resolves the system functions, once.
static void load(void) {
	void* va = dlopen("libva.so.2", RTLD_NOW | RTLD_LOCAL);
	void* va_drm = va ? dlopen("libva-drm.so.2", RTLD_NOW | RTLD_LOCAL) : NULL;
	VA_FUNCTIONS(VA_RESOLVE)
	if (va)
		*(void**)&real_vaMapBuffer2 = dlsym(va, "vaMapBuffer2");
}

// Each forwarded function: its system function, or the failure value without one.
#define VA_FORWARD(type, failure, name, params, args, lib) \
	type name params {                                     \
		pthread_once(&loaded, load);                         \
		return real_##name ? real_##name args : failure;     \
	}
VA_FUNCTIONS(VA_FORWARD)

// vaMapBuffer2 of the system libva, else its vaMapBuffer, which ignores the flags.
VAStatus vaMapBuffer2(VADisplay dpy, VABufferID buf_id, void** pbuf, uint32_t flags) {
	pthread_once(&loaded, load);
	if (real_vaMapBuffer2)
		return real_vaMapBuffer2(dpy, buf_id, pbuf, flags);
	return vaMapBuffer(dpy, buf_id, pbuf);
}
