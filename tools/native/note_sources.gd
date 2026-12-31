extends SceneTree
## Note beside the C++ library what it was built from (NativeSources). tools/native/build.sh runs it.

func _initialize() -> void:
	var note: FileAccess = FileAccess.open(NativeSources.NOTE, FileAccess.WRITE)
	if note == null:
		printerr("cannot write " + NativeSources.NOTE)
		quit(1)
		return
	note.store_string(NativeSources.fingerprint())
	note.close()
	quit(0)
