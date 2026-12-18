#include "register_types.hpp"


// Installs FFmpeg's log callback and registers the extension's classes at the scene level.
void initialize_gozen_library_init_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE)
		return;

	av_log_set_callback(FFmpeg::log_callback);

	ClassDB::register_class<GoZenVideo>();
	ClassDB::register_class<GoZenAudio>();
	ClassDB::register_class<GoZenMetadata>();

	ClassDB::register_class<AudioStreamFFmpeg>();
	ClassDB::register_class<AudioStreamFFmpegPlayback>();
}

// Unregisters nothing: godot-cpp unregisters the classes itself.
void uninitialize_gozen_library_init_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE)
		return;
}

extern "C" {
// Entry point named by entry_symbol in gozen.gdextension.
GDExtensionBool GDE_EXPORT gozen_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address,
											  GDExtensionClassLibraryPtr p_library,
											  GDExtensionInitialization* r_initialization) {
	GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);

	init_obj.register_initializer(initialize_gozen_library_init_module);
	init_obj.register_terminator(uninitialize_gozen_library_init_module);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);

	return init_obj.init();
}
}
