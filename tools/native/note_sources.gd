extends SceneTree
## Note what the C++ library is about to be built from (NativeSources). tools/native/build.sh runs
## it, and lays the note beside the library once that is built.

# By path: a checkout that Godot has not imported yet knows no class names.
const Sources = preload("res://scripts/NativeSources.gd")
const NOTE := "res://native/build/built_from.txt"


func _initialize() -> void:
	var note: FileAccess = FileAccess.open(NOTE, FileAccess.WRITE)
	if note == null:
		printerr("cannot write " + NOTE)
		quit(1)
		return
	note.store_string(Sources.fingerprint())
	note.close()
	quit(0)
