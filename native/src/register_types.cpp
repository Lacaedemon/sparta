// The library's entry point: registers its classes with the engine.
#include "bodies.hpp"
#include "keeping.hpp"
#include "push_back.hpp"
#include "steering.hpp"

#include <gdextension_interface.h>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

namespace {

void initialize(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(sparta::SpartaBodies);
		GDREGISTER_CLASS(sparta::SpartaKeeping);
		GDREGISTER_CLASS(sparta::SpartaPushBack);
		GDREGISTER_CLASS(sparta::SpartaSteering);
	}
}

void uninitialize(ModuleInitializationLevel) {}

} // namespace

extern "C" GDExtensionBool GDE_EXPORT sparta_native_init(
		GDExtensionInterfaceGetProcAddress get_proc_address, GDExtensionClassLibraryPtr library,
		GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
	init.register_initializer(initialize);
	init.register_terminator(uninitialize);
	init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
