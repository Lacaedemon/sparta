# Builds the optional C++ library (native/README.md) into addons/sparta_native/, where Godot finds it.
# Run it through tools/native/build.sh.
cmake_minimum_required(VERSION 3.17)
set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64" CACHE STRING "One library for either kind of Mac")
# Else it is built for the macOS of the machine that compiles it, and an older one may not load it.
set(CMAKE_OSX_DEPLOYMENT_TARGET "10.13" CACHE STRING "As old as Godot's own builds: Apple silicon takes it as 11.0")
project(sparta_native LANGUAGES CXX)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
	set(CMAKE_BUILD_TYPE Release)
endif()

# godot-cpp, the engine's own C++ bindings, trimmed to the classes build_profile.json names.
# Tag 10.0.1-stable.
set(GODOTCPP_API_VERSION "4.7" CACHE STRING "The Godot version the library is built for")
set(GODOTCPP_TARGET "template_release" CACHE STRING "One build serves the editor and the exported game")
set(GODOTCPP_BUILD_PROFILE "${CMAKE_CURRENT_SOURCE_DIR}/build_profile.json" CACHE PATH "Classes to bind")
include(FetchContent)
FetchContent_Declare(
	godot-cpp
	GIT_REPOSITORY https://github.com/godotengine/godot-cpp.git
	GIT_TAG 7d69bf214ce5f4bd2a75ce9047f606bdd536e679
)
FetchContent_MakeAvailable(godot-cpp)

add_library(sparta_native SHARED
	src/brake.cpp
	src/crowd.cpp
	src/felt.cpp
	src/follow.cpp
	src/give_way.cpp
	src/grid.cpp
	src/keeping.cpp
	src/men_step.cpp
	src/pairs.cpp
	src/push_back.cpp
	src/register_types.cpp
	src/standoff.cpp
	src/steering.cpp
	src/stop_short.cpp
	src/stops.cpp
)
target_compile_features(sparta_native PRIVATE cxx_std_17)
target_link_libraries(sparta_native PRIVATE godot-cpp)

# The library must round every sum as the engine does, or a battle would differ from the same battle
# without it: no fused multiply-add, and no reordering of floating-point arithmetic. godot-cpp's own
# Vector2 functions are compiled the same way.
foreach(target sparta_native godot-cpp)
	if(MSVC)
		target_compile_options(${target} PRIVATE /fp:precise)
	else()
		target_compile_options(${target} PRIVATE -ffp-contract=off -fno-fast-math)
	endif()
endforeach()
if(MSVC)
	target_compile_options(sparta_native PRIVATE /W4 /wd4100)
else()
	target_compile_options(sparta_native PRIVATE -Wall -Wextra -Wno-unused-parameter)
endif()

if(NOT APPLE AND NOT CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|AMD64|amd64)$")
	message(FATAL_ERROR "On Linux and Windows the library builds for x86-64 alone, not "
		"${CMAKE_SYSTEM_PROCESSOR}. The game runs on the scripts here.")
endif()
if(WIN32)
	set(platform "windows.x86_64")
elseif(APPLE)
	set(platform "macos.universal")
else()
	set(platform "linux.x86_64")
endif()
set(addon "${CMAKE_CURRENT_SOURCE_DIR}/../addons/sparta_native")
set_target_properties(sparta_native PROPERTIES
	PREFIX ""
	OUTPUT_NAME "sparta_native.${platform}"
	# The generator expression keeps Visual Studio from adding a folder of its own.
	RUNTIME_OUTPUT_DIRECTORY "$<1:${addon}>"
	LIBRARY_OUTPUT_DIRECTORY "$<1:${addon}>"
)

# Godot loads a library only where it finds a .gdextension file, so this one is laid beside the
# library by the build and is not committed: a checkout nobody has built in names no missing library.
add_custom_command(TARGET sparta_native POST_BUILD
	COMMAND ${CMAKE_COMMAND} -E copy_if_different
		"${CMAKE_CURRENT_SOURCE_DIR}/sparta_native.gdextension.in" "${addon}/sparta_native.gdextension"
)
