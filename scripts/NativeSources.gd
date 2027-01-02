class_name NativeSources
extends RefCounted
## What the C++ library (native/README.md) was built from: its own sources and build settings, and
## the scripts they copy. tools/native/build.sh notes their fingerprint beside the library, and NativeSim leaves a
## library alone whose note does not match the sources.

const CPP := "res://native/src"
const RECIPE: Array[String] = ["res://native/CMakeLists.txt", "res://native/build_profile.json"]
const SCRIPTS := "res://scripts"
## The scripts it copies parts of, besides the push-back's (PushBack*.gd).
const COPIED: Array[String] = ["DressOnTheLine.gd", "PathField.gd", "PressHolds.gd", "SoldierBodies.gd",
		"SoldierCollision.gd", "SoldierCombat.gd", "SoldierKeeping.gd", "SoldierKeepingGuide.gd", "SoldierPressStop.gd",
		"SoldierSlotsLaidOut.gd", "SoldierSpatialHash.gd", "SoldierSteering.gd"]
const NOTE := "res://addons/sparta_native/built_from.txt"


## Whether the library was built from the sources as they are now. An exported game carries no C++
## sources: what it was shipped with is taken as it is.
static func match_the_build(note: String = NOTE, sources: String = CPP) -> bool:
	if not DirAccess.dir_exists_absolute(sources):
		return true
	return FileAccess.get_file_as_string(note) == fingerprint()


static func fingerprint() -> String:
	var lines := PackedStringArray()
	for path: String in paths():
		lines.append(path.get_file() + " " + FileAccess.get_sha256(path))
	return "\n".join(lines)


## The files the library is made from or copies, in order of name.
static func paths() -> PackedStringArray:
	var out := PackedStringArray(RECIPE)
	for file: String in DirAccess.get_files_at(CPP):
		out.append(CPP.path_join(file))
	for file: String in DirAccess.get_files_at(SCRIPTS):
		if file.ends_with(".gd") and (file.begins_with("PushBack") or file in COPIED):
			out.append(SCRIPTS.path_join(file))
	out.sort()
	return out
